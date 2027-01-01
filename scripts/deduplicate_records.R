# Find the records which one source holds and another repeats, so that each is counted once.
#
# This is the one place where redundancy between sources, or between the datasets of one, is decided. It is shared between the projects by
# copyFrameworkOut.sh: a project's workflow/scripts/write_one_DwC_file_per_source.R calls deduplicate() on all the sources together, before it writes
# their files, or on the specimens of a catalogue gathered elsewhere. A redundant record is
# eliminated from the source which repeats it, and the record itself stays, from the source which holds it. No other script leaves out a repeat.
#
# Input:  workflow/keys/source_precedence.csv     which source or dataset keeps a record that several have - the lowest rank does - and
#                                           how the records of each are matched. A new source needs a row here, or the run stops
#         workflow/keys/duplicate_decisions.csv   the curator's decisions, which come before every rule. 'same': the record of this source and recordID
#                                           repeats duplicateOf, which is kept. 'different': it repeats none, and is kept
# Output: workflow/records/digitized/duplicate_records.csv    every record eliminated, the record it repeats, and the rule by which it was matched
#         workflow/records/digitized/possible_duplicates.csv  records which may be of one gathering or were matched only in part. All are kept
#
# The rules, in order. The first to match decides:
#   decision          the curator's
#   record ID         the same occurrenceID, or the same number of an iNaturalist observation
#   specimen number   the same herbarium and number, and the same genus or year
#   republished number  for a dataset which republishes herbaria: the same number, and the same day, or the same year or genus with the same collector
#   gathering         for a dataset which republishes herbaria: the same collector and day, with the same name or collector's number. One with
#                     the number of a herbarium must have the same name and collector's number both. Two different numbers of the
#                     collector are two collections, whatever else they share
#
# matching, in the table of precedence, is one of
#   own          holds its own records: matched by record ID and specimen number alone
#   republishes  republishes the specimens of herbaria: matched by every rule
#   list         a list or survey, which counts in its own right: only ever matched by a decision
# numbers says of one which republishes whether its catalogue numbers are those of the herbarium, or other, i.e. its own.
# A record kept without a date, collector or place takes that of a record which repeats it, and says so in its occurrenceRemarks.
#
# Before a repeat is dropped, its identification is compared with that of the record kept, both by their current names, so that a synonym is
# no difference. If they are the same, the repeat is dropped. If they are not, and the repeat is from the herbarium's or the observer's own
# dataset as it was later, by asOf in the table of precedence, the specimen has been identified anew since: the record kept takes that
# identification, and keeps its former one in previousIdentifications. A repeat which only names the plant less precisely changes nothing, nor does
# one of a dataset which republishes others. duplicate_records.csv says which it was of every repeat, in its column identification.
# So no older copy is ever taken for a mere repeat with a newer identification lost.
# Two specimens of one gathering in different herbaria are two records, and are never eliminated: they are listed as possible duplicates.

suppressMessages({ library(dplyr); library(stringr) })

blank <- function(x) { x <- as.character(x); ifelse(is.na(x) | x == "NA", "", str_squish(x)) }

# The number of a specimen without its prefix, zeros and suffix, by which UBC's are matched between exports: V012345 is 12345
specimen_number <- function(x) str_remove(str_extract(blank(x), "^[A-Z]*[- ]?\\d+[a-zA-Z]?$"), "^[A-Z]*[- ]?0*")

# The first collector's surname, in lower case, to compare specimens whose numbers differ
surname <- function(x) {
  first <- str_split_i(blank(x), "\\s*(;|\\||&| and |, (?=[A-Z][a-z]+ [A-Z])|/)\\s*", 1)
  first <- ifelse(str_detect(first, "^[A-Za-z'-]{3,}, "), str_extract(first, "^[^,]+"), word(first, -1))
  str_to_lower(coalesce(str_remove_all(first, "[^A-Za-z]"), ""))
}

# A name in one format, however its source or the key writes it
tidy_name <- function(x) {
  str_squish(str_replace_all(x, c("_" = " ", "\\s[xX×]\\s" = " × ", "\\bspp\\. (?=[a-z])" = "ssp. ", "\\bvar (?=[a-z])" = "var. ")))
}

# The name in a name with its authorities, which herbaria write in every form: the genus, epithet, and any infrataxon. That of a hybrid between two
# species is its formula, e.g. Rumex crispus × obtusifolius, since it is a plant of neither, or the genus alone if its other parent isn't known
without_author <- function(x, rank = "") {
  x <- str_replace_all(tidy_name(x), c("^X (?=[A-Z])" = "× ", " [xX] (?=[a-z])| [xX](?=[b-df-hj-np-tv-z][a-z]{3})" = " × ", "×(?=[A-Za-z])" = "× "))
  part <- str_match(x, "^((?:× )?[A-Z][a-zë-]+)(?: (× )?(?!(?:ex|de|van|von|et|in|f|sp|spp|spec|ssp|var)\\b)([a-zë-]{2,})(?![a-z.]))?")
  part[is.na(part)] <- ""
  rest <- str_sub(x, str_length(part[, 1]) + 1)
  marked <- str_match_all(rest, "\\b(ssp|subsp|var|f)\\. (?!(?:ex|f|et|in|de)\\b)([a-zë-]{3,})")
  infra <- vapply(marked, function(m) paste(sprintf(" %s. %s", ifelse(m[, 2] == "subsp", "ssp", m[, 2]), m[, 3]), collapse = ""), "")
  third <- str_match(rest, "^ (?!(?:ex|de|van|von|et|in|f|sp|spp|ssp|subsp|var|auct|sensu)\\b)([a-zë-]{3,})(?![a-z.])")[, 2]
  marker <- c(subspecies = " ssp. ", variety = " var. ", form = " f. ")[str_to_lower(rank)]
  infra <- ifelse(infra == "" & !is.na(third) & part[, 4] != "", paste0(coalesce(marker, " "), third), infra)
  other <- str_match(rest, "^(?:(?! (?:ssp|subsp|var|f)\\.).)*? (?:x{1,2}|X|× ×|×) ((?:× )?[A-Z][a-zë-]+ |[A-Z]\\. )?([a-zë-]{3,})")
  formula <- !is.na(other[, 3]) & part[, 4] != ""
  genus <- ifelse(is.na(other[, 2]) | str_detect(coalesce(other[, 2], ""), "\\.") | str_squish(coalesce(other[, 2], "")) == part[, 2], "", other[, 2])
  crossed <- ifelse(other[, 3] %in% c("unknown", "species"), part[, 2], paste0(part[, 2], " ", part[, 4], " × ", genus, other[, 3]))
  ifelse(formula, crossed, str_squish(paste0(part[, 2], ifelse(part[, 4] == "", "", paste0(" ", part[, 3], part[, 4])), ifelse(part[, 4] == "", "", infra))))
}

# An observation of iNaturalist is known by its number, however its occurrenceID is written
record_id <- function(x) {
  id <- ifelse(x$institutionCode == "iNaturalist" & x$catalogNumber != "", x$catalogNumber, x$occurrenceID)
  ifelse(id != "", id, ifelse(x$catalogNumber != "", x$catalogNumber, x$recordNumber))
}

# records has a row for each record of every source, in the terms of Darwin Core, with its source; precedence and decisions are the tables above.
# currentName, if records has it, is the name by which the taxon key has each record now, plant, that by which every synonym of it is the same, and known whether the key or the summary has that name:
# one which neither has is a name for the reviewers, under review until they decide on it. settled, if it is there, says which records a curator
# has decided on, whose identification stands. Returns redundant, a row for each record to eliminate,
# rows, their places in records, keptRows, those of the records they repeat, possible, completed, the values which records take, and identified, a row for each record identified anew, with
# the place in records of the repeat whose identification it takes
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
  collected <- str_remove(str_to_lower(x$collectorNumber), "^0+")
  settle <- function(found, label) {
    new <- is.na(first) & !is.na(found) & !x$apart
    if (label == "gathering") new <- new & !coalesce(collected != "" & collected[found] != "" & collected != collected[found], FALSE)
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

  # The identifications which have changed
  now <- if (!is.null(records$plant)) blank(records$plant) else if (!is.null(records$currentName)) blank(records$currentName) else name
  asOf <- if (is.null(precedence$asOf)) rep("", nrow(records)) else blank(precedence$asOf)[at]
  same.now <- now[out] == now[kept]
  coarser <- startsWith(now[kept], paste0(now[out], " ")) | str_detect(now[out], "^[A-Z][a-z]+$") & word(now[kept], 1) == now[out] | now[out] == ""
  known <- if (is.null(records$known)) rep(TRUE, nrow(records)) else records$known
  settled <- if (is.null(records$settled)) rep(FALSE, nrow(records)) else records$settled
  newer <- !same.now & !coarser & matching[out] == "own" & matching[kept] == "own" & asOf[out] != "" & asOf[kept] != "" & asOf[out] > asOf[kept]
  taken <- newer & !settled[kept]
  identified <- data.frame(row = kept, repeats = out, asOf = asOf[out])[taken, ]
  identified <- identified[order(identified$asOf, decreasing = TRUE), ]
  identified <- identified[!duplicated(identified$row), ]
  redundant$identification <- case_when(same.now ~ "the same", taken & out %in% identified$repeats ~ paste0("changed since: the record kept takes this one", ifelse(known[out], "", ", a name to be reviewed")),
    newer & settled[kept] ~ "changed since: the curator's decision on the record kept stands",
    coarser ~ "the same plant, named less precisely", TRUE ~ "not the same: that of the record kept stands")

  completed <- bind_rows(lapply(c("eventDate", "recordedBy", "locality"), function(field) {
    # A text which says only that the place is withheld is no value
    give <- records[[field]][kept] == "" & records[[field]][out] != "" & !str_detect(records[[field]][out], "withheld\\]?$")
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
  list(redundant = redundant, rows = out, keptRows = kept, possible = possible, completed = completed, identified = identified)
}

# The specimens of a catalogue of checklist-catalogue-alignment-workflow, once in_darwin_core has put it in the terms of Darwin Core, as deduplicate() takes them, each with at, its row
# there, and its source: the herbaria's own datasets, with their rights holders, the others of GBIF, DNA barcodes, the consortium, or the reviewers'
# list, whose citations have no number of GBIF, and are known by the ID or number cited
catalogue_specimens <- function(all) {
  x <- as.data.frame(lapply(all, blank))
  cited <- x$gbifID == ""
  number <- case_when(cited & x$catalogNumber == "" ~ coalesce(str_extract(x$occurrenceID, "[^:/]+$"), ""),
                      # The consortium's catalogue numbers are its own, and the herbarium's is given as the collector's
                      x$basisOfRecord == "Occurrence" ~ ifelse(str_detect(x$recordNumber, "^V\\d+$"), x$recordNumber, ""),
                      TRUE ~ x$catalogNumber)
  x$source <- case_when(x$institutionCode == "iNaturalist" | str_detect(x$occurrenceID, "inaturalist") | str_detect(str_to_lower(x$basisOfRecord), "observation") ~ "",
                        cited ~ ifelse(str_detect(coalesce(specimen_number(number), ""), "\\d{3}") | str_detect(x$occurrenceID, "^[0-9a-fA-F]{8}-"), "list", ""),
                        x$basisOfRecord == "MaterialSample" ~ "barcodes", x$basisOfRecord == "Occurrence" ~ "consortium",
                        x$rightsHolder != "" ~ "herbaria", TRUE ~ "GBIF")
  x$at <- seq_len(nrow(x))
  x$datasetName <- ""
  x$catalogNumber <- number
  x$basisOfRecord <- "PreservedSpecimen"
  x$eventDate <- str_sub(x$eventDate, 1, 10)
  x$verbatimIdentification <- ifelse(x$verbatimIdentification == "", x$scientificName, x$verbatimIdentification)
  x$institutionCode <- case_when(x$institutionCode == "BBM/UBC" ~ "UBC", x$institutionCode == "CNWPH" ~ "CPNWH", TRUE ~ x$institutionCode)
  x[x$source != "", ]
}

metres_apart <- function(a, b) {
  n <- function(v) suppressWarnings(as.numeric(v))
  lat <- (n(a$decimalLatitude) - n(b$decimalLatitude)) * 111200
  lon <- (n(a$decimalLongitude) - n(b$decimalLongitude)) * 111320 * cos(n(a$decimalLatitude) * pi / 180)
  round(sqrt(lat^2 + lon^2))
}

# What the records of one source take from their repeats: a value which each lacks, and the identification given it since. x is the source's records
# and own their places in records, found what deduplicate() returned for these, and join a function which joins two remarks. A record identified anew
# has none of the former name's parts, which are found again from the new one
from_repeats <- function(x, own, records, found, join) {
  gain <- found$completed[found$completed$row %in% own, ]
  for (i in seq_len(nrow(gain))) {
    at <- match(gain$row[i], own)
    x[[gain$field[i]]][at] <- gain$value[i]
    x$occurrenceRemarks[at] <- join(x$occurrenceRemarks[at], paste(c(eventDate = "date", recordedBy = "collector", locality = "locality")[[gain$field[i]]], "of its repeat,", gain$from[i]))
  }
  since <- found$identified[found$identified$row %in% own, ]
  for (i in seq_len(nrow(since))) {
    at <- match(since$row[i], own); now <- records[since$repeats[i], ]
    former <- paste0(x$verbatimIdentification[at], ifelse(x$identifiedBy[at] == "", "", paste(" by", x$identifiedBy[at])))
    if (x$verbatimIdentification[at] != "" && !str_detect(x$previousIdentifications[at], fixed(former))) x$previousIdentifications[at] <- join(x$previousIdentifications[at], former, sep = " | ")
    x$identificationRemarks[at] <- join(x$identificationRemarks[at], paste0("identified as ", now$verbatimIdentification, " in the herbarium's own dataset on GBIF, ", since$asOf[i],
      "; formerly ", x$verbatimIdentification[at]))
    x$scientificName[at] <- now$scientificName; x$verbatimIdentification[at] <- now$verbatimIdentification
    if (now$identifiedBy != "") x$identifiedBy[at] <- now$identifiedBy
    for (f in intersect(c("scientificNameAuthorship", "taxonID", "genus", "specificEpithet", "infraspecificEpithet", "taxonRank", "identificationQualifier", "family", "order", "class"), names(x))) x[[f]][at] <- ""
  }
  x
}

# The records of the same gathering as one which a curator rejected, e.g. another sheet of it in another herbarium, or one of the same sheet whose
# label was never typed. Each is a record of its own, so is only pointed out, to be decided on too. rejected and kept say which rows of records are
# which. The numbers must agree: that of the herbarium, but for the letter of its sheet, or the collector's, of the same collector and day
of_rejected_gathering <- function(records, rejected, kept) {
  number <- specimen_number(str_remove(blank(records$catalogNumber), "[a-zA-Z]$"))
  sheet <- ifelse(!is.na(number) & blank(records$institutionCode) != "", paste(records$institutionCode, number), NA)
  collected <- ifelse(str_detect(blank(records$recordNumber), "\\d") & nchar(blank(records$eventDate)) >= 10,
                      paste(surname(records$recordedBy), str_sub(records$eventDate, 1, 10), blank(records$recordNumber)), NA)
  first <- function(key) which(rejected)[match(key[kept], key[rejected], incomparables = NA)]
  of <- coalesce(first(sheet), first(collected))
  data.frame(row = which(kept), of = of)[!is.na(of), ]
}
