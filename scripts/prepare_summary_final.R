library(dplyr)
library(stringr)
library(sf)

source("scripts/utils.R")
source("scripts/project.R")

assignedTaxa <-    timedFread(file.path("tabular_data", config$summaryAssignedTaxa))
assignedSummary <- timedFread(file.path("tabular_data", config$summaryAssigned))
origSummary <- timedFread(file.path("tabular_data", config$summaryOrig))

# --- The taxa which the assignment of names lacks -------------------------------------------------------------------

# Those which the workflow has added to the checklist since names were assigned, and the species which its working list holds at
# species, each known by the iNaturalist id of the working list. What iNaturalist has of them is asked of its API once,
# and kept in the file named addedTaxa in bioreportr-prep.yaml, so that only a taxon new to it is asked about on running again
added_file <- file.path("tabular_data", config$addedTaxa)
working <- common_working_list()
infrataxa <- origSummary$scientificName[str_detect(origSummary$scientificName, " (ssp|var|f)\\. ")]
several <- names(which(table(word(infrataxa, 1, 2)) > 1))
# So is an infrataxon which was assigned the id of its species, iNaturalist having it within that, where the records naming only the
# species may be of another, e.g. Stellaria borealis ssp. borealis, of which ssp. sitchana is now a species. With an id of its own it is
# told from them
unsplit <- assignedSummary$scientificName[assignedSummary$iNaturalistTaxonId %in%
  working$taxonID[working$decision == "held at species" & working$scientificName %in% several] & assignedSummary$scientificName %in% infrataxa]
wg("Told from the records of their species: {paste(unsplit, collapse = ', ')}")
assignedSummary <- assignedSummary %>% filter(!scientificName %in% unsplit)
wanted <- working %>%
  filter(scientificName %in% setdiff(origSummary$scientificName, assignedSummary$scientificName) | decision == "held at species") %>%
  transmute(scientificName, id = as.integer(taxonID))
added <- if (file.exists(added_file)) timedFread(added_file) %>% filter(scientificName %in% wanted$scientificName) else NULL
unknown <- wanted %>% filter(!scientificName %in% added$scientificName)
if (nrow(unknown) > 0) {
  results <- jsonlite::fromJSON(paste0("https://api.inaturalist.org/v1/taxa/", paste(unknown$id, collapse = ","), "?per_page=30"),
                                simplifyVector = FALSE)$results
  found <- match(unknown$id, vapply(results, function (r) as.integer(r$id), integer(1)))
  if (anyNA(found)) {
    stop("iNaturalist has no taxon of the id of ", paste(unknown$scientificName[is.na(found)], collapse = ", "))
  }
  field <- function (get) vapply(results[found], function (r) get(r) %||% "", character(1))
  added <- bind_rows(added, unknown %>% mutate(iNaturalistTaxonName = field(function (r) r$name),
    commonName = field(function (r) r$preferred_common_name), rank = field(function (r) r$rank),
    iNaturalistTaxonImage = field(function (r) r$default_photo$medium_url)))
}
added <- added %>% arrange(scientificName)
timedWrite(added, added_file)
wg("Taxa added to those assigned, or held at species: {paste(added$scientificName, collapse = ', ')}")

# A species held at species is put in the tree of taxa above its infrataxa. Its records are then shown, though it isn't on the
# checklist and is never counted beside its infrataxa. One whose id a taxon of the checklist has already, or will have by
# scripts/taxon_id_corrections.csv, is that taxon, and one with a single infrataxon on the checklist has no records of its own -
# see scripts/prepare_ultimate_list.R
held <- added %>%
  filter(!scientificName %in% origSummary$scientificName, !id %in% assignedSummary$iNaturalistTaxonId,
         !id %in% timedFread("scripts/taxon_id_corrections.csv")$correctId,
         scientificName %in% several)

genusOf <- function (name) assignedTaxa$id[match(paste("genus", word(name, 1)), paste(assignedTaxa$rank, assignedTaxa$iNaturalistTaxonName))]
newlyListed <- added %>% filter(scientificName %in% origSummary$scientificName, !scientificName %in% assignedSummary$scientificName)
assignedSummary <- bind_rows(assignedSummary, newlyListed %>%
  transmute(scientificName, iNaturalistTaxonId = id, iNaturalistTaxonName, species = word(iNaturalistTaxonName, 2),
            subspecies = ifelse(rank == "subspecies", iNaturalistTaxonName, ""), variety = ifelse(rank == "variety", iNaturalistTaxonName, "")))

# A taxon which has left the checklist since names were assigned leaves the tree
left <- assignedSummary %>% filter(!scientificName %in% origSummary$scientificName)
wg("Taxa no longer on the checklist: {paste(left$scientificName, collapse = ', ')}")
assignedSummary <- assignedSummary %>% filter(scientificName %in% origSummary$scientificName)
assignedTaxa <- assignedTaxa %>%
  filter(!id %in% setdiff(left$iNaturalistTaxonId, c(assignedSummary$iNaturalistTaxonId, parentId))) %>%
  bind_rows(bind_rows(held, newlyListed) %>% filter(!id %in% assignedTaxa$id) %>%
    transmute(id, parentId = genusOf(scientificName), iNaturalistTaxonName, commonName, rank, iNaturalistTaxonImage))
stopifnot(!anyNA(assignedTaxa$parentId[assignedTaxa$rank != "stateofmatter"]))
# One which iNaturalist now has as a species, e.g. Stellaria sitchana, stays beside it
heldId <- held$id[match(word(assignedSummary$scientificName, 1, 2), held$scientificName)]
heldId[assignedTaxa$rank[match(assignedSummary$iNaturalistTaxonId, assignedTaxa$id)] %in% "species"] <- NA
aboveIt <- heldId[match(assignedTaxa$id, assignedSummary$iNaturalistTaxonId)]
assignedTaxa$parentId <- ifelse(is.na(aboveIt), assignedTaxa$parentId, aboveIt)

# --- The summary --------------------------------------------------------------------------------------------------

assignedSummary$inSummary = 1

# What the -orig summary, written by prepare_summary.R, has of each taxon is taken from there, so that a change to it needs no fresh
# assignment of names. Its conservation status is assigned afterwards, by scripts/assign_conservation_status.R, in place of
# any which an earlier assignment holds
origMatch <- match(assignedSummary$scientificName, origSummary$scientificName)
for (column in setdiff(names(origSummary), "scientificName")) {
  assignedSummary[[column]] <- origSummary[[column]][origMatch]
}
assignedSummary <- assignedSummary %>% select(-any_of(c("provincial_concern", "provincial_status", "bc_list", "national_status", "sara_status")))

assignedSummaryDupes <- assignedSummary %>%
  group_by(iNaturalistTaxonId) %>%
  filter(n() > 1)

if (nrow(assignedSummaryDupes > 0)) {
  cat("Warning, there were ", nrow(assignedSummaryDupes), "duplicate entries found in the summary\n")
  assignedSummaryDupes$scientificName
  timedWrite(assignedSummaryDupes, file.path("tabular_data", config$summaryAssignedDupes))
  
  # They are one plant listed under two of its names, e.g. Achnatherum hymenoides and Eriocoma hymenoides, and are listed once, under
  # the name which iNaturalist accepts, having been reported if it was under either, and confirmed if it has been found since 2000
  # under either. scripts/assign_reporting_status.R then assigns its status from its records
  assignedSummary <- assignedSummary %>%
    group_by(iNaturalistTaxonId) %>%
    arrange(scientificName != iNaturalistTaxonName, .by_group = TRUE) %>%
    mutate(reportingStatus = case_when(n() == 1 | !any(reportingStatus %in% c("reported", "confirmed")) ~ reportingStatus,
                                       any(reportingStatus != "reported") ~ "confirmed", TRUE ~ "reported"),
           provenance_status = if (any(provenance_status %in% "voucher")) "voucher" else provenance_status,
           solow_EP = if (all(is.na(solow_EP))) solow_EP else min(solow_EP, na.rm = TRUE)) %>%
    slice(1) %>%
    ungroup()
}

merged <- assignedTaxa %>%
  full_join(assignedSummary %>% select(-c("iNaturalistTaxonName")), by = c("id" = "iNaturalistTaxonId"))

merged <- merged %>% select(-c("kingdom", "phylum", "class", "order", "infraorder", "superfamily", "subfamily", "genus", "family",
                               "subphylum", "subclass", "superorder", "tribe"))

# A taxon without a dated sighting has no EP

timedWrite(merged, file.path("tabular_data", config$summary))
