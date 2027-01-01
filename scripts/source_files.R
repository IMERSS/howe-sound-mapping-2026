# The Darwin Core files of a project's sources, one for each, from which its records are pooled: written by
# workflow/scripts/write_one_DwC_file_per_source.R, and pooled by scripts/consolidate_records.R. Every source of records has a file of its own, whatever
# route its records came by, e.g. GBIF. DarwinCore_sources.csv, beside their folder, says what each was made from, and how many records it has.
# This script is shared between the projects by copyFrameworkOut.sh. Source scripts/utils.R first

# The terms of Darwin Core in the order in which every file has them. A file has only those which its source fills
source_terms <- c("institutionCode", "collectionCode", "datasetName", "basisOfRecord", "informationWithheld", "license", "rightsHolder", "bibliographicCitation",
  "occurrenceID", "catalogNumber", "otherCatalogNumbers", "recordNumber", "recordedBy", "individualCount", "sex", "establishmentMeans", "degreeOfEstablishment",
  "occurrenceStatus", "associatedReferences", "occurrenceRemarks", "fieldNumber", "eventDate", "year", "month", "day", "verbatimEventDate",
  "habitat", "samplingProtocol", "eventRemarks", "island", "country", "countryCode", "stateProvince", "locality", "verbatimElevation",
  "locationRemarks", "verbatimLatitude", "verbatimLongitude", "decimalLatitude", "decimalLongitude", "geodeticDatum", "coordinateUncertaintyInMeters", "georeferencedBy",
  "georeferencedDate", "georeferenceProtocol", "georeferenceSources", "georeferenceVerificationStatus", "georeferenceRemarks", "typeStatus",
  "verbatimIdentification", "identificationQualifier", "identifiedBy", "dateIdentified", "identificationVerificationStatus", "identificationRemarks",
  "previousIdentifications", "taxonID", "scientificName", "scientificNameAuthorship", "kingdom", "phylum", "class", "order", "family", "genus",
  "specificEpithet", "infraspecificEpithet", "taxonRank", "vernacularName")

# ---- For the scripts of workflow/scripts which each digitize a source, and that which writes their files, run from there ----

raw.dir <- "../records/raw"
big.dir <- "../../big_data"                                   # originals too large, or too private, to be checked in
dig.dir <- "../records/digitized"
dwc.dir <- "../records/digitized/DarwinCore"                  # one file for each source, from which all records are pooled

read_text_csv <- function (path) as.data.frame(readr::read_csv(path, col_types = readr::cols(.default = "c"), show_col_types = FALSE, name_repair = "minimal"))

write_source <- function (x, path) {
  x[] <- lapply(x, blank)
  write.csv(x, path, row.names = FALSE, na = "")
  message(basename(path), ": ", nrow(x), " rows")
}

labelled <- function (label, value) ifelse(blank(value) == "", "", paste0(label, ": ", blank(value)))
joined <- function (..., sep = "; ") apply(cbind(...), 1, function (p) paste(p[!is.na(p) & p != ""], collapse = sep))
# Lists of people are separated by ' | ' in Darwin Core
people <- function (x) str_replace_all(str_replace_all(blank(x), "\\s*;\\s*(;\\s*)*", " | "), "^\\s*\\|\\s*|\\s*\\|\\s*$", "")

# The distance in metres of each point from a place, 0 within it and NA without coordinates. place is the file of its outline
distance_from <- function (place, lat, lon) {
  outline <- sf::st_transform(sf::st_union(sf::st_make_valid(sf::st_zm(sf::st_read(place, quiet = TRUE)))), 32610)
  lat <- suppressWarnings(as.numeric(lat)); lon <- suppressWarnings(as.numeric(lon))
  ok <- !is.na(lat) & !is.na(lon)
  out <- rep(NA_real_, length(lat))
  if (any(ok)) out[ok] <- as.numeric(sf::st_distance(sf::st_transform(sf::st_as_sf(data.frame(lon = lon[ok], lat = lat[ok]), coords = c("lon", "lat"), crs = 4326), 32610), outline))
  out
}

# ---- For a project whose records are in a catalogue already ----

gbif_address <- "https://www.gbif.org/occurrence/"

# Write the records of the site's catalogue, all as text, each to the file of its source, and return a row for each on what was written. GBIF's
# number of a record, which is no term of Darwin Core, is given as its address there
write_source_files <- function (records, source, folder) {
  placed <- records$decimalLatitude != "" & records$decimalLongitude != ""
  x <- records %>% mutate(taxonID = iNaturalistTaxonId, associatedReferences = ifelse(gbifID == "", "", paste0(gbif_address, gbifID)),
    kingdom = "Plantae", phylum = "Tracheophyta", occurrenceStatus = "present", countryCode = "CA", stateProvince = "British Columbia", geodeticDatum = ifelse(placed, "WGS84", ""),
    informationWithheld = ifelse(!placed & institutionCode == "iNaturalist", "position obscured by iNaturalist", ""))
  stopifnot(source != "", "A column of the catalogue has no term of Darwin Core" = setdiff(names(records), c("gbifID", "iNaturalistTaxonId", "checklist")) %in% source_terms)
  dir.create(folder, showWarnings = FALSE, recursive = TRUE)
  bind_rows(lapply(sort(unique(source)), function (one) {
    own <- x[source == one, intersect(source_terms, names(x))]
    own <- own[vapply(own, function (value) any(value != ""), logical(1))]
    own[own == ""] <- NA
    file <- paste0(one, "_DwC.csv")
    write_csv_correctly(own, file.path(folder, file))
    data.frame(source = one, file = file, recordsWritten = nrow(own))
  }))
}

# Such records as they are in any files of Darwin Core, in the columns of that catalogue
in_catalogue_columns <- function (files) {
  records <- bind_rows(lapply(files, function (file)
    as.data.frame(readr::read_csv(file, col_types = readr::cols(.default = "c"), na = character(), progress = FALSE, trim_ws = FALSE))))
  records[] <- lapply(records, function (value) ifelse(is.na(value), "", value))
  message("Read ", nrow(records), " records of ", length(files), " files")
  records %>% mutate(iNaturalistTaxonId = taxonID, gbifID = ifelse(startsWith(associatedReferences, gbif_address), substring(associatedReferences, nchar(gbif_address) + 1), "")) %>%
    select(-any_of(c("taxonID", "associatedReferences", "occurrenceStatus", "countryCode", "stateProvince", "geodeticDatum", "informationWithheld", "kingdom", "phylum")))
}

# The iNaturalist id of each taxon kept off the checklist, as scripts/prepare_set_aside_taxa.R assigned it, with its status, by which scripts/prepare_obs.R
# of a project which prepares its own records brings in those of such taxa beside the checklist's own
set_aside_taxa <- function () {
  timedReadText(file.path("tabular_data", config$setAsideAssigned)) %>%
    filter(!iNaturalistTaxonId %in% c("", "0"), checklist_status != "listed") %>%
    transmute(scientificName, iNaturalistTaxonId, checklist = checklist_status)
}

# The records which scripts/consolidate_records.R has pooled from them, with the decisions on single records applied, each by the checklist's name for
# its taxon, until scripts/assign_accepted_names.R gives it the accepted one. Those which a curator has rejected are left out. identificationVerificationStatus is the grade of each observation, as its source has it
consolidated_records <- function () {
  columns <- names(timedReadText(project$obsFile, n_max = 0))
  records <- in_catalogue_columns(paste0("workflow/synthesized/", project$consolidation$name, "_vascular_plant_records_", c("consolidated", "not_on_summary"), ".csv")) %>%
    filter(!grepl("curator's decision for this record: DELETE", identificationRemarks, fixed = TRUE))
  observations <- timedReadText(file.path(config$sourceFiles, "iNaturalist_DwC.csv"))
  records %>%
    mutate(identificationVerificationStatus = coalesce(observations$identificationVerificationStatus[match(occurrenceID, observations$occurrenceID)], "")) %>%
    select(any_of(c(setdiff(columns, "checklist"), "identificationVerificationStatus")))
}
