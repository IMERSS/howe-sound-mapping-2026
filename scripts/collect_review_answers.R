library(dplyr)
library(stringr)

source("scripts/utils.R")
source("scripts/project.R")
source("scripts/review_list.R")

# Collect what the reviewers have filled in in the review list, and keep it in the file from which the workflow takes it, named as
# reviewAnswers in bioreportr-prep.yaml. It is the first thing workflow/run_workflow.R does, so to use the reviewers' answers it is
# enough to save the list and run the workflow. The list is that named as reviewList, or a copy returned by a reviewer or
# downloaded from Google Sheets, given by its path:
#   Rscript scripts/collect_review_answers.R path/to/copy.xlsx
#
# scripts/review_list.R says how a row is read. A row changed since it was last collected takes the place of what it said, so a
# decision is revisited by changing its row. An untouched row whose question was settled elsewhere is passed over. Nothing is
# kept unless every row is valid: any which is not is named.
# This script is shared between the projects by copyFrameworkOut.sh

# TODO: read the reviewers' Google Sheet here, in place of a workbook downloaded by hand. Not yet built. As planned: the sheet stays
# restricted to its reviewers, and is read by a service account which may only view it, with googlesheets4. The account's key and the
# sheet's address come from the environment (GitHub's secrets, for a scheduled job which opens a pull request), and are never to be
# written in this repository, which is public. Nor are the reviewers' initials and comments: only the decision and its date
path <- c(commandArgs(trailingOnly = TRUE), config$reviewList)[1]
if (!file.exists(path)) {
  if (path != config$reviewList) stop("there is no file ", path, call. = FALSE)
  message("no review list yet")
  quit(save = "no")
}
filled <- read_review_workbook(path)
before <- read_review_answers(config$reviewAnswers)
working <- read_text(config$commonWorkingList)

listed <- filled$link_name %in% c(working$scientificName, before$name)
settled <- !listed & filled$review_status %in% c("remaining", "") & review_row_blank(filled) & filled$link_name != ""
if (any(settled)) message("Settled since the list was written, so no longer in it: ", paste(filled$link_name[settled], collapse = ", "))
filled <- filled[!settled, ]

row <- match(filled$link_name, working$scientificName)
earlier <- match(filled$link_name, before$name)
answers <- bind_cols(filled, review_answer(filled, filled$link_name)) %>%
  mutate(name = link_name, taxonID = coalesce(working$taxonID[row], before$taxonID[earlier]), question = coalesce(before$question[earlier], working$question[row], ""), reviewer = reviewed_by)

# What is new: a row filled in, and not as it was when last collected. One which the working list has in progress already says nothing
# until more is filled in
said <- function (x) do.call(paste, c(x[c("answer", "answerNewName", review_flags, "answerReason", "reviewer")], sep = "|"))
untouched <- review_row_blank(filled) & !answers$renamed & (filled$review_status == "remaining" | filled$review_status == coalesce(working$review_status[row], "") & filled$review_status == "in progress")
untouched <- ifelse(is.na(earlier), untouched, review_row_silent(filled, answers$renamed))
answers <- answers[!untouched & (is.na(earlier) | said(answers) != said(before[earlier, ])), ]
check_review_rows(answers, answers$name %in% c(working$scientificName, before$name), working$scientificName[working$goes_to == "checklist"], names(project$curation$reviewers))

# A name found nowhere yet may be new to the region, or misspelled
unknown <- setdiff(answers$answerNewName, c("", working$scientificName, unlist(str_split(working$verbatimIdentification, "; "))))
if (length(unknown) > 0) message("New names, to check for misspellings: ", paste(unknown, collapse = ", "))

if (nrow(answers) > 0) {
  timedWrite(bind_rows(before[!before$name %in% answers$name, ], answers %>% mutate(answeredOn = as.character(Sys.Date())) %>% select(all_of(review_answer_columns))) %>% arrange(name),
             config$reviewAnswers)
}
message(sum(answers$answer != "in progress"), " reviewed and ", sum(answers$answer == "in progress"), " in progress collected from ", basename(path))
