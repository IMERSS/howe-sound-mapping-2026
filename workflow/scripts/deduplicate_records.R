# Find the records which one source holds and another repeats, so that each is counted once.
#
# This is the one place where redundancy between sources, or between the datasets of one, is decided. write_one_DwC_file_per_source.R calls
# deduplicate() on all the sources together, before it writes their files, so a redundant record is eliminated from the source which repeats
# it, and the record itself stays in the catalogue, from the source which holds it. A source's script never leaves out a record as a repeat.
#
# Input:  ../keys/source_precedence.csv     which source or dataset keeps a record that several have - the lowest rank does - and
#                                           how the records of each are matched. A new source needs a row here, or the run stops
#         ../keys/duplicate_decisions.csv   the curator's decisions, which come before every rule. 'same': the record of this source and recordID
#                                           repeats duplicateOf, which is kept. 'different': it repeats none, and is kept
# Output: ../records/digitized/duplicate_records.csv    every record eliminated, the record it repeats, and the rule by which it was matched
#         ../records/digitized/possible_duplicates.csv  records which may be of one gathering or were matched only in part. All are kept
#
# The rules, in order. The first to match decides:
#   decision          the curator's
#   record ID         the same occurrenceID, or the same number of an iNaturalist observation
#   specimen number   the same herbarium and number, and the same genus or year
#   republished number  for a dataset which republishes herbaria: the same number, and the same day, or the same year or genus with the same collector
#   gathering         for a dataset which republishes herbaria: the same collector and day, with the same name or collector's number. One with
#                     the number of a herbarium must have the same name and collector's number both
#
# matching, in the table of precedence, is one of
#   own          holds its own records: matched by record ID and specimen number alone
#   republishes  republishes the specimens of herbaria: matched by every rule
#   list         a list or survey, which counts in its own right: only ever matched by a decision
# numbers says of one which republishes whether its catalogue numbers are those of the herbarium, or other, i.e. its own.
# A record kept without a date, collector or place takes that of a record which repeats it, and says so in its occurrenceRemarks. Nothing else is taken.
# Two specimens of one gathering in different herbaria are two records, and are never eliminated: they are listed as possible duplicates.

# An observation of iNaturalist is known by its number, however its occurrenceID is written
record_id <- function(x) {
  id <- ifelse(x$institutionCode == "iNaturalist" & x$catalogNumber != "", x$catalogNumber, x$occurrenceID)
  ifelse(id != "", id, ifelse(x$catalogNumber != "", x$catalogNumber, x$recordNumber))
}

# records has a row for each record of every source, in the terms of Darwin Core, with its source; precedence and decisions are the tables above.
# Returns redundant, a row for each record to eliminate, rows, their places in records, possible, and completed, the values which records take
deduplicate <- function(records, precedence, decisions) {
  # A dataset's own row comes before that of its source as a whole
  at <- coalesce(match(paste(records$source, records$datasetName), paste(precedence$source, precedence$dataset)),
                 match(records$source, ifelse(precedence$dataset == "", precedence$source, NA)))
  if (anyNA(at)) stop("no row in source_precedence.csv for: ", paste(unique(records$source[is.na(at)]), collapse = ", "))
  stopifnot(precedence$matching %in% c("own", "republishes", "list"), precedence$numbers[precedence$matching == "republishes"] %in% c("herbarium", "other"), !duplicated(precedence[c("source", "dataset")]))
  rank <- as.integer(precedence$rank[at]); matching <- precedence$matching[at]

  id <- record_id(records)
  name <- without_author(records$verbatimIdentification)
  day <- ifelse(str_detect(records$eventDate, "^\\d{4}-\\d{2}-\\d{2}$"), records$eventDate, "")
  who <- surname(records$recordedBy)
  x <- data.frame(row = seq_along(id), rank, matching, id, day, year = str_sub(records$eventDate, 1, 4), who = str_sub(who, 1, 6),
    genus = word(name, 1), epithet = coalesce(word(name, 2), ""), institution = records$institutionCode,
    # a sequence has the herbarium's number as its collector's, e.g. V236238
    number = coalesce(specimen_number(records$catalogNumber), ifelse(matching == "republishes" & records$catalogNumber == "" & str_detect(records$recordNumber, "^V\\d+$"),
      specimen_number(records$recordNumber), NA), records$catalogNumber, ""),
    collectorNumber = ifelse(str_detect(records$recordNumber, "\\d"), records$recordNumber, ""),
    specimen = records$basisOfRecord %in% c("PreservedSpecimen", "MaterialSample", "Occurrence", "LivingSpecimen"))
  # From the first to be kept to the last. A record is only ever matched with one before it
  x <- x[order(x$rank, x$id, method = "radix"), ]
  x$order <- seq_len(nrow(x))
  first <- rep(NA_integer_, nrow(x)); rule <- rep("", nrow(x))

  # The first record before each which has the same values in fields; usable says which records the rule is for, on either side
  find <- function(fields, usable, usable.as.first = usable) {
    key <- do.call(paste, c(unname(x[fields]), sep = "\r"))
    complete <- Reduce(`&`, lapply(x[fields], function(v) v != "" & !is.na(v)))
    pool <- which(usable.as.first & complete)
    found <- pool[match(key, key[pool])]
    ifelse(usable & complete & !is.na(found) & found < x$order, found, NA)
  }
  settle <- function(found, label) {
    new <- is.na(first) & !is.na(found) & !x$apart
    first[new] <<- found[new]; rule[new] <<- label
  }

  # The curator's decisions
  stopifnot(decisions$decision %in% c("same", "different"), !duplicated(decisions[c("source", "recordID")]))
  a <- match(paste(decisions$source, decisions$recordID), paste(records$source[x$row], x$id)); b <- match(decisions$duplicateOf, x$id)
  if (anyNA(c(a, b[decisions$decision == "same"]))) warning("duplicate_decisions.csv names records which are not in the sources: ",
    paste(decisions$recordID[is.na(a) | (is.na(b) & decisions$decision == "same")], collapse = ", "))
  same <- decisions$decision == "same" & !is.na(a) & !is.na(b)
  # One which is kept in place of a record before it is not then matched with that record
  x$apart <- x$order %in% c(a[decisions$decision == "different"], b[same & b > a])
  first[a[same]] <- b[same]; rule[a[same]] <- "decision"

  counted <- x$matching != "list"
  settle(find("id", counted), "record ID")
  specimen <- counted & x$specimen
  settle(find(c("institution", "number", "genus"), specimen), "specimen number")
  settle(find(c("institution", "number", "year"), specimen), "specimen number")
  again <- specimen & x$matching == "republishes"
  for (fields in list(c("number", "day"), c("number", "who", "genus"), c("number", "who", "year"))) settle(find(fields, again, specimen), "republished number")
  # By the gathering, only where there is no number of a herbarium to say otherwise, or the dataset's numbers are its own
  settle(find(c("who", "day", "genus", "epithet", "collectorNumber"), again, specimen), "gathering")
  unnumbered <- again & !(precedence$numbers[at][x$row] == "herbarium" & str_detect(x$number, "^\\d+$"))
  for (fields in list(c("who", "day", "genus", "epithet"), c("day", "collectorNumber", "genus"))) settle(find(fields, unnumbered, specimen), "gathering")
  # The same, where the name has changed: only one of the gatherings of that day may share its genus or epithet
  for (field in c("genus", "epithet")) {
    fields <- c("who", "day", field)
    key <- do.call(paste, c(unname(x[fields]), sep = "\r"))
    several <- key %in% key[specimen & !again][duplicated(key[specimen & !again])]
    settle(find(fields, unnumbered & !several, specimen), "gathering")
  }

  # A record may repeat one which is itself redundant: it is then of the record which that repeats
  steps <- 0
  repeat {
    further <- !is.na(first) & !is.na(first[first])
    if (!any(further)) break
    steps <- steps + 1
    if (steps > nrow(x)  || any(first[first][further] == x$order[further])) stop("duplicate_decisions.csv has records each the duplicate of the other")
    first[further] <- first[first][further]
  }

  gone <- which(!is.na(first))
  kept <- x$row[first[gone]]; out <- x$row[gone]
  describe <- function(repeats, original, how) data.frame(source = records$source[repeats], dataset = records$datasetName[repeats], recordID = id[repeats],
    rule = how, keptSource = records$source[original], keptRecordID = id[original], name = records$verbatimIdentification[repeats], keptName = records$verbatimIdentification[original],
    eventDate = records$eventDate[repeats], keptEventDate = records$eventDate[original], sameName = without_author(records$verbatimIdentification[repeats]) == without_author(records$verbatimIdentification[original]),
    metresApart = metres_apart(records[repeats, ], records[original, ]))
  redundant <- describe(out, kept, rule[gone])

  completed <- bind_rows(lapply(c("eventDate", "recordedBy", "locality"), function(field) {
    give <- records[[field]][kept] == "" & records[[field]][out] != ""
    data.frame(row = kept[give], field = rep(field, sum(give)), value = records[[field]][out][give], from = paste(records$source[out], id[out])[give])
  })) %>% distinct(row, field, .keep_all = TRUE)

  # What may be the same, and is kept: another specimen of a gathering, and a herbarium's number which is matched only in part
  left <- setdiff(x$order[specimen & !x$apart], gone)
  y <- x[left, ]
  pair <- function(fields, how) {
    usable <- Reduce(`&`, lapply(y[fields], function(v) v != "" & !is.na(v)))
    key <- do.call(paste, c(unname(y[fields]), sep = "\r"))
    i <- match(key, key)
    hit <- usable & i != seq_along(i)
    describe(y$row[hit], y$row[i[hit]], rep(how, sum(hit)))
  }
  possible <- bind_rows(pair(c("institution", "number"), "the same herbarium and number, but another genus and year"),
                        pair(c("who", "day", "genus", "epithet"), "the same collector, day and name: another specimen of the gathering, or a repeat")) %>% distinct(recordID, .keep_all = TRUE)

  stopifnot(!duplicated(out), !kept %in% out)
  list(redundant = redundant, rows = out, possible = possible, completed = completed)
}

metres_apart <- function(a, b) {
  n <- function(v) suppressWarnings(as.numeric(v))
  lat <- (n(a$decimalLatitude) - n(b$decimalLatitude)) * 111200
  lon <- (n(a$decimalLongitude) - n(b$decimalLongitude)) * 111320 * cos(n(a$decimalLatitude) * pi / 180)
  round(sqrt(lat^2 + lon^2))
}
