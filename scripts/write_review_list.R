library(dplyr)
library(stringr)

source("scripts/utils.R")
source("scripts/project.R")
source("scripts/review_list.R")

# Write the review list: one row for each name of the working list which is in question, for reviewers to fill in in Excel or
# Google Sheets, with what has been reviewed below it - see scripts/review_list.R for its format. It is the last step of
# workflow/run_workflow.R, and scripts/collect_review_answers.R, its first, reads it back. It sends the list nowhere.
# The names in question are those which the working list has still to review, and those on which the community has a note not yet
# acted on. Reads workflow/keys/common_review_key.csv, for the community's notes, and the files named in bioreportr-prep.yaml:
#   commonWorkingList   every name, with the decision on it and the evidence for it
#   workingListOrig     if the project has it, the working list of checklist-catalogue-alignment-workflow, whose columns are those
#                       of the review list, for all that it says of a name
#   reviewRecords       if the project names them, the Darwin Core files of its records, for the first and last of each name
# This script is shared between the projects by copyFrameworkOut.sh

settings <- project$curation
# Whatever has been filled in since the list was written is kept first. Should any of it not be valid, or the list be open in
# Excel, the list is left as it is
if (system2(file.path(R.home("bin"), "Rscript"), "scripts/collect_review_answers.R") != 0) stop("the review list was not written, so as to lose nothing filled in", call. = FALSE)

working <- read_text(config$commonWorkingList)
answers <- read_review_answers(config$reviewAnswers)
community <- read_text("workflow/keys/common_review_key.csv") %>% filter(step == "website", status == "open", recordID == "") %>%
  group_by(name) %>% summarise(note = paste0("From the community: ", paste(unique(reason), collapse = " ")), .groups = "drop")
held <- read_text("scripts/taxon_questions.csv")

sentence <- function (x) ifelse(x == "", "", paste0(str_to_upper(str_sub(x, 1, 1)), str_sub(x, 2), ifelse(str_detect(x, "[.?!]$"), "", ".")))
asked <- working %>% filter(to_review != "no" | scientificName %in% community$name | scientificName %in% answers$name)
# A name since given to another has left the working list, but stays among those reviewed
gone <- answers %>% filter(!name %in% asked$scientificName) %>% transmute(scientificName = name, taxonID, question)
asked <- bind_rows(asked, gone) %>% mutate(across(everything(), blank_text))
state <- answers[match(asked$scientificName, answers$name), ] %>% mutate(across(everything(), blank_text))

question <- ifelse(state$question != "", state$question, asked$question)
note <- blank_text(community$note[match(asked$scientificName, community$name)])
common_question <- blank_text(held$question[match(asked$scientificName, held$name)])
asked_of <- str_squish(paste(ifelse(asked$goes_to == "checklist", "On the checklist.", ""), sentence(question), sentence(note), sentence(common_question),
                             ifelse(asked$taxonRemarks == "", "", paste0("Notes so far: ", asked$taxonRemarks))))

review <- tibble(
  review_status = case_when(state$answer == "" ~ ifelse(asked$review_status == "in progress", "in progress", "remaining"), state$answer == "in progress" ~ "in progress", TRUE ~ "complete"),
  TO_REVIEW = ifelse(asked$to_review == "maybe", "maybe", "yes"),
  taxon_name = case_when(state$answerNewName != "" ~ state$answerNewName, state$answer == "hold at genus" ~ word(asked$scientificName, 1), TRUE ~ asked$scientificName),
  critical_comments = paste0(asked_of, " ", review_automatic, ifelse(state$answerReason == "", "", paste0("\n", to_lines(state$answerReason)))),
  reviewed_by = state$reviewer, link_name = asked$scientificName, link_taxon_id = asked$taxonID, annotation_status = "complete") %>%
  bind_cols(state[review_flags],
            asked %>% select(confidence, n_total, n_research_grade, n_preserved_specimen = n_specimens, regionally_confirmed, introduction_status,
                             first_record_date, last_record_date, verbatim_taxon_name = verbatimIdentification, common_name = vernacularName, family))

# What else is known of each name fills the columns still blank
fill_in <- function (review, from, names_of) {
  at <- match(review$link_name, names_of)
  for (column in setdiff(intersect(review_list_columns, names(from)), c("review_status", "TO_REVIEW", "taxon_name", "critical_comments", "reviewed_by", review_flags))) {
    known <- blank_text(from[[column]][at])
    review[[column]] <- if (column %in% names(review)) ifelse(blank_text(review[[column]]) == "", known, review[[column]]) else known
  }
  review
}
if (!is.null(config$workingListOrig)) {
  source_list <- read_text(file.path("tabular_data", config$workingListOrig))
  review <- fill_in(review, source_list, source_list[[settings$nameColumn]])
}
if (!is.null(config$reviewRecords)) {
  described <- describe_records(config$reviewRecords, asked$scientificName)
  review <- fill_in(review, described, described$link_name)
}
# and the rest is told from its records and name
told <- asked %>% transmute(found_in_cat = ifelse(n_total %in% c("", "0"), "no", "yes"), found_in_cat_research_grade = ifelse(n_research_grade %in% c("", "0"), "no", "yes"),
  provenance_status = ifelse(n_specimens %in% c("", "0"), "no_voucher", "voucher"),
  taxon_rank = case_when(str_detect(scientificName, "×") ~ "hybrid", str_detect(scientificName, " var\\. ") ~ "variety", str_detect(scientificName, " ssp\\. ") ~ "subspecies", TRUE ~ "species"))
review <- fill_in(review, told, asked$scientificName)
for (column in setdiff(review_list_columns, names(review))) review[[column]] <- ""
numbers <- c("n_total", "n_research_grade", "n_preserved_specimen", "n_human_observation", "n_unspecified", "per_needs_id")
review <- review %>% arrange(match(review_status, c("in progress", "remaining", "complete")), match(TO_REVIEW, c("yes", "maybe")),
                             match(confidence, c("high", "medium-high", "medium-low", "low")), taxon_name) %>% select(all_of(review_list_columns)) %>%
  mutate(across(everything(), ~ na_if(as.character(.x), "")), across(all_of(numbers), as.numeric)) %>% as.data.frame()
stopifnot("A name has more than one row in the review list" = !duplicated(review$link_name))

write_review_workbook(review, config$reviewList, str_remove(basename(config$reviewList), "_review_list\\.xlsx$") %>% paste0("_List"),
                      paste0("Vascular plants of ", settings$region, ": names to review"),
                      c("Carex oederi var. oederi", "Carex viridula", "Grown in a farm field, not seen outside cultivation (AB)", "AB"))
