# Take the vascular plants out of the export of the Consortium of Pacific Northwest Herbaria of 8 March 2023.
#
# Input:  ../records/raw/CPNWH_2023-03-08.csv, and the digitized files of GBIF, written by digitize_GBIF.R
#         ../../big_data/gbif-howe-context-tracheophyta-2026-03-27-assigned-full.csv   for the herbarium's own position of a specimen
# Output: ../records/digitized/CPNWH_vascular_plants.csv
#
# The consortium republishes the specimens of herbaria, most of whose own records are on GBIF. All stay in this file: those which another
# source has are found and eliminated for all sources together, by deduplicate_records.R. The export doesn't name the herbarium.
#
# The coordinates of the export are spoiled: every specimen of a species has the same, often hundreds of kilometres away. None is used.
# They stay in this file as exported, and a specimen is mapped only where the herbarium's own record, in the wider download from GBIF, places it.
# Run from this script's directory, after digitize_GBIF.R.

source("source_file_functions.R")

cpnwh <- as.data.frame(data.table::fread(file.path(raw.dir, "CPNWH_2023-03-08.csv"), colClasses = "character", na.strings = NULL, showProgress = FALSE))
cpnwh[] <- lapply(cpnwh, blank)
gbif <- bind_rows(read_text_csv(file.path(dig.dir, "GBIF_2026_vascular_plants.csv")), read_text_csv(file.path(dig.dir, "GBIF_2022_UBC_specimens.csv"))) %>%
  mutate(across(everything(), blank))
wider <- as.data.frame(data.table::fread(file.path(big.dir, "gbif-howe-context-tracheophyta-2026-03-27-assigned-full.csv"), colClasses = "character", na.strings = NULL,
  showProgress = FALSE, select = c("institutionCode", "family", "catalogNumber", "recordedBy", "eventDate", "decimalLatitude", "decimalLongitude", "coordinateUncertaintyInMeters")))
# The export is of every group, and gives the family alone: the families of vascular plants are those of the vascular plants on GBIF
cpnwh <- cpnwh %>% filter(family %in% setdiff(c(gbif$family, wider$family), ""))
wider <- wider %>% filter(institutionCode %in% c("BBM", "RBCM"))

cpnwh <- cpnwh %>% mutate(number = specimen_number(catalogNumber), who = surname(recordedBy))
number.given <- coalesce(cpnwh$number, "") != ""
at <- match(paste(cpnwh$number, cpnwh$who), paste(specimen_number(wider$catalogNumber), surname(wider$recordedBy)))
at[!number.given] <- NA
cpnwh$positionOfHerbarium <- ifelse(is.na(at), "", paste(wider$decimalLatitude[at], wider$decimalLongitude[at]))
cpnwh$uncertaintyOfHerbarium <- ifelse(is.na(at), "", blank(wider$coordinateUncertaintyInMeters[at]))
outside <- distance_from_region(wider$decimalLatitude[at], wider$decimalLongitude[at])
cpnwh$institutionOfHerbarium <- ifelse(is.na(at), "", wider$institutionCode[at])
cpnwh$leftOut <- ifelse(coalesce(outside, 0) > near.boundary, "the herbarium places it outside the region", "")
write_source(cpnwh %>% select(-number, -who), file.path(dig.dir, "CPNWH_vascular_plants.csv"))
