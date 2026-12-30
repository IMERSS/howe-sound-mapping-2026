# Take the herbarium specimens whose label names a place well within the region, but which their herbarium has mapped outside it. The download
# of the region from GBIF was made by position, so it does not have them. This looks for them by locality in the wider download around it.
#
# Input:  ../../big_data/gbif-howe-context-tracheophyta-2026-03-27-assigned-full.csv
# Output: ../records/digitized/GBIF_2026_specimens_by_locality.csv   as from GBIF, with place, the place named, and metresOutside, how far
#                                                                    from the region the herbarium has it
#
# Their positions are wrong, so none is used. Each record is counted, but not mapped, and is flagged as requiring a georeference: they are listed
# in ../keys/georeferences_to_review.csv, and a position which a curator finds is given there by a decision in ../keys/record_decisions.csv.
# Many of the specimens are in the other sources too. These are eliminated for all sources together, by deduplicate_records.R.
# Run from this script's directory.

source("source_file_functions.R")

wider <- file.path(big.dir, "gbif-howe-context-tracheophyta-2026-03-27-assigned-full.csv")

# Places which are within the region as a whole. Garibaldi Park, Cypress Park, Squamish and the like also have parts outside it, so a label
# which names no more than one of them does not say enough
places <- c("Bowen Island", "Gambier Island", "Lions Bay", "Horseshoe Bay", "Lighthouse Park", "Black Tusk", "Garibaldi Lake")
# A label which names a place only to say how far away it was collected
away <- "\\d+ (miles|km|kilomet\\w+) (north|south|east|west) of (Bowen|Gambier|Lions Bay|Horseshoe Bay|Black Tusk|Garibaldi Lake)"

if (file.exists(wider)) {
  x <- as.data.frame(data.table::fread(wider, colClasses = "character", na.strings = NULL, showProgress = FALSE, select = c("gbifID", "datasetKey", "occurrenceID", "phylum", "class", "order", "family",
    "genus", "species", "infraspecificEpithet", "taxonRank", "scientificName", "verbatimScientificName", "locality", "individualCount", "decimalLatitude", "decimalLongitude", "coordinateUncertaintyInMeters",
    "elevation", "eventDate", "basisOfRecord", "institutionCode", "collectionCode", "catalogNumber", "recordNumber", "identifiedBy", "dateIdentified", "license", "rightsHolder", "recordedBy")))
  x[] <- lapply(x, blank)
  x$place <- coalesce(str_extract(str_to_lower(x$locality), paste(str_to_lower(places), collapse = "|")), "")
  x$place <- places[match(x$place, str_to_lower(places))]
  x <- x %>% filter(phylum == "Tracheophyta", !is.na(place), basisOfRecord %in% c("PRESERVED_SPECIMEN", "OCCURRENCE", "MATERIAL_SAMPLE"), !str_detect(locality, regex(away, ignore_case = TRUE)))
  x$metresOutside <- round(distance_from_region(x$decimalLatitude, x$decimalLongitude))
  x <- x %>% filter(is.na(metresOutside) | metresOutside > near.boundary) %>% arrange(datasetKey, gbifID)
  dataset <- read_text_csv(file.path(dig.dir, "GBIF_datasets.csv"))
  if (!all(x$datasetKey %in% dataset$datasetKey)) stop("GBIF_datasets.csv lacks: ", paste(setdiff(x$datasetKey, dataset$datasetKey), collapse = ", "))
  write_source(x, file.path(dig.dir, "GBIF_2026_specimens_by_locality.csv"))
} else message("The wider download from GBIF is not in big_data: its digitized file is left as it is")
