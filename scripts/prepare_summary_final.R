library(dplyr)
library(stringr)
library(sf)

source("scripts/utils.R")

assignedTaxa <-    timedFread("tabular_data/AHSBR_Tracheophyta_ultimate-merged-summary_2026-06-16-assigned-taxa.csv")
assignedSummary <- timedFread("tabular_data/AHSBR_Tracheophyta_ultimate-merged-summary_2026-06-16-assigned.csv")
assignedSummary$inSummary = 1

# Each species' reporting status, confirmed if found again since 2000, is that of prepare_summary.R, which writes the -orig summary -
# taken from there, so that a change to it needs no fresh assignment of names. Its conservation status is assigned afterwards, by
# scripts/assign_conservation_status.R, in place of any which an earlier assignment holds
origSummary <- timedFread("tabular_data/AHSBR_Tracheophyta_ultimate-merged-summary_2026-06-16-orig.csv")
origMatch <- match(assignedSummary$scientificName, origSummary$scientificName)
assignedSummary$reportingStatus <- origSummary$reportingStatus[origMatch]
assignedSummary <- assignedSummary %>% select(-any_of(c("provincial_concern", "provincial_status", "bc_list", "national_status", "sara_status")))

assignedSummaryDupes <- assignedSummary %>%
  group_by(iNaturalistTaxonId) %>%
  filter(n() > 1)

if (nrow(assignedSummaryDupes > 0)) {
  cat("Warning, there were ", nrow(assignedSummaryDupes), "duplicate entries found in the summary\n")
  assignedSummaryDupes$scientificName
  timedWrite(assignedSummaryDupes, "tabular_data/AHSBR_Tracheophyta_ultimate-merged-summary_2026-06-16-assigned-dupes.csv")
  
  # They are one plant listed under two of its names, e.g. Achnatherum hymenoides and Eriocoma hymenoides, and are listed once, under
  # the name which iNaturalist accepts, having been reported if it was under either. As in prepare_summary.R, it is confirmed if it has
  # been found since 2000, the species list of the 2020 UNESCO nomination being no sighting
  catalogue <- timedFread("tabular_data/AHSBR_Tracheophyta_ultimate-catalogue_2026-06-16-selected-labels.csv")
  sighted <- unique(catalogue$iNaturalistTaxonId[!str_detect(coalesce(catalogue$datasetName, ""), "UNESCO Nomination") &
    suppressWarnings(as.integer(str_sub(as.character(catalogue$eventDate), 1, 4))) %in% 2000:2100])
  assignedSummary <- assignedSummary %>%
    group_by(iNaturalistTaxonId) %>%
    arrange(scientificName != iNaturalistTaxonName, .by_group = TRUE) %>%
    mutate(reportingStatus = case_when(n() == 1 | !any(reportingStatus %in% c("reported", "confirmed")) ~ reportingStatus,
                                       iNaturalistTaxonId %in% sighted ~ "confirmed", TRUE ~ "reported"),
           provenance_status = if (any(provenance_status %in% "voucher")) "voucher" else provenance_status,
           solow_EP = if (all(is.na(solow_EP))) solow_EP else min(solow_EP, na.rm = TRUE)) %>%
    slice(1) %>%
    ungroup()
}

merged <- assignedTaxa %>%
  full_join(assignedSummary %>% select(-c("iNaturalistTaxonName")), by = c("id" = "iNaturalistTaxonId"))

merged <- merged %>% select(-c("kingdom", "phylum", "class", "order", "infraorder", "superfamily", "subfamily", "genus", "family",
                               "subphylum", "subclass", "superorder", "tribe"))

# Many EP are missing
merged <- merged %>% mutate(solow_EP = coalesce(solow_EP, 0))

timedWrite(merged, "tabular_data/AHSBR_Tracheophyta_ultimate-merged-summary_2026-06-16-prepared-taxa.csv")
