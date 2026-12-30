library(dplyr)
library(stringr)
library(sf)

source("scripts/utils.R")

assignedTaxa <-    timedFread("tabular_data/AHSBR_Tracheophyta_ultimate-merged-summary_2026-06-16-assigned-taxa.csv")
assignedSummary <- timedFread("tabular_data/AHSBR_Tracheophyta_ultimate-merged-summary_2026-06-16-assigned.csv")
assignedSummary$inSummary = 1

# Each species' provincial concern, judged from its BC list and national statuses, and its reporting status, confirmed if found again since
# 2000, are those of prepare_summary.R, which writes the -orig summary - taken from there, so that a change to either
# needs no fresh assignment of names
origSummary <- timedFread("tabular_data/AHSBR_Tracheophyta_ultimate-merged-summary_2026-06-16-orig.csv")
origMatch <- match(assignedSummary$scientificName, origSummary$scientificName)
assignedSummary$provincial_concern <- origSummary$provincial_concern[origMatch]
assignedSummary$reportingStatus <- origSummary$reportingStatus[origMatch]
# And its conservation status - provincial rank, BC list, COSEWIC status and SARA listing
for (column in c("provincial_status", "bc_list", "national_status", "sara_status")) {
  assignedSummary[[column]] <- origSummary[[column]][origMatch]
}

assignedSummaryDupes <- assignedSummary %>%
  group_by(iNaturalistTaxonId) %>%
  filter(n() > 1)

if (nrow(assignedSummaryDupes > 0)) {
  cat("Warning, there were ", nrow(assignedSummaryDupes), "duplicate entries found in the summary")
  assignedSummaryDupes$scientificName
  timedWrite(assignedSummaryDupes, "tabular_data/AHSBR_Tracheophyta_ultimate-merged-summary_2026-06-16-assigned-dupes.csv")
  
  toRemove <- assignedSummaryDupes
  
  assignedSummary <- assignedSummary %>%
    anti_join(toRemove %>% select(scientificName, iNaturalistTaxonId), 
              by = c("scientificName", "iNaturalistTaxonId"))
}

merged <- assignedTaxa %>%
  full_join(assignedSummary %>% select(-c("iNaturalistTaxonName")), by = c("id" = "iNaturalistTaxonId"))

merged <- merged %>% select(-c("kingdom", "phylum", "class", "order", "infraorder", "superfamily", "subfamily", "genus", "family",
                               "subphylum", "subclass", "superorder", "tribe"))

# Many EP are missing
merged <- merged %>% mutate(solow_EP = coalesce(solow_EP, 0))

timedWrite(merged, "tabular_data/AHSBR_Tracheophyta_ultimate-merged-summary_2026-06-16-prepared-taxa.csv")
