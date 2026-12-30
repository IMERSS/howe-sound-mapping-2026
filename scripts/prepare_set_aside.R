library(dplyr)
library(stringr)

source("scripts/utils.R")
source("scripts/project.R")

# Bring the taxa which checklist-catalogue-alignment-workflow kept off the list, and their records, into the story's
# data, beside the list's own, so that the Atlas may show them and Living Data curate them once they are chosen through
# its Checklist status filter, which shows the list's own alone until another status is chosen - see
# bioreportr-checklistStatusFilter.vue. Nothing here changes the list's own taxa or records, or anything counted from
# them: the taxa added are never inSummary, and every record is marked by its checklist status.
#   1. The taxa - those assigned to the iNaturalist taxonomy by assignBNames.js from the file written by
#      scripts/prepare_set_aside_taxa.R, and any of their parents not already in the summary - are added to the prepared
#      summary, each marked by its checklist_status, "excluded" or "underReview". A taxon assigned to the id of one of the
#      list's own taxa is the list's already, under that name, and is reported and left out.
#   2. Their records, from the penultimate catalogue, a file of big_data (not checked in), are matched to them by
#      iNaturalist id, or by the names and synonyms under which the working list knows them, and shaped as
#      scripts/prepare_obs.R shapes the list's records. They are added to the prepared catalogue, each with its
#      `checklist`, the status of its taxon, the list's own records being marked "listed". A record which the catalogue
#      already holds under one of the list's taxa is left out, so that no record is counted twice.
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
  ifelse(is.na(x) | x %in% c("NA", "Na", "N/A", "na"), "", x)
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

marked <- summaryOut %>% filter(checklist_status != "")
working <- if (is.null(config$workingList)) NULL else timedFread(file.path("tabular_data", config$workingList))

# The names under which each taxon kept off the list may be catalogued: its own, and the working list's link name and
# synonyms, separated by ";" in its verbatim names
names_of <- function (name) {
  row <- if (is.null(working)) NULL else working[working[[project$curation$nameColumn]] == name, ]
  extra <- if (is.null(row) || nrow(row) == 0) character() else
    c(row$link_name[1], str_split(row$verbatim_taxon_name[1], ";")[[1]])
  names <- str_trim(c(name, extra))
  unique(names[!is.na(names) & names != ""])
}
name_index <- bind_rows(lapply(seq_len(nrow(marked)), function (i)
  tibble(name = names_of(marked$scientificName[i]), id = marked$id[i]))) %>%
  group_by(name) %>% filter(n_distinct(id) == 1) %>% ungroup() %>% distinct()

catalogue <- timedFread(file.path("big_data", config$penultimateCatalogue)) %>%
  mutate(linkTaxonID = clean(linkTaxonID))
byId <- match(catalogue$linkTaxonID, marked$id)
byName <- coalesce(match(catalogue$linkName, name_index$name), match(catalogue$originalLinkName, name_index$name))
taxonId <- ifelse(!is.na(byId), marked$id[byId], ifelse(!is.na(byName), name_index$id[byName], NA))

records <- catalogue[!is.na(taxonId), ] %>%
  mutate(iNaturalistTaxonId = taxonId[!is.na(taxonId)])
# A taxon restored to the list keeps only the records the list holds - its observations of research grade, and its
# records of other kinds, which have no grade
records <- records %>%
  filter(!(iNaturalistTaxonId %in% restored_ids) | clean(quality_grade) %in% c("", "research"))
records <- records %>%
  mutate(taxon_name = marked$scientificName[match(iNaturalistTaxonId, marked$id)],
         checklist = marked$checklist_status[match(iNaturalistTaxonId, marked$id)],
         coordinateUncertaintyInMeters = coalesce(as.numeric(coordinateUncertaintyInMeters), as.numeric(coordinateUncertaintyInMetres)))
# Obscured records carry only iNaturalist's randomised point, as in scripts/prepare_obs.R
obscured <- records$coordinates_obscured %in% c(TRUE, "TRUE")
records$decimalLatitude[obscured] <- NA
records$decimalLongitude[obscured] <- NA

# Read as text by readr, which undoes the doubling of the quotes within a field, so that the list's records are written
# back exactly as they were - data.table's fread keeps the doubled quotes, so that each pass through it and fwrite
# would double them again
obs <- readr::read_csv(project$obsFile, col_types = readr::cols(.default = readr::col_character()), na = character(), trim_ws = FALSE,
                       progress = FALSE)
if ("checklist" %in% names(obs)) {
  obs <- obs %>% filter(is.na(checklist) | checklist == "" | checklist == "listed")
}
# The records of the taxa restored to the list, which the list itself lacks, are those an earlier run added - removed,
# as the others it added are, so that they are added afresh
obs <- obs %>% filter(!(iNaturalistTaxonId %in% restored_ids))
# The records of a taxon which has left the checklist since scripts/prepare_obs.R wrote them are no longer the list's. They are
# removed, so that those of a taxon kept off the list are added below with the others, marked by its status
left <- !(obs$iNaturalistTaxonId %in% listed_ids)
if (any(left)) {
  message("Removed ", sum(left), " records of taxa no longer on the checklist: ", paste(unique(obs$taxon_name[left]), collapse = ", "))
}
obs <- obs[!left, ]
obs$checklist <- "listed"

records <- records %>%
  select(any_of(names(obs))) %>%
  filter(!(clean(occurrenceID) != "" & occurrenceID %in% obs$occurrenceID)) %>%
  mutate(across(everything(), ~ ifelse(is.na(.x), "", as.character(.x))))
message("Added ", nrow(records), " records of ", n_distinct(records$iNaturalistTaxonId), " taxa kept off the list: ",
        paste(names(table(records$checklist)), table(records$checklist), collapse = ", "))

timedWrite(bind_rows(obs, records), project$obsFile)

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
