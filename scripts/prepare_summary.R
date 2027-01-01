library(dplyr)
library(tidyr)
library(stringr)
library(sf)

source("scripts/utils.R")
source("scripts/project.R")

# reduce columns ready for assignment

rawList <- timedFread(file.path("tabular_data", config$list))

# As on the W̱SÁNEĆ/Saanich Peninsula, a species is historical - "reported" - if it was reported in the past but has not
# been recorded since 2000, and confirmed if it has been found again since then. A historically reported species with
# a dated record since 2000 is therefore confirmed. A record of a cultivated plant does not count, nor does the species list of
# the 2020 UNESCO nomination, whose entries have no date
catalogue <- timedFread(file.path("tabular_data", config$ultimateCatalogue))
sightedSince2000 <- unique(catalogue$taxonName[!(catalogue$degreeOfEstablishment %in% "cultivated") &
  suppressWarnings(as.integer(substr(as.character(catalogue$eventDate), 1, 4))) >= 2000])
refound <- rawList$occurrence_status == "reported" & rawList$taxonName %in% sightedSince2000
wg("{sum(refound)} historically reported species found again since 2000 are confirmed: {paste(rawList$taxonName[refound], collapse = ', ')}")
rawList$occurrence_status[refound] <- "confirmed"

reducedList <- rawList %>% select(c("taxonName", "introduction_status", "occurrence_status", "infrataxon_status", "provenance_status", "solow_EP", "phylum"))
reducedList <- reducedList %>% rename("reportingStatus" = "occurrence_status", "scientificName" = "taxonName")

timedWrite(reducedList, file.path("tabular_data", config$summaryOrig))

# Next: node node_modules/imerss-bioinfo/src/assignBNames.js tabular_data/AHSBR_Tracheophyta_ultimate-merged-summary_2026-06-16-orig.csv --DwCA --swaps tabular_data/taxon-swaps.csv
# if many taxa have changed - the few which it lacks are added by the next script -
# then scripts/prepare_summary_final.R, scripts/prepare_obs.R and scripts/intersectShapes.R, and last, in this order:
#   scripts/assign_reporting_status.R - whether each taxon is confirmed, historical or new, by its records before and since 2000
#   scripts/assign_conservation_status.R - the conservation status and origin of each taxon, from the BC CDC's rankings
#   scripts/assign_accepted_names.R - its accepted name, by the rules of notes/curatorial-rules.md
#   scripts/prepare_curation_history.R and scripts/prepare_excluded_taxa.R
