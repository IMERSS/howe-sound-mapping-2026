library(dplyr)
library(stringr)

source("scripts/utils.R")
source("scripts/project.R")

# Prepare the taxa which checklist-catalogue-alignment-workflow kept off the ultimate list, shown by the Lost Plants
# gallery's Excluded and Under review tabs beside the tabs of the list's own taxa - see bioreportr-lostPlantsPane.vue. The curated data shown everywhere
# else on the site is untouched: this only describes what was left out, in two groups:
#   excluded    - the rows of the workflow's working list which didn't reach the ultimate list, which the curators have
#                 flagged doubtful, persisting or waif, or planted, or reviewed without carrying to the list
#   underReview - the other rows of the working list which didn't reach the ultimate list, still awaiting review.
#                 The notes of both are in the curation history, prepared from the same list by
#                 scripts/prepare_curation_history.R
#   unlisted    - the names of the penultimate catalogue, the workflow's last stage before its list is reviewed, which never
#              reached the working list - mostly those scoring low confidence, e.g. from a single unvouchered record.
#              They are described by their records, and by the evidence for them as the common working list scores it, and
#              not by any reasons
# Each taxon is given the id by which the site knows it - see set_aside_id in scripts/utils.R. The working list and the
# penultimate catalogue, a file of big_data (not checked in), are named in bioreportr-prep.yaml, each optional: a project
# without a working list has only unlisted taxa, and one without the catalogue none. The flags by which curators exclude
# a row are named by project$curation$flags in scripts/project.R. A project whose workflow writes the common working list,
# named as commonWorkingList in bioreportr-prep.yaml, has the decision on each taxon, and its description, from that
# alone - see common_working_list in scripts/utils.R. The output, named in bioreportr.yaml, is copied into
# the site by R/build.R
# This script is shared between the projects by copyFrameworkOut.sh, and is written against the columns of the lists
# and catalogues of checklist-catalogue-alignment-workflow

settings <- project$curation
list_file <- file.path("tabular_data", config$list)
excluded_file <- file.path("tabular_data", config$excludedTaxa)

yes <- function (flag) !is.na(flag) & str_trim(flag) == "yes"

# Of the type of the text given, even if there is none
blank_na <- function (text) replace(text, text %in% c("", "NA"), NA)

rawList <- checklist_rows(timedFread(list_file))
common <- common_working_list()
workingList <- if (is.null(config$workingList)) rawList[0, ] else timedFread(file.path("tabular_data", config$workingList))
# A project may choose which of the names set aside its gallery shows, e.g. leaving out those whose taxon the checklist has under another name:
# they are then those of its workingList
if (isTRUE(settings$choosesSetAside)) common <- common %>% filter(scientificName %in% workingList[[settings$nameColumn]])

# The flags each row raises, by the label of each - e.g. "doubtful; planted"
flag_labels <- function (rows) {
  labels <- rep("", nrow(rows))
  for (column in intersect(names(settings$flags), names(rows))) {
    labels <- paste0(labels, ifelse(yes(rows[[column]]), paste0("; ", settings$flags[[column]]), ""))
  }
  str_remove(labels, "^; ")
}

# The curators' decision on each row set aside - that of the common working list, if the project has one. Otherwise the flags
# come first, since a flagged row is excluded even once reviewed - a row flagged, or reviewed but not carried to the list, is
# excluded, and any other is still under review
setAsideRows <- if (is.null(common)) {
  workingList %>%
    filter(!(.data[[settings$nameColumn]] %in% rawList[[settings$nameColumn]])) %>%
    # The taxa restored to the checklist, which are listed - see working_list_restored in scripts/utils.R
    filter(!(.data[[settings$nameColumn]] %in% working_list_restored())) %>%
    mutate(flags = flag_labels(.), group = ifelse(flags != "" | review_status == "complete", "excluded", "underReview"))
} else {
  common %>%
    filter(goes_to %in% c("excluded", "under review"), review_status != "never reviewed") %>%
    rename(all_of(setNames(c("scientificName", "taxonID", "vernacularName"), c(settings$nameColumn, settings$idColumn, "common_name")))) %>%
    mutate(flags = flag_labels(.), group = ifelse(goes_to == "excluded", "excluded", "underReview"))
}
setAside <- setAsideRows %>%
  mutate(reason = case_when(
    group == "underReview" ~ paste("review", review_status),
    flags != "" ~ flags,
    TRUE ~ "reviewed, not carried to the list"
  )) %>%
  transmute(
    group,
    id = set_aside_id(.data[[settings$idColumn]], .data[[settings$nameColumn]]),
    scientificName = .data[[settings$nameColumn]],
    commonName = blank_na(common_name),
    family = blank_na(family),
    introduction_status = blank_na(str_trim(introduction_status)),
    reason,
    confidence = blank_na(confidence),
    n_records = suppressWarnings(as.integer(n_total)),
    n_research_grade = suppressWarnings(as.integer(n_research_grade)),
    first_record_date = blank_na(as.character(first_record_date)),
    last_record_date = blank_na(as.character(last_record_date))
  )

# The names never reviewed, from the common working list, or else from the penultimate catalogue itself
unlisted <- if (!is.null(common)) {
  common %>%
    filter(goes_to == "under review", review_status == "never reviewed") %>%
    transmute(id = taxonID, scientificName, commonName = blank_na(vernacularName), family = blank_na(family),
              confidence = blank_na(confidence), n_records = as.integer(n_total), n_research_grade = as.integer(n_research_grade),
              first_record_date = blank_na(first_record_date), last_record_date = blank_na(last_record_date))
} else if (!is.null(config$penultimateCatalogue)) {
  # The taxa the site already knows by id, including the parents of the list's infrataxa - the summary's own, not those which
  # scripts/prepare_set_aside.R adds to it, the taxa kept off the list
  summaryTaxa <- read_summary()
  if ("set_aside_added" %in% names(summaryTaxa)) {
    summaryTaxa <- summaryTaxa %>% filter(!(set_aside_added %in% c(TRUE, "TRUE")))
  }
  unlisted_names(timedFread(file.path("big_data", config$penultimateCatalogue)), workingList, rawList,
                 c(as.character(summaryTaxa$id), setAside$id))
}
if (!is.null(unlisted)) {
  unlisted <- unlisted %>% mutate(group = "unlisted", reason = "not yet reviewed")
}

excluded <- bind_rows(setAside, unlisted) %>%
  distinct(id, .keep_all = TRUE) %>%
  arrange(group, desc(n_records), scientificName) %>%
  mutate(commonName = shown_common_name(id, commonName)) %>%
  select(group, id, scientificName, commonName, family, introduction_status, reason, confidence, n_records,
         n_research_grade, first_record_date, last_record_date)

timedWrite(excluded, excluded_file)
