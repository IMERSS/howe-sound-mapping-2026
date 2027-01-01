library(dplyr)
library(stringr)

# From the project's root, or from workflow/scripts
source(if (file.exists("scripts/review_key.R")) "scripts/review_key.R" else "../../scripts/review_key.R")

# The review list: a workbook with one row for each name in question, for reviewers to fill in in Excel or Google Sheets, and
# how its rows are read back as decisions. It has the format of the review worksheet of Emma Menchions'
# checklist-catalogue-alignment-workflow, so that the reviewers of every region work in the same way: the same columns in the
# same order. link_name is the name in question, as reported, and taxon_name the name which it is to have. A row says:
#
#   review_status   flags                                    taxon_name                    decision
#   complete        none                                     as given                      accept - or another given by `unchanged`
#   complete        none                                     another name                  rename - or accept, if it is link_name again
#   complete        none                                     a genus alone                 hold at genus
#   complete        is_doubtful                              any                           reject
#   complete        is_persisting_or_waif, is_planted        any                           not established, planted
#   in progress     any                                      any                           none yet: it stays open, with all that is filled in
#
# Read by scripts/write_review_list.R, scripts/collect_review_answers.R and scripts/write_penultimate_list.R. This script is shared between the projects by copyFrameworkOut.sh

review_list_columns <- c("review_status", "TO_REVIEW", "taxon_name", "is_doubtful", "is_persisting_or_waif", "is_planted", "critical_comments", "reviewed_by",
  "original_comment", "HJ_comment", "FPNW_comment", "revised_comment", "link_name", "confidence", "provenance_status", "n_total", "n_research_grade",
  "n_preserved_specimen", "n_human_observation", "n_unspecified", "per_needs_id", "regionally_confirmed", "introduction_status",
  "first_record_date", "first_record_observer", "first_record_source", "first_record_id", "first_record_location",
  "last_record_date", "last_record_observer", "last_record_source", "last_record_id", "last_record_location",
  "provincial_conservation_status", "national_conservation_status", "global_conservation_status", "verbatim_taxon_name", "found_in_cat",
  "found_in_cat_research_grade", "common_name", "family", "taxon_rank", "link_taxon_id", "annotation_status", "hj_additions_deletions",
  "proposed_categorical_abundance_2026", "trend_1970_to_2026")
review_flags <- c("is_doubtful", "is_persisting_or_waif", "is_planted")
review_statuses <- c("remaining", "in progress", "complete")

# Reviewers' notes are kept one to a line in critical_comments, each closed by its reviewer's initials. Those closed by this are
# the workflow's own, and say what is in question. In the csv files, which have no lines within a field, they are parted by " | "
review_automatic <- "(Automatic)"
to_lines <- function (x) str_replace_all(x, fixed(" | "), "\n")
own_notes <- function (x) {
  vapply(str_split(x, "\r?\n"), function (lines) {
    lines <- str_squish(lines)
    paste(lines[!str_ends(lines, fixed(review_automatic)) & lines != ""], collapse = " | ")
  }, character(1))
}

# The first and last record of each name, and how many there are of each kind, from Darwin Core files, or a list of tables with their columns, in the columns of a review list.
# `also` has the names whose records are to be counted with another's, as c(name = "the other"). Those which a curator has set aside are left out, as they are of the counts of the working list
describe_records <- function (files, names_of, also = character()) {
  # Those pooled by the workflow are of the taxon which the working list counts them with
  pooled <- function (file) read_text(file) %>% mutate(scientificName = names_now(read_text("workflow/keys/common_review_key.csv"))$of_record(scientificName, identificationRemarks))
  records <- bind_rows(lapply(files, function (file) (if (is.data.frame(file)) file else pooled(file)) %>% filter(scientificName %in% c(names_of, names(also)),
                                                                          !str_detect(identificationRemarks, "curator's decision for this record: DELETE")))) %>%
    transmute(link_name = coalesce(unname(also[scientificName]), scientificName), date = blank_text(str_extract(eventDate, "^\\d{4}(-\\d{2}(-\\d{2})?)?")), observer = recordedBy,
              source = case_when(str_detect(datasetName, "^iNaturalist") ~ "iNaturalist", datasetName != "" ~ datasetName, TRUE ~ institutionCode),
              id = observation_number(ifelse(occurrenceID != "", occurrenceID, catalogNumber)),
              location = ifelse(locality != "", locality, str_remove(paste(decimalLatitude, decimalLongitude, sep = ", "), "^, $")), basisOfRecord) %>% arrange(date == "", date)
  dated <- records %>% filter(date != "") %>% select(-basisOfRecord)
  ends <- full_join(dated %>% distinct(link_name, .keep_all = TRUE) %>% rename_with(~ paste0("first_record_", .x), -link_name),
                    dated %>% group_by(link_name) %>% slice_tail(n = 1) %>% ungroup() %>% rename_with(~ paste0("last_record_", .x), -link_name), by = "link_name")
  counts <- records %>% group_by(link_name) %>% summarise(n_human_observation = sum(basisOfRecord == "HumanObservation"),
    n_unspecified = sum(!basisOfRecord %in% c("HumanObservation", "PreservedSpecimen")), .groups = "drop")
  full_join(ends, counts, by = "link_name")
}

# Write a review list as Emma's worksheet is styled by its script: the headers of the columns to fill in yellow, the others grey,
# the choices of those with a choice, and the colour of each status, with a guide to filling it in after it. TO_REVIEW follows
# review_status, as it does there. `heading` titles the guide, and `examples` has the row for each column which it explains
write_review_workbook <- function (review, file, sheet, heading, examples) {
  library(openxlsx)
  wb <- createWorkbook()
  modifyBaseFont(wb, fontSize = 10, fontName = "Arial")
  addWorksheet(wb, sheet)
  writeData(wb, sheet, review)
  last <- nrow(review) + 1
  to_review <- review$TO_REVIEW
  at <- function (column) match(column, review_list_columns)
  cells <- function (..., fontSize = 10) createStyle(fontName = "Arial", fontSize = fontSize, ...)
  to_fill <- c(review_flags, "critical_comments", "reviewed_by")
  wrapped <- c("taxon_name", "critical_comments", "original_comment", "HJ_comment", "link_name", "verbatim_taxon_name")
  addStyle(wb, sheet, cells(textDecoration = "bold", fgFill = "#E6E6E6", valign = "center"), 1, seq_along(review_list_columns))
  addStyle(wb, sheet, cells(textDecoration = "bold", fgFill = "#FFE599", valign = "center"), 1, at(to_fill))
  addStyle(wb, sheet, cells(valign = "top"), 2:last, seq_along(review_list_columns), gridExpand = TRUE)
  addStyle(wb, sheet, cells(valign = "top", wrapText = TRUE), 2:last, at(wrapped), gridExpand = TRUE)
  writeFormula(wb, sheet, paste0("IF(A", 2:last, "=\"complete\",\"no\",\"", to_review, "\")"), startCol = at("TO_REVIEW"), startRow = 2)
  for (end in c("first_record_id", "last_record_id")) {
    for (i in which(!is.na(review[[end]]) & review[[sub("id$", "source", end)]] == "iNaturalist")) {
      id <- observation_number(review[[end]][i])
      address <- setNames(paste0("https://www.inaturalist.org/observations/", id), id)
      class(address) <- "hyperlink"
      writeData(wb, sheet, address, startCol = at(end), startRow = i + 1)
      addStyle(wb, sheet, cells(valign = "top", fontColour = "#0563C1", textDecoration = "underline"), i + 1, at(end))
    }
  }
  widths <- c(review_status = 14, TO_REVIEW = 12, taxon_name = 30, is_doubtful = 12, is_persisting_or_waif = 21, is_planted = 11, critical_comments = 60, reviewed_by = 14,
              original_comment = 34, HJ_comment = 22, link_name = 30, verbatim_taxon_name = 34)
  setColWidths(wb, sheet, seq_along(review_list_columns), ifelse(review_list_columns %in% names(widths), widths[review_list_columns], pmax(13, nchar(review_list_columns) + 3)))
  freezePane(wb, sheet, firstActiveRow = 2, firstActiveCol = at("taxon_name") + 1)
  addFilter(wb, sheet, 1, seq_along(review_list_columns))
  colours <- c(complete = "#D4FFD3", remaining = "#FFB964", `in progress` = "#E4D6AC")
  for (column in c("review_status", "annotation_status")) {
    for (status in names(colours)) {
      conditionalFormatting(wb, sheet, at(column), 2:last, rule = paste0("$", int2col(at(column)), "2=\"", status, "\""), style = createStyle(bgFill = colours[[status]]))
    }
  }

  guide <- "How to review"
  addWorksheet(wb, guide, gridLines = FALSE)
  header <- cells(textDecoration = "bold", fgFill = "#E6E6E6")
  write_part <- function (x, row) {
    writeData(wb, guide, x, startRow = row, headerStyle = header)
    addStyle(wb, guide, cells(valign = "top", wrapText = TRUE), row + seq_len(nrow(x)), seq_along(x), gridExpand = TRUE)
  }
  writeData(wb, guide, heading, startRow = 1)
  addStyle(wb, guide, cells(fontSize = 14, textDecoration = "bold"), 1, 1)
  writeData(wb, guide, "Fill in the columns with yellow headers, and review_status. A row left as remaining stays an open question.", startRow = 2)
  write_part(data.frame(check.names = FALSE, `If the name in link_name` = c("belongs on the checklist", "is another name", "can only be told to genus", "is wrong, e.g. a misidentification", "is a waif, or does not persist", "is planted", "needs more thought, or another reviewer"),
    `fill in` = c("nothing else", "taxon_name: change it to the right name", "taxon_name: change it to the genus alone", "is_doubtful: yes", "is_persisting_or_waif: yes", "is_planted: yes", "critical_comments, and anything else so far"),
    `and set review_status to` = c(rep("complete", 6), "in progress")), 4)
  write_part(data.frame(check.names = FALSE, Column = c("taxon_name", "link_name", "critical_comments", "reviewed_by"),
    `What it holds` = c("The name to be listed. It is given as the workflow now has it.", "The name as reported. Please leave it as it is.",
      "What is in question, on the line which ends (Automatic). Add yours on a line below, closed by your initials.", "Your initials, needed on every row which is complete."),
    Example = examples), 13)
  setColWidths(wb, guide, 1:3, c(40, 58, 48))
  # The choices of the worksheet
  writeData(wb, guide, data.frame(status = review_statuses, flag = c("yes", "no", NA)), startCol = 27, startRow = 1, colNames = FALSE)
  setColWidths(wb, guide, 27:28, 8, hidden = TRUE)
  dataValidation(wb, sheet, at("review_status"), 2:last, type = "list", value = paste0("'", guide, "'!$AA$1:$AA$3"))
  for (flag in review_flags) dataValidation(wb, sheet, at(flag), 2:last, type = "list", value = paste0("'", guide, "'!$AB$1:$AB$2"))

  wb$workbook$bookViews <- '<bookViews><workbookView xWindow="0" yWindow="500" windowWidth="28000" windowHeight="16000" firstSheet="0" activeTab="0"/></bookViews>'
  saveWorkbook(wb, file, overwrite = TRUE)
  message(basename(file), ": ", sum(review$review_status != "complete"), " names to review, ", sum(review$review_status == "complete"), " reviewed")
}

# Read what the reviewers have filled in in a review list, one row for each name, with `where` naming its row and answerReason
# holding the reviewers' own notes
read_review_workbook <- function (path) {
  # Excel keeps a file beside a workbook for as long as it is open, and what is typed is not in the workbook until it is saved
  if (file.exists(file.path(dirname(path), paste0("~$", basename(path))))) stop("the review list is open in Excel: save and close it, then run this again", call. = FALSE)
  filled <- as.data.frame(suppressMessages(readxl::read_excel(path, 1, col_types = "text")))
  missing <- setdiff(c("review_status", "taxon_name", review_flags, "critical_comments", "reviewed_by", "link_name"), names(filled))
  if (length(missing) > 0) stop("the review list has no column ", paste(missing, collapse = ", "), call. = FALSE)
  notes <- own_notes(ifelse(is.na(filled$critical_comments), "", filled$critical_comments))
  filled[] <- lapply(filled, function (x) str_squish(ifelse(is.na(x), "", x)))
  filled$where <- paste0("row ", seq_len(nrow(filled)) + 1)
  filled$answerReason <- notes
  filled[c("review_status", review_flags)] <- lapply(filled[c("review_status", review_flags)], str_to_lower)
  filled[filled$link_name != "" | filled$review_status != "", ]
}

# Whether anything has been filled in in each row beyond its status and name
review_row_blank <- function (filled) {
  filled$answerReason == "" & filled$reviewed_by == "" & Reduce(`&`, lapply(review_flags, function (flag) filled[[flag]] == ""))
}

# Whether each row says nothing of a name already answered: nothing is filled in in it, as in a list written before the answer was
# collected from another copy, so it is never to undo that. An answer is reopened by setting its row to in progress, and leaving its
# initials or notes there
review_row_silent <- function (filled, renamed) review_row_blank(filled) & !renamed & filled$review_status %in% c("remaining", "in progress")

# The decision which each row makes. `proposed` is the taxon_name which it was given, and `unchanged` the decision which a row
# complete with nothing else filled in makes
review_answer <- function (filled, proposed, unchanged = "accept") {
  renamed <- filled$taxon_name != coalesce(proposed, "")
  answer <- case_when(filled$review_status != "complete" ~ "in progress",
                      filled$is_doubtful == "yes" ~ "reject", filled$is_persisting_or_waif == "yes" ~ "not established", filled$is_planted == "yes" ~ "planted",
                      renamed & filled$taxon_name == filled$link_name ~ "accept",
                      renamed & str_detect(filled$taxon_name, "^\\S+( sp\\.)?$") ~ "hold at genus",
                      renamed ~ "rename", TRUE ~ unchanged)
  tibble(renamed, answer, answerNewName = ifelse(answer == "rename" | (answer == "in progress" & renamed), filled$taxon_name, ""))
}

# Stop, naming every row at fault, if any row is not valid, so that nothing is kept of a list with a mistake in it. `rows` has the
# columns of the list with `answer` and `answerNewName`, `known` is whether each row's link_name is a name in question, and
# `checklist` the names of the checklist
check_review_rows <- function (rows, known, checklist, reviewers = character()) {
  problems <- c()
  check <- function (which, what) if (any(which)) problems <<- c(problems, paste0(rows$where[which], " (", rows$link_name[which], "): ", what))
  check(!known, "link_name is not that of a name in question: either it was changed, which it is not to be, or the name was settled elsewhere after this row was filled in")
  check(!rows$review_status %in% review_statuses, paste("review_status is to be one of:", paste(review_statuses, collapse = ", ")))
  check(Reduce(`|`, lapply(review_flags, function (flag) !rows[[flag]] %in% c("", "yes", "no"))), "a flag is to be yes, no or blank")
  check(!str_detect(rows$taxon_name, "^(× )?[A-Z][a-zë-]+( |$)"), "taxon_name is missing, or does not begin with a genus")
  check(rows$review_status == "complete" & rows$reviewed_by == "", "it is complete, but reviewed_by is blank")
  if (length(reviewers) > 0) {
    unknown <- vapply(str_split(rows$reviewed_by, ",\\s*"), function (each) length(setdiff(each, c("", reviewers))) > 0, logical(1))
    check(unknown, "reviewed_by has initials which project$curation$reviewers of scripts/project.R does not name")
  }
  infrataxa <- checklist[str_detect(checklist, " (ssp|var)\\. ")]
  to_list <- case_when(rows$answer == "accept" ~ rows$link_name, rows$answer == "rename" ~ rows$answerNewName, TRUE ~ "")
  check(rows$answer == "accept" & !to_list %in% checklist & to_list %in% word(infrataxa, 1, 2), "the checklist has its subspecies or varieties, and a species is never listed beside them: change taxon_name to one of those, or flag it")
  check(str_detect(to_list, " (ssp|var)\\. ") & !to_list %in% checklist & word(to_list, 1, 2) %in% checklist, "the checklist has its species, and is never to list it beside that: change taxon_name to the species, or flag it")
  check(duplicated(rows$link_name) & known, "the name has another row")
  if (length(problems) > 0) stop("nothing was collected from the review list. To be put right:\n  ", paste(problems, collapse = "\n  "), call. = FALSE)
}

# The answers collected so far, one row for each name reviewed, or in progress
review_answer_columns <- c("name", "taxonID", "question", "answer", "answerNewName", review_flags, "answerReason", "reviewer", "answeredOn")
read_review_answers <- function (file) {
  if (file.exists(file)) read_text(file) else as_tibble(setNames(rep(list(character()), length(review_answer_columns)), review_answer_columns))
}

# The decisions of those answers, as every file of the repository which is made from them may have them. The repositories are public,
# so the list and the answers, with the reviewers' initials and comments, are kept out of them by .gitignore, and those are left out here
review_published_as <- "the reviewers"
read_review_decisions <- function (file) {
  read_review_answers(file) %>% filter(answer != "in progress") %>% mutate(answerReason = "", reviewer = "")
}

# Add the reviewers' answers to the pooled rows of a review key, in place of the decisions and questions which they answer, which
# are kept as superseded. So is a note of the community made before the answer. A name given to one which has no decision yet
# puts that on the checklist
apply_review_answers <- function (rows, file) {
  answers <- read_review_decisions(file)
  if (nrow(answers) == 0) return(rows)
  for (column in setdiff(review_key_columns, names(rows))) rows[[column]] <- ""
  rows[] <- lapply(rows, blank_text)
  on_name <- rows$recordID == "" & rows$source == ""
  answered_on <- answers$answeredOn[match(rows$name, answers$name)]
  close <- function (which) {
    rows$status[which] <<- "superseded"
    rows$question[which] <<- ""
  }
  close(on_name & !is.na(answered_on) & (rows$action != "note" | (rows$step == "website" & rows$date <= coalesce(answered_on, ""))))
  answered <- answers %>% transmute(name, taxonID, action = answer, newName = ifelse(answer == "rename", answerNewName, ""), reason = "",
                                    decidedBy = review_published_as, date = answeredOn, step = "review sheet", status = "standing", keptIn = basename(file))
  decided <- c(rows$name[on_name & rows$status != "superseded" & !rows$action %in% c("note", "undecided")], answers$name)
  new <- answered %>% filter(action == "rename", !newName %in% decided) %>% distinct(newName, .keep_all = TRUE) %>%
    transmute(name = newName, taxonID = "", action = "accept", reason, decidedBy, date, step, status, keptIn)
  close(on_name & rows$action == "undecided" & rows$name %in% new$name)
  bind_rows(rows, answered, new)
}
