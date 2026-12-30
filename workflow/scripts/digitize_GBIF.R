# Take the vascular plants out of the downloads from GBIF.
#
# Everything the downloads have of vascular plants is kept here. Records which another source has too, e.g. iNaturalist's observations and the
# specimens of herbaria which other datasets republish, are found and eliminated for all sources together: see deduplicate_records.R.
#
# Input:  ../../big_data/gbif-howe-project-all-category-2026-03-06-assigned-full.csv   the download of 6 March 2026, of every group
#         ../records/raw/GBIF_2022_Plantae.csv   the plants of that of 14 December 2022, https://doi.org/10.15468/dl.785w6h
#         ../../big_data/gbif-howe-context-tracheophyta-2026-03-27-assigned-full.csv   a wider area, for UBC's newer positions alone
#         ../records/raw/GBIF_UBC_positions_2026-12-28.csv   what GBIF had that day for the rest of UBC's specimens of 2022
#         ../records/digitized/GBIF_datasets.csv   the name of each dataset, by its key
# Output: ../records/digitized/GBIF_2026_vascular_plants.csv
#         ../records/digitized/GBIF_2022_UBC_specimens.csv   the specimens of UBC in the download of 2022
#         Each row which is not to be counted says why in leftOut, so that nothing is lost from sight.
#
# The downloads are not checked in. Without them, the digitized files stay as they are. Run from this script's directory.

source("source_file_functions.R")

gbif.2026 <- file.path(big.dir, "gbif-howe-project-all-category-2026-03-06-assigned-full.csv")
gbif.wider <- file.path(big.dir, "gbif-howe-context-tracheophyta-2026-03-27-assigned-full.csv")
gbif.2022 <- file.path(raw.dir, "GBIF_2022_Plantae.csv")

read_gbif <- function(path, columns = NULL) {
  x <- as.data.frame(data.table::fread(path, colClasses = "character", na.strings = NULL, showProgress = FALSE, select = columns))
  x[] <- lapply(x, blank)
  x
}
keep <- c("gbifID", "datasetKey", "occurrenceID", "kingdom", "phylum", "class", "order", "family", "genus", "species", "infraspecificEpithet",
  "taxonRank", "scientificName", "verbatimScientificName", "locality", "individualCount", "decimalLatitude", "decimalLongitude",
  "coordinateUncertaintyInMeters", "elevation", "eventDate", "basisOfRecord", "institutionCode", "collectionCode", "catalogNumber", "recordNumber",
  "identifiedBy", "dateIdentified", "license", "rightsHolder", "recordedBy", "establishmentMeans", "issue")

if (file.exists(gbif.2026) && file.exists(gbif.wider)) {
  new <- read_gbif(gbif.2026, keep) %>% filter(phylum == "Tracheophyta")
  new <- new %>% arrange(datasetKey, gbifID)
  dataset <- read_text_csv(file.path(dig.dir, "GBIF_datasets.csv"))
  stopifnot(new$datasetKey %in% dataset$datasetKey)
  # That download writes a year or a month alone as its first day, e.g. 1965-01-01 for 1965, but has the day and month blank
  old <- read_gbif(gbif.2022, c(setdiff(keep, "elevation"), "year", "month", "day")) %>% filter(phylum == "Tracheophyta", institutionCode == "ca.ubc")
  part <- function(x) ifelse(blank(x) == "", "", paste0("-", str_pad(blank(x), 2, pad = "0")))
  old$eventDate <- paste0(blank(old$year), part(old$month), ifelse(blank(old$month) == "", "", part(old$day)))
  old <- old %>% select(-year, -month, -day)

  # UBC has since given some of them other coordinates, which put nearly all outside the region, though their labels say Garibaldi or Bowen
  # Island: these keep the position of 2022, which agrees with the label. Only those whose label is of a place outside it are left out
  wider <- read_gbif(gbif.wider, c("institutionCode", "catalogNumber", "decimalLatitude", "decimalLongitude")) %>% filter(institutionCode == "BBM")
  at <- match(specimen_number(old$catalogNumber), specimen_number(wider$catalogNumber), incomparables = NA)
  moved <- !is.na(at) & (abs(as.numeric(old$decimalLatitude) - as.numeric(wider$decimalLatitude[at])) > 1e-5 | abs(as.numeric(old$decimalLongitude) - as.numeric(wider$decimalLongitude[at])) > 1e-5)
  old$leftOut <- ifelse(moved & str_detect(old$locality, "North Delta"), "collected outside the region, in North Delta, by its label", "")

  # Of the rest, UBC has since withdrawn the position of nearly all, or given a whole degree far from the place on the label. They keep
  # the position of 2022, which was found from that place, and positionNow says what UBC has now
  now <- read_text_csv(file.path(raw.dir, "GBIF_UBC_positions_2026-12-28.csv"))
  position.wider <- ifelse(moved, paste(wider$decimalLatitude[at], wider$decimalLongitude[at]), "")
  at <- match(old$gbifID, now$gbifID)
  old$positionNow <- case_when(is.na(at) ~ position.wider, now$status[at] != "found" ~ "no longer on GBIF", blank(now$lat[at]) == "" ~ "withdrawn", TRUE ~ paste(now$lat[at], now$lon[at]))

  write_source(new, file.path(dig.dir, "GBIF_2026_vascular_plants.csv"))
  write_source(old, file.path(dig.dir, "GBIF_2022_UBC_specimens.csv"))
} else message("The downloads from GBIF are not in big_data: its digitized files are left as they are")
