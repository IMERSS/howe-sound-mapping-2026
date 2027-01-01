library(dplyr)
library(stringr)

source("scripts/utils.R")
source("scripts/project.R")
source("scripts/source_files.R")

# Bring the taxa which checklist-catalogue-alignment-workflow kept off the list, and their records, into the story's
# data, beside the list's own, so that the Atlas may show them and Living Data curate them once they are chosen through
# its Checklist status filter, which shows the list's own alone until another status is chosen - see
# bioreportr-checklistStatusFilter.vue. Nothing here changes the list's own taxa or records, or anything counted from
# them: the taxa added are never inSummary, and every record is marked by its checklist status.
#   1. The taxa - those assigned to the iNaturalist taxonomy by assignBNames.js from the file written by
#      scripts/prepare_set_aside_taxa.R, and any of their parents not already in the summary - are added to the prepared
#      summary, each marked by its checklist_status, "excluded" or "underReview". A taxon assigned to the id of one of the
#      list's own taxa is the list's already, under that name, and is reported and left out.
#   2. The records, of these and of the list's own taxa alike, are those which the workflow has pooled from the project's sources, in
#      workflow/synthesized, each with its `checklist`, the status of its taxon, those of the list's own being marked "listed". A project
#      whose own scripts/prepare_obs.R prepares its records has them so marked by that already, and here they are only checked.
# The taxa restored to the checklist - those the working list carries to it by its own rules, but missing from the
# ultimate list, see working_list_restored in scripts/utils.R - are added as the others, but listed: counted in the
# summary as its own, and their records marked "listed" - only those which the list itself would hold, the research grade
# observations and the records of other kinds - their reporting status then assigned from them by
# scripts/assign_reporting_status.R.
# Run after scripts/prepare_summary_final.R and scripts/assign_conservation_status.R, which rewrite the summary, and
# before scripts/intersectShapes.R, which labels the records with their regions. It may be run again, replacing what it
# added before.
# This script is shared between the projects by copyFrameworkOut.sh

clean <- function (x) {
  x <- str_squish(as.character(x))
  replace(x, is.na(x) | x %in% c("NA", "Na", "N/A", "na"), "")
}

# ── 1. The taxa ────────────────────────────────────────────

# What an earlier run added is removed - the rows it added, marked set_aside_added, and its marks on the rows which were
# there before - so that the step may be run again
summary <- read_summary()
if ("set_aside_added" %in% names(summary)) {
  summary <- summary %>% filter(!(set_aside_added %in% c(TRUE, "TRUE")))
}
summary <- summary %>%
  select(-any_of(c("checklist_status", "set_aside_added"))) %>%
  mutate(id = as.character(id), parentId = as.character(parentId))
listed_ids <- summary$id[!is.na(summary$inSummary) & summary$inSummary == 1]

assigned <- timedFread(file.path("tabular_data", config$setAsideAssigned)) %>%
  mutate(id = clean(iNaturalistTaxonId), scientificName = clean(scientificName)) %>%
  filter(id != "" & id != "0")
assignedTaxa <- timedFread(file.path("tabular_data", config$setAsideAssignedTaxa)) %>%
  mutate(id = as.character(id), parentId = as.character(parentId))

already <- assigned %>% filter(id %in% listed_ids)
if (nrow(already) > 0) {
  message("Left out ", nrow(already), " taxa kept off the list whose id is that of one of the list's own taxa: ",
          paste(already$scientificName, collapse = ", "))
}
restored_names <- working_list_restored()
setAside <- assigned %>%
  filter(!(id %in% listed_ids)) %>%
  distinct(id, .keep_all = TRUE) %>%
  select(id, scientificName, taxon_rank, introduction_status, checklist_status) %>%
  # A taxon restored to the checklist is marked "listed", so that its records are added as the list's own
  mutate(checklist_status = ifelse(scientificName %in% restored_names, "listed", checklist_status))
restored_ids <- setAside$id[setAside$checklist_status == "listed"]
missing_restored <- setdiff(restored_names, setAside$scientificName)
if (length(missing_restored)) {
  warning("Taxa to restore to the checklist which are not among the taxa set aside: ", paste(missing_restored, collapse = ", "))
}

# Every taxon of the assignment not already in the summary - the taxa kept off the list and their parents
newTaxa <- assignedTaxa %>%
  filter(!(id %in% summary$id)) %>%
  select(any_of(names(summary))) %>%
  left_join(setAside %>% rename(sa_name = scientificName, sa_rank = taxon_rank, sa_intro = introduction_status),
            by = "id") %>%
  mutate(scientificName = ifelse(!is.na(sa_name), sa_name, if ("scientificName" %in% names(.)) scientificName else NA),
         taxon_rank = ifelse(!is.na(sa_rank), sa_rank, if ("taxon_rank" %in% names(.)) taxon_rank else NA),
         introduction_status = ifelse(!is.na(sa_intro), sa_intro, if ("introduction_status" %in% names(.)) introduction_status else NA),
         checklist_status = ifelse(is.na(checklist_status), "", checklist_status),
         set_aside_added = TRUE) %>%
  select(-sa_name, -sa_rank, -sa_intro)
# A taxon kept off the list may be a parent already in the summary, e.g. a species whose variety is listed - it is
# marked there, without being counted as in the summary
inSummaryParents <- setAside %>% filter(id %in% summary$id)

summaryOut <- summary %>%
  mutate(checklist_status = ifelse(id %in% inSummaryParents$id & (is.na(inSummary) | inSummary != 1),
                                   setAside$checklist_status[match(id, setAside$id)], ""),
         set_aside_added = FALSE) %>%
  bind_rows(newTaxa)
message("Added ", nrow(newTaxa), " taxa to the summary, of which ", sum(newTaxa$checklist_status != ""),
        " kept off the list and the rest their parents; marked ", sum(summaryOut$checklist_status != "" & summaryOut$id %in% summary$id),
        " taxa already present; restored ", length(restored_ids), " to the checklist")

# ── 2. Their records ───────────────────────────────────────

# Every record comes from the workflow's pool, with the decisions on single records applied, each by the taxon it is of: one of a taxon on the
# checklist is listed, and one of a taxon kept off it has the status of that. What the workflow left out, and the repeats which it eliminated, are
# not among them - see workflow/scripts/write_one_DwC_file_per_source.R
marked <- summaryOut %>% filter(checklist_status != "")
if ("scripts/prepare_obs.R" %in% project$update$steps) {
  obs <- timedReadText(project$obsFile)
  # The names whose id is that of one of the list's own taxa, left out above
  repeated <- obs$checklist != "listed" & !obs$iNaturalistTaxonId %in% marked$id
  if (any(repeated)) {
    message(sum(repeated), " records are of a name whose id is that of a taxon of the checklist, so are not shown: ", paste(unique(obs$scientificName[repeated]), collapse = ", "))
  }
  obs <- obs[!repeated, ]
} else {
  obs <- consolidated_records()

  # Those of a taxon whose id scripts/assign_accepted_names.R has corrected are under the id it gave them, which a summary prepared afresh
  # doesn't have until that is run again
  corrections <- timedFread("scripts/taxon_id_corrections.csv", colClasses = "character")
  own_id <- function (rows) coalesce(corrections$correctId[match(paste(rows$scientificName, rows$id), paste(corrections$name, corrections$id))], rows$id)
  listed_rows <- summaryOut %>% filter(id %in% c(listed_ids, restored_ids))
  restored_ids <- unique(c(restored_ids, own_id(listed_rows %>% filter(id %in% restored_ids))))
  status <- ifelse(obs$iNaturalistTaxonId %in% c(listed_rows$id, own_id(listed_rows)), "listed",
                   coalesce(marked$checklist_status[match(obs$iNaturalistTaxonId, marked$id)], marked$checklist_status[match(obs$iNaturalistTaxonId, own_id(marked))], ""))
  # A taxon restored to the list keeps only the records the list holds - its observations of research grade, and its records of other kinds
  status[obs$iNaturalistTaxonId %in% restored_ids & !(obs$identificationVerificationStatus %in% c("", "research"))] <- ""
  lost <- intersect(obs$scientificName[status == ""], unlist(summary[summary$id %in% listed_ids, intersect(c("scientificName", "acceptedName"), names(summary))]))
  if (length(lost)) {
    stop("The records of these taxa would be lost, though they are on the checklist, being under another id: ", paste(lost, collapse = ", "))
  }
  if (any(status == "")) {
    message(sum(status == ""), " records are of no taxon of the site, so are not shown: ", paste(head(unique(obs$scientificName[status == ""]), 40), collapse = ", "))
  }
  obs$checklist <- status
  obs <- obs %>% filter(checklist != "") %>% select(-identificationVerificationStatus)
}
message("Records: ", paste(names(table(obs$checklist)), table(obs$checklist), collapse = ", "))

timedWrite(obs, project$obsFile)

# ── 3. The taxa restored to the checklist ──────────────────

summaryOut <- summaryOut %>%
  mutate(restored = id %in% restored_ids,
         inSummary = ifelse(restored, 1, inSummary),
         checklist_status = ifelse(restored, "", checklist_status),
         # Its epithets, as the assignment to the iNaturalist taxonomy gives those of the list's own taxa - the species'
         # epithet, and the full name at its own rank of a subspecies or variety - by which the checklist shows an
         # infrataxon in place of its species
         species = ifelse(restored & coalesce(species, "") == "", word(iNaturalistTaxonName, 2), species),
         subspecies = ifelse(restored & rank == "subspecies" & coalesce(subspecies, "") == "", iNaturalistTaxonName, subspecies),
         variety = ifelse(restored & rank == "variety" & coalesce(variety, "") == "", iNaturalistTaxonName, variety)) %>%
  select(-restored)
message("Restored to the checklist: ", paste(summaryOut$scientificName[summaryOut$id %in% restored_ids], collapse = ", "))
write_summary(summaryOut)
cat("Next: Rscript scripts/assign_reporting_status.R, then scripts/intersectShapes.R, then the build - R/build.R packs the records and taxa\n")
