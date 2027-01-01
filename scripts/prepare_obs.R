library(dplyr)
library(stringr)

source("scripts/utils.R")
source("scripts/project.R")
source("scripts/source_files.R")

# Reduce columns in obs data for visualisation, and give each record the iNaturalist id of its taxon. Run after
# scripts/prepare_summary_final.R

# The columns of a record which the site uses. They are Darwin Core terms, under the names and with the values which the
# workflow's records have in every project. taxonName is the name by which the checklist, or the working list, has its
# taxon - see scripts/prepare_ultimate_list.R - and genus is read by project$filterObs
catalogueColumns <- c("scientificName", "occurrenceID", "genus", "eventDate", "basisOfRecord", "recordedBy", "decimalLatitude",
                      "decimalLongitude", "coordinateUncertaintyInMeters", "verbatimElevation", "locality",
                      "institutionCode", "datasetName", "catalogNumber", "recordNumber",
                      "identifiedBy", "establishmentMeans", "degreeOfEstablishment", "verbatimIdentification",
                      "georeferenceVerificationStatus", "georeferenceRemarks", "taxonName")

# The records of the 2020 UNESCO nomination's species list are kept among those shown - the story counts them as no
# sightings, by its sightingPredicates in static/local/story/howe-story.vue
rawObs <- timedReadText(file.path("tabular_data", config$ultimateCatalogue)) %>% mutate(checklist = "listed")
# Beside them are those of the taxa kept off the checklist, shown only once the Checklist status filter chooses them
setAside <- set_aside_taxa()
rawObs <- bind_rows(rawObs, timedReadText(sub("consolidated.csv", "not_on_summary.csv", config$consolidatedRecords, fixed = TRUE)) %>%
  filter(scientificName %in% setAside$scientificName, !grepl("curator's decision for this record: DELETE", identificationRemarks, fixed = TRUE)) %>%
  mutate(taxonName = scientificName, checklist = setAside$checklist[match(scientificName, setAside$scientificName)]))

# Every position is that of the source, except of the observations which iNaturalist obscures, for which it gives only one it
# has moved, which are left unmapped
moved <- rawObs$georeferenceRemarks %in% "position obscured by iNaturalist"
rawObs$decimalLatitude[moved] <- NA
rawObs$decimalLongitude[moved] <- NA
wg("{sum(moved)} records left unmapped, their positions obscured by iNaturalist")

# The id of each taxon by its name - that added to the assignment by scripts/prepare_summary_final.R, if any, among them the species held at
# species, whose records are shown though they aren't on the checklist
assigned <- timedReadText(file.path("tabular_data", config$summaryAssigned)) %>% select(taxonName = scientificName, iNaturalistTaxonId)
ids <- bind_rows(timedReadText(file.path("tabular_data", config$addedTaxa)) %>% select(taxonName = scientificName, iNaturalistTaxonId = id), assigned,
                 setAside %>% select(taxonName = scientificName, iNaturalistTaxonId)) %>%
  distinct(taxonName, .keep_all = TRUE)

withId <- rawObs %>%
  select(all_of(c(catalogueColumns, "checklist"))) %>%
  inner_join(ids, by = "taxonName") %>%
  filter(!is.na(iNaturalistTaxonId) & iNaturalistTaxonId != 0) %>%
  relocate(taxonName, .after = last_col())
lost <- setdiff(rawObs$taxonName, withId$taxonName)
wg("Names of records with no taxon, which are not shown: {paste(lost, collapse = ', ')}")

timedWrite(withId, file.path("tabular_data", config$catalogue))

# A record of a cultivated plant is shown as such, but counts neither towards its taxon's reporting status, assigned by
# scripts/assign_reporting_status.R, nor its extirpation probability, computed by scripts/prepare_ultimate_list.R
annotated <- withId %>%
  filter(degreeOfEstablishment %in% "cultivated") %>%
  transmute(occurrenceID, scientificName, eventDate, recordedBy, annotation = "cultivated", excludeFromEP = TRUE,
            note = "Marked as captive or cultivated on iNaturalist.")
timedWrite(annotated, file.path("tabular_data", config$recordAnnotations))
