library(dplyr)
library(stringr)

source("scripts/utils.R")
source("scripts/project.R")
source("scripts/review_key.R")

# Build the ultimate checklist and catalogue of the Átl’ḵa7tsem/Howe Sound Biosphere's vascular plants - the first step of
# the project's data preparation, before scripts/prepare_summary.R and scripts/prepare_obs.R. The records, and which taxa
# are on the checklist, come from the workflow in workflow/, run before this - see its README.md. The description of each
# taxon is that of the synthesis of the region's Biodiversity Review in adfsimon-bioinfo. The sources are named in
# bioreportr-prep.yaml, and the settings, e.g. the dataset which is a list rather than sightings, are in project$ultimate of scripts/project.R.
# No decision on a name or record is made here, but in the workflow

settings <- project$ultimate
source_file <- function (name) file.path(settings$sourceRoot, config[[name]])

# Every column is read as text, and "NA" as an empty field, as the sources write no missing values otherwise. fread
# leaves doubled the quotes escaped within a quoted field which also holds the separator, e.g. a locality
# "Black Tusk, The: original label reads ""Black Tusk Ridge""", which are undoubled here
read_text <- function (file) {
  frame <- timedFread(file, colClasses = "character", na.strings = NULL)
  frame[] <- lapply(frame, function (column) {
    column <- ifelse(is.na(column) | column == "NA", "", column)
    str_replace_all(column, fixed('""'), '"')
  })
  frame
}

synthesis <- read_text(source_file("synthesisSummary"))
review <- read_text(source_file("reviewSummary"))
catalogue <- read_text(config$consolidatedRecords)
working <- common_working_list()
checklist <- working$scientificName[working$goes_to == "checklist"]

# The entries of the synthesis with no reporting status are stubs not yet resolved to a taxon, and are set aside
isStub <- synthesis$reportingStatus == ""
stubs <- synthesis[isStub, ]
summary <- synthesis[!isStub, ]

# The catalogue's records are named as the working list names and counts them: one named only to a species of which the checklist has a single
# infrataxon is counted with that, and stays at the species if it has more - rule 3 of notes/curatorial-rules.md
catalogue$taxonName <- names_now(read_text("workflow/keys/common_review_key.csv"))$of_record(catalogue$scientificName, catalogue$identificationRemarks)
wg("Records named only to species, counted with the one infrataxon of the checklist: {paste(sort(unique(catalogue$taxonName[catalogue$taxonName != catalogue$scientificName])), collapse = ', ')}")

# The taxa of the checklist missing from the synthesis are restored from the summary of the 2024 review, and those which
# the workflow has since added, from its own summary
summary <- summary[summary$scientificName %in% checklist, ]
restored <- review[review$scientificName %in% setdiff(checklist, summary$scientificName), names(summary)]
summary <- rbind(summary, restored)
workflowSummary <- read_text(config$workflowSummary)
workflowSummary <- workflowSummary[workflowSummary$Taxon %in% setdiff(checklist, summary$scientificName), ]
if (nrow(workflowSummary) > 0) {
  added <- summary[rep(NA_integer_, nrow(workflowSummary)), ]
  added[] <- ""
  described <- c(scientificName = "Taxon", scientificNameAuthorship = "Taxon.Author", subtaxonAuthorship = "Subtaxon.Author",
    commonName = "Common.Name", kingdom = "Kingdom", phylum = "Phylum", subphylum = "Subphylum", class = "Class", subclass = "Subclass",
    order = "Order", suborder = "Suborder", family = "Family", subfamily = "Subfamily", tribe = "Tribe", genus = "Genus",
    specificEpithet = "Species", hybrid = "Hybrid", subspecies = "Subspecies", variety = "Variety", establishmentMeans = "Origin",
    provincialStatus = "Provincial.Status", nationalStatus = "National.Status", notes = "Notes", ID = "ID")
  added[names(described)] <- workflowSummary[described]
  # Assigned from its records by scripts/assign_reporting_status.R
  added$reportingStatus <- "reported"
  added$statsCode <- "VAS"
  summary <- rbind(summary, added)
}
stopifnot(setequal(summary$scientificName, checklist))
# A taxon which the synthesis has as historical, though it was first reported since 2000, is new
firstYear <- suppressWarnings(as.integer(substr(summary$firstReported, 1, 4)))
summary$reportingStatus <- ifelse(summary$reportingStatus == "reported" & firstYear %in% 2000:2100, paste("new", firstYear), summary$reportingStatus)
# Sorted by name, a hybrid's sign aside, in the order of the characters' code points
summary <- summary[order(str_replace(summary$scientificName, fixed("× "), ""), method = "radix"), ]
wg("{nrow(stubs)} stubs set aside | restored from the 2024 review: {paste(restored$scientificName, collapse = ', ')} | added by the workflow: {paste(workflowSummary$Taxon, collapse = ', ')}")
wg("Species whose records stay at species: {paste(sort(setdiff(catalogue$taxonName, summary$scientificName), method = 'radix'), collapse = ', ')}")
wg("Taxa of the checklist without a record: {paste(setdiff(checklist, catalogue$taxonName), collapse = ', ')}")
catalogue$linkName <- catalogue$taxonName

# The records of a dataset which is a species list rather than sightings, which count in no analysis of sightings
listOnly <- str_detect(catalogue$datasetName, settings$listOnlyDatasets)
# Nor do those of cultivated plants, e.g. captive observations of iNaturalist
cultivated <- catalogue$degreeOfEstablishment == "cultivated"
wg("{sum(listOnly)} records of a species list rather than sightings, and {sum(cultivated)} of cultivated plants, are excluded from Solow's analysis")

# The probability that each taxon is extirpated, by solow_ep of scripts/utils.R, as in every project, from the years of its sightings, over the
# period of all of them, so that it follows the records as they are brought up to date
sighted <- catalogue[!listOnly & !cultivated, ] %>% mutate(year = suppressWarnings(as.integer(substr(eventDate, 1, 4))))
dated_years <- sighted$year[!is.na(sighted$year)]
solowByTaxon <- sighted %>% filter(!is.na(year)) %>% group_by(taxonName) %>%
  summarise(solow_EP = round(solow_ep(year, min(dated_years), max(dated_years)), 3), .groups = "drop")
wg("Extirpation probabilities over {min(dated_years)} to {max(dated_years)}")

# A taxon is vouchered if any record of it is a preserved specimen
vouchered <- unique(catalogue$taxonName[catalogue$basisOfRecord %in% c("PRESERVED_SPECIMEN", "PreservedSpecimen")])

ranks <- c("kingdom", "phylum", "subphylum", "superclass", "class", "subclass", "superorder", "order", "suborder",
           "superfamily", "family", "subfamily", "tribe", "hybrid", "subspecies", "variety")
# The provincial status of taxa whose rank or its year in the synthesis is out of date is corrected
corrections <- read_text(file.path("tabular_data", config$provincialStatusCorrections))
corrected <- match(summary$scientificName, corrections$taxonName)
summary$provincialStatus <- ifelse(is.na(corrected), summary$provincialStatus, corrections$provincial_conservation_status[corrected])
wg("{sum(!is.na(corrected))} provincial statuses corrected")

list <- data.frame(taxonName = summary$scientificName, taxon_author = summary$scientificNameAuthorship,
  subtaxon_author = summary$subtaxonAuthorship, commonName = summary$commonName, check.names = FALSE)
list[ranks] <- summary[ranks]
list <- cbind(list, data.frame(
  introduction_status = summary$establishmentMeans,
  provincial_conservation_status = summary$provincialStatus,
  national_conservation_status = summary$nationalStatus,
  occurrence_status = summary$reportingStatus,
  observation = summary$iNatObservationStatus,
  last_record_date = summary$lastReported,
  last_record_observer = summary$lastReportedBy,
  # sic - the column's name as the checklist has always had it
  last_record_soruce = summary$lastReportedSource,
  last_record_ID = summary$lastReportedCollectionNumber,
  gbif_ID = summary$lastReportedGBIF,
  first_record_date = summary$firstReported,
  first_record_observer = summary$firstReportedBy,
  linkTaxonID = "",
  notes = summary$notes,
  ID = summary$ID,
  stats_code = summary$statsCode,
  linkName = summary$scientificName))
list$graminoid_status <- ifelse(list$family %in% c("Poaceae", "Cyperaceae", "Juncaceae", "Typhaceae"), "graminoid", "non-graminoid")
list$infrataxon_status <- ifelse(str_detect(list$taxonName, " (?:ssp|subsp|var)\\. "), "infrataxon", "non-infrataxon")
list$national_concern <- ifelse(str_trim(list$national_conservation_status) != "", "concern", "unknown")
list$provenance_status <- ifelse(list$taxonName %in% vouchered, "voucher",
  ifelse(list$taxonName %in% catalogue$taxonName, "no_voucher", "unknown"))
# The first and last sighting of each taxon, and whether iNaturalist has it, from the records themselves
dated <- sighted[sighted$eventDate != "", ]
dated <- dated[order(dated$eventDate, method = "radix"), ]
last <- dated[nrow(dated) + 1 - match(list$taxonName, rev(dated$taxonName)), ]
first <- dated[match(list$taxonName, dated$taxonName), ]
source_of <- function (rows) ifelse(rows$institutionCode %in% "", rows$datasetName, rows$institutionCode)
list <- list %>% mutate(
  observation = ifelse(taxonName %in% sighted$taxonName[sighted$institutionCode == "iNaturalist"], "observed", "unobserved"),
  last_record_date = last$eventDate, last_record_observer = last$recordedBy, last_record_soruce = source_of(last),
  last_record_ID = last$catalogNumber, gbif_ID = "", first_record_date = first$eventDate, first_record_observer = first$recordedBy)
list$solow_EP <- solowByTaxon$solow_EP[match(list$taxonName, solowByTaxon$taxonName)]

timedWrite(list, file.path("tabular_data", config$list))
timedWrite(stubs, file.path("tabular_data", config$unresolvedStubs))
timedWrite(catalogue, file.path("tabular_data", config$ultimateCatalogue))

# Next: scripts/prepare_summary.R
