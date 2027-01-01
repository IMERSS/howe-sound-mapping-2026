# Read what scripts/fetch_gbif.R fetched as Darwin Core records, each under the source which holds it. GBIF is where a record was found, and
# never its source: a specimen of UBC goes with those of UBC, from whatever file they come, one of the Royal BC Museum with those of its
# herbarium, and one of any other herbarium with that herbarium's own.
#
# scripts/gbif_sources.csv names the source of each dataset, or else of each institution, which GBIF writes in several ways, and the datasets
# which are left out, with why. An institution which isn't there is its own source, by its own code.
#
# Which of these records repeat those a project has already is decided by scripts/deduplicate_records.R, on all the sources together. asideFor
# says of each record why it is to be left out if it repeats none: one whose dataset is left out, one whose label is of a place elsewhere, by
# project$gbif$elsewhere, or not given where its position is outside the boundary, a DNA barcode which doesn't say which specimen it was taken from, or
# one with no collector, date or place.
#
# This script and gbif_sources.csv are shared between the projects by copyFrameworkOut.sh. Source deduplicate_records.R first

# Datasets of barcodes and sequences, taken from the specimens of herbaria
barcode_datasets <- c("International Barcode of Life project (iBOL)", "INSDC Sequences")

read_text_table <- function (path) {
  x <- as.data.frame(readr::read_csv(path, col_types = readr::cols(.default = "c"), na = character(), progress = FALSE))
  x[] <- lapply(x, blank)
  x
}

# The source of each record, the code of its institution, and why its dataset is left out, if it is
source_of <- function (dataset, institution, sources_file) {
  sources <- read_text_table(sources_file)
  row <- coalesce(match(paste("dataset", dataset), paste(sources$by, sources$name)), match(paste("institution", institution), paste(sources$by, sources$name)))
  named <- coalesce(sources$source[row], ifelse(institution != "", institution, dataset))
  data.frame(source = str_remove_all(str_replace_all(named, "[^A-Za-z0-9]+", "_"), "^_|_$"), institutionCode = coalesce(sources$institutionCode[row], institution),
             leaveOut = coalesce(sources$leaveOut[row], ""))
}

# The terms of Darwin Core for GBIF's codes of the kind of a record
basis_of_record <- c(PRESERVED_SPECIMEN = "PreservedSpecimen", HUMAN_OBSERVATION = "HumanObservation", MATERIAL_SAMPLE = "MaterialSample",
                     LIVING_SPECIMEN = "LivingSpecimen", MATERIAL_CITATION = "MaterialCitation", OCCURRENCE = "Occurrence")

read_gbif_records <- function (file, sources_file, elsewhere = NULL) {
  x <- read_text_table(file)
  # One found by its label, whose position is outside the boundary, is of the place, but its position is wrong, e.g. a whole degree, and isn't kept
  named <- startsWith(x$found, "naming")
  x[named, c("decimalLatitude", "decimalLongitude", "coordinateUncertaintyInMeters")] <- ""
  of <- source_of(x$datasetName, x$institutionCode, sources_file)
  source <- of$source

  # The database of crop wild relatives gives the consortium's number of a specimen, and the herbarium's as the collector's
  crop <- x$institutionCode == "CPNWH"
  reported <- ifelse(x$verbatimScientificName == "", x$scientificName, x$verbatimScientificName)
  # A doubt which the source keeps apart from the name, e.g. a qualifier of 'Juncus cf. balticus' beside Juncus balticus, is put back into it, so that
  # the record is read as one named with doubt is from any other source
  qualifier <- if (is.null(x$identificationQualifier)) rep("", nrow(x)) else x$identificationQualifier
  doubt <- str_extract(qualifier, "\\b(cf|aff)\\b|\\?")
  doubted <- !is.na(doubt) & !str_detect(reported, "\\b(cf|aff)\\b|\\?") & str_detect(reported, "^\\S+ [a-z]")
  reported[doubted] <- str_replace(reported[doubted], " ", paste0(" ", c(cf = "cf.", aff = "aff.", "?" = "?")[doubt[doubted]], " "))
  barcode <- x$datasetName %in% barcode_datasets
  label <- ifelse(x$locality == "", x$verbatimLocality, x$locality)
  data.frame(
    source, route = "GBIF", scientificName = without_author(reported, x$taxonRank), verbatimIdentification = reported,
    class = x$class, order = x$order, family = x$family, datasetName = x$datasetName, institutionCode = of$institutionCode,
    basisOfRecord = ifelse(crop, "PreservedSpecimen", coalesce(unname(basis_of_record[x$basisOfRecord]), "Occurrence")), occurrenceID = x$occurrenceID,
    catalogNumber = ifelse(crop, x$recordNumber, x$catalogNumber), recordNumber = ifelse(crop, "", x$recordNumber),
    recordedBy = str_remove_all(x$recordedBy, "<[^>]*>"), individualCount = x$individualCount, eventDate = str_replace_all(x$eventDate, "(\\d{4}-\\d{2}-\\d{2})T[0-9:.]+Z?", "\\1"),
    locality = label, habitat = x$habitat, occurrenceRemarks = x$occurrenceRemarks, verbatimElevation = ifelse(x$elevation == "", "", paste(x$elevation, "m")),
    decimalLatitude = x$decimalLatitude, decimalLongitude = x$decimalLongitude, geodeticDatum = ifelse(x$decimalLatitude == "", "", "WGS84"),
    coordinateUncertaintyInMeters = str_remove(x$coordinateUncertaintyInMeters, "\\.0$"), identifiedBy = x$identifiedBy, dateIdentified = str_sub(x$dateIdentified, 1, 10),
    associatedReferences = paste0("https://www.gbif.org/occurrence/", x$gbifID),
    asideFor = case_when(source == "PMLS" & reported %in% c("Liparis", "Edwardsia") ~ "an animal of the dive survey, a snailfish or anemone, which GBIF takes for the plant genus of the same name",
                         of$leaveOut != "" ~ of$leaveOut,
                         !is.null(elsewhere) & str_detect(label, coalesce(elsewhere, "^$")) ~ "collected elsewhere, by its label",
                         named & label == "" ~ "positioned outside the boundary, and gives no locality",
                         barcode & (x$recordedBy == "" | blank(x$catalogNumber) == "") ~ "a DNA barcode or sequence which doesn't say which specimen it was taken from",
                         x$recordedBy == "" & x$eventDate == "" & label == "" ~ "gives no collector, date or place",
                         TRUE ~ ""))
}

# The records of a catalogue made by checklist-catalogue-alignment-workflow, or fetched for it, in the fields of Darwin Core and with its terms for
# their values, as every project's records are published - all as text, with "" for none:
#   scientificName, for its taxon_name, and verbatimElevation, for its elevation, with its unit
#   basisOfRecord, for GBIF's codes, those of iNaturalist being human observations
#   datasetName, that which GBIF gives each record, by its number there or the key of its dataset, from the download gbif_file
#   institutionCode, the one code by which scripts/gbif_sources.csv has each institution, which GBIF writes in several ways
# Those which are in them already are left as they are, so that it may be used again on its own output. Its other names for a taxon, linkName and
# originalLinkName, are of the assignment to iNaturalist's taxonomy, and are no terms of Darwin Core, so keep their names, and aren't published
in_darwin_core <- function (records, gbif_file = NULL, sources_file = "scripts/gbif_sources.csv") {
  records[] <- lapply(records, function (value) {
    value <- as.character(value)
    ifelse(is.na(value) | value == "NA", "", value)
  })
  either <- function (first, second) if (is.null(first)) second else ifelse(first == "" & second != "", second, first)
  for (term in c("scientificName", "verbatimElevation", "coordinateUncertaintyInMeters")) {
    former <- c(scientificName = "taxon_name", verbatimElevation = "elevation", coordinateUncertaintyInMeters = "coordinateUncertaintyInMetres")[[term]]
    if (former %in% names(records)) {
      value <- records[[former]]
      if (term == "verbatimElevation") value <- ifelse(str_detect(value, "^-?[0-9.]+$"), paste(value, "m"), value)
      if (term %in% names(records)) {
        records[[term]] <- either(records[[term]], value)
        records[[former]] <- NULL
      } else {
        records[[former]] <- value
        names(records)[names(records) == former] <- term
      }
    }
  }
  for (column in setdiff(c("basisOfRecord", "institutionCode", "datasetName"), names(records))) records[[column]] <- rep("", nrow(records))

  # A flora or gallery given as the institution of a record is what it was taken from
  title <- str_detect(records$institutionCode, "Flora ") & records$datasetName == ""
  records$datasetName[title] <- records$institutionCode[title]
  records$institutionCode[title] <- ""
  observation <- records$institutionCode == "iNaturalist" | str_detect(records$occurrenceID, "inaturalist\\.org/observations")
  records$institutionCode[observation & records$institutionCode == ""] <- "iNaturalist"
  records$datasetName[observation & records$datasetName == ""] <- "iNaturalist"
  records$basisOfRecord <- coalesce(unname(basis_of_record[str_to_upper(records$basisOfRecord)]), records$basisOfRecord)
  records$basisOfRecord[observation & records$basisOfRecord == ""] <- "HumanObservation"

  if (length(gbif_file)) {
    gbif <- read_text_table(gbif_file)
    found <- coalesce(gbif$datasetName[match(records$gbifID, gbif$gbifID)],
                      if ("datasetKey" %in% names(records)) gbif$datasetName[match(records$datasetKey, gbif$datasetKey)] else NA_character_, "")
    records$datasetName <- either(records$datasetName, found)
  }
  known <- !observation
  records$institutionCode[known] <- source_of(records$datasetName[known], records$institutionCode[known], sources_file)$institutionCode
  records
}

# The latest download of a source from big_data, by the name given it in scripts/project.R - none if there is none
latest_download <- function (file, suffix = "") {
  tail(sort(list.files("big_data", paste0("^", file, "_\\d{4}_\\d{2}_\\d{2}", suffix, "\\.csv$"), full.names = TRUE)), 1)
}
