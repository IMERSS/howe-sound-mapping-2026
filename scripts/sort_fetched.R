# Sort the records fetched from iNaturalist and GBIF, on every run, into what a project
#
#   has already      the same record with the same identification, which adds nothing
#   has, but changed the same record under another identification, which is to be reviewed
#   has, but a copy  the same specimen, from a dataset which republishes those of herbaria, and has another name for it: the herbarium's stands
#   names otherwise
#   does not have    a new record
#
# and what is left out, or no longer there. A name is compared by the taxon key's current name for it, so that a synonym, or a taxon which
# iNaturalist has renamed, is no change.
#
# Output: workflow/records/digitized/fetched_records_sorted.csv   how many records of each dataset are of each kind
#         workflow/records/digitized/identification_changes.csv   every record whose identification has changed, with what it was, what it is
#                                                                 and what was done. It is only ever added to, so that no former
#                                                                 identification is lost when a newer download takes the place of an older
#
# This script is shared between the projects by copyFrameworkOut.sh

change_columns <- c("route", "source", "record", "former", "now", "change", "done", "eventDate", "recordedBy", "identifiedBy", "dateIdentified", "asOf", "link")

# How one current name differs from another
kind_of_change <- function (former, now) {
  within <- function (narrow, broad) startsWith(narrow, paste0(broad, " "))
  group <- function (name) !stringr::str_detect(name, " ")
  dplyr::case_when(former == "" ~ "not named in the older copy", within(now, former) ~ "named more precisely", within(former, now) ~ "named less precisely",
                   group(now) & !group(former) ~ "named only to a group above species", group(former) & !group(now) ~ "named to species, from a group above it",
                   group(former) & group(now) ~ "another group above species", TRUE ~ "another species")
}

# now and before are iNaturalist's observations in the newest download and in that before it, each with id, currentName and plant, by which
# synonyms are the same
sort_inaturalist <- function (now, before, asOf) {
  at <- match(now$id, before$id)
  status <- dplyr::case_when(is.na(at) ~ "new", before$plant[at] == now$plant ~ "already represented", TRUE ~ "changed: to review")
  changed <- status == "changed: to review"
  link <- paste0("https://www.inaturalist.org/observations/", now$id)
  list(status = status, gone = sum(!before$id %in% now$id),
       changes = data.frame(route = "iNaturalist", source = "iNaturalist", record = now$id, former = before$currentName[at], now = now$currentName,
                            change = kind_of_change(before$currentName[at], now$currentName), done = "takes the identification iNaturalist now has", eventDate = now$eventDate,
                            recordedBy = now$recordedBy, identifiedBy = "", dateIdentified = "", asOf = asOf, link = link)[changed, ])
}

# The records of a survey which GBIF has under numbers of its own, given those of the project's copy: the same day, place and genus
survey_numbers <- function (gbif, own) {
  key <- function (x) {
    k <- paste(stringr::str_sub(x$eventDate, 1, 10), x$locality, stringr::word(x$scientificName, 1))
    paste(k, ave(seq_along(k), k, FUN = seq_along))
  }
  dplyr::coalesce(own$catalogNumber[match(key(gbif), key(own))], gbif$occurrenceID)
}

refetched <- "changed since the last fetch: takes this one"

# gbif is the records fetched from GBIF, at their places in records, with currentName, asideFor and associatedReferences; found is what deduplicate() returned.
# before is those of the fetch before, if there was one, with currentName, plant and associatedReferences, by which a record that only GBIF has is
# known when it comes again, and what it was named then is kept
sort_gbif <- function (gbif, places, records, found, asOf, before = NULL) {
  repeats <- match(places, found$rows)
  how <- found$redundant$identification[repeats]
  status <- dplyr::case_when(is.na(repeats) & gbif$asideFor != "" ~ "left out", is.na(repeats) ~ "new",
                             stringr::str_detect(how, "^changed since") ~ "changed: to review", stringr::str_detect(how, "^not the same") ~ "already represented, but named otherwise in a copy",
                             TRUE ~ "already represented")
  changed <- status == "changed: to review"
  original <- found$keptRows[repeats]
  if (is.null(before)) before <- data.frame(associatedReferences = character(), currentName = character(), plant = character())
  at <- match(gbif$associatedReferences, before$associatedReferences)
  anew <- (!is.na(at) & status != "left out" & before$plant[at] != records$plant[places]) %in% TRUE
  status[status == "new" & !is.na(at)] <- "already represented"
  status[anew & is.na(repeats)] <- "changed: to review"
  kept <- dplyr::coalesce(original, places)
  since <- data.frame(route = "GBIF", source = gbif$source, record = record_id(records)[kept], former = before$currentName[at], now = gbif$currentName,
                      change = kind_of_change(before$currentName[at], gbif$currentName), done = refetched, eventDate = gbif$eventDate, recordedBy = gbif$recordedBy,
                      identifiedBy = gbif$identifiedBy, dateIdentified = gbif$dateIdentified, asOf = asOf, link = gbif$associatedReferences)[anew, ]
  list(status = status,
       changes = rbind(since, data.frame(route = "GBIF", source = gbif$source, record = record_id(records)[original], former = records$currentName[original], now = gbif$currentName,
                            change = kind_of_change(records$currentName[original], gbif$currentName), done = how, eventDate = gbif$eventDate, recordedBy = gbif$recordedBy,
                            identifiedBy = gbif$identifiedBy, dateIdentified = gbif$dateIdentified, asOf = asOf, link = gbif$associatedReferences)[changed, ]))
}

# The records x, each with the names it had in earlier fetches from GBIF among its previousIdentifications, from all the changes
with_former_names <- function (x, changes) {
  changes <- changes[changes$route == "GBIF" & changes$done == refetched, ]
  if (!"previousIdentifications" %in% names(x)) x$previousIdentifications <- ""
  for (i in which(record_id(x) %in% changes$record)) {
    had <- strsplit(x$previousIdentifications[i], " | ", fixed = TRUE)[[1]]
    x$previousIdentifications[i] <- paste(unique(c(had, changes$former[changes$record == record_id(x)[i]])), collapse = " | ")
  }
  x
}

# Write both files, adding the changes to those of earlier runs, and return all the changes
write_sorted <- function (counts, changes, folder) {
  read <- function (path) as.data.frame(readr::read_csv(path, col_types = readr::cols(.default = "c"), na = character(), progress = FALSE))
  file <- file.path(folder, "identification_changes.csv")
  all <- dplyr::bind_rows(if (file.exists(file)) read(file), dplyr::mutate(changes[change_columns], dplyr::across(dplyr::everything(), as.character)))
  all[] <- lapply(all, function (v) dplyr::coalesce(v, ""))
  all <- all[!duplicated(all[c("route", "record", "former", "now")]), ]
  all <- all[order(all$route, all$change, all$former, all$record), ]
  write.csv(all, file, row.names = FALSE)
  counts <- as.data.frame(dplyr::count(counts, route, dataset, status, name = "records"))
  write.csv(counts, file.path(folder, "fetched_records_sorted.csv"), row.names = FALSE)
  total <- tapply(counts$records, list(counts$status, counts$route), sum)
  total[is.na(total)] <- 0
  print(total)
  all
}
