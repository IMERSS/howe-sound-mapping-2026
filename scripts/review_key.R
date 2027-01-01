library(dplyr)
library(stringr)

# The common review key and the working list, as every project's workflow writes them: the decisions and notes of the
# curators, one row each, however each project's review was made, and the list of every name reported with the decision on
# it. The review of each project is its own - each has its own script pooling its decisions into the key, e.g.
# workflow/scripts/pool_review_decisions.R - but the tables they write are alike, so that whatever reads one project's reads
# another's. They are the tables first made for Galiano Island - see workflow/README.md there.
# This script is shared between the projects by copyFrameworkOut.sh

# The columns of the key:
#   decisionID        an id of the row, the same on every run for the same decision
#   name, taxonID     what it is about - and source or recordID, if it holds for one source or one record alone
#   action            what is done, one of review_key_actions
#   newName           the name given by a rename - or to a single record, its new position or date
#   reason            the curator's own words, unchanged
#   topic, goesTo     what a note is about, and the step of the workflow it bears on, where either is known
#   decidedBy, date   as signed, those who made it separated by " | "
#   step              where it was made, one of review_key_steps
#   status            one of review_key_statuses - question says why a row is open
#   keptIn            the file from which it was pooled, where it is to be changed
review_key_columns <- c("decisionID", "name", "taxonID", "source", "recordID", "action", "newName", "reason", "topic", "goesTo",
                        "decidedBy", "date", "step", "status", "question", "keptIn")
review_key_steps <- c("consolidation", "review", "checklist", "record", "website", "review sheet")
review_key_statuses <- c("standing", "open", "superseded", "against rule")

# The actions on a name, each with the decision which the working list gives a name on which it stands. A rename gives the
# name to another taxon, and a note does nothing, so neither has one
review_key_actions <- c("accept" = "accepted", "reject" = "rejected", "not established" = "not established",
                        "planted" = "not established", "hold at species" = "held at species", "hold at genus" = "above species",
                        "undecided" = "undecided", "rename" = NA, "note" = NA)
# The actions on a single record
review_key_record_actions <- c("rename", "reject", "planted", "not planted", "move", "redate", "questionable", "note")

# Where the working list sends a name of each decision
working_list_goes_to <- c("accepted" = "checklist", "rejected" = "excluded", "not established" = "excluded",
                          "undecided" = "under review", "held at species" = "records only", "above species" = "records only")
# The columns of the working list, as every project's has them. A project leaves blank any it doesn't know. Those which weigh the
# evidence for a name - confidence, regionally_confirmed and to_review - are Emma Menchions', from
# checklist-catalogue-alignment-workflow, and are filled in by weigh_evidence in scripts/curatorial_rules.R. The fields for which Darwin Core
# has a term are named by it
working_list_columns <- c("scientificName", "taxonID", "verbatimIdentification", "vernacularName", "family", "introduction_status", "confidence",
                          "regionally_confirmed", "to_review",
                          "n_total", "n_research_grade", "n_specimens", "n_sources", "first_record_date", "last_record_date",
                          "is_doubtful", "is_persisting_or_waif", "is_planted", "review_status", "decision", "goes_to", "reason",
                          "decided_by", "decided_on", "question", "taxonRemarks", "n_cultivated", "n_set_aside", "record_decisions")

# Read a CSV as text, its blanks as "" - by readr, which undoes the doubling of the quotes within a field
read_text <- function (file) {
  frame <- as.data.frame(readr::read_csv(file, col_types = readr::cols(.default = readr::col_character()), na = character(),
                                         progress = FALSE, name_repair = "minimal"))
  message("Read ", nrow(frame), " rows from ", file)
  frame
}

blank_text <- function (x) {
  x <- as.character(x)
  ifelse(is.na(x) | x == "NA", "", x)
}

# An iNaturalist observation goes by its number, rather than its address
observation_number <- function (id) {
  str_remove(id, "^https?://www\\.inaturalist\\.org/observations/")
}

# Stop, naming the values, if any is not among those allowed
expect_among <- function (values, allowed, what) {
  unknown <- setdiff(values, allowed)
  if (length(unknown)) {
    stop("Unknown ", what, ": ", paste(unknown, collapse = ", "), " - expected one of ", paste(allowed, collapse = ", "))
  }
}

# Check that a key follows the definitions above
check_review_key <- function (key) {
  if (!identical(names(key), review_key_columns)) {
    stop("The columns of the review key are not those of review_key_columns: ", paste(names(key), collapse = ", "))
  }
  on_record <- key$recordID != ""
  expect_among(key$action[!on_record], names(review_key_actions), "actions on names")
  expect_among(key$action[on_record], review_key_record_actions, "actions on records")
  expect_among(key$step, review_key_steps, "steps")
  expect_among(key$status, review_key_statuses, "statuses")
  stopifnot("Rows of the review key share an id" = !duplicated(key$decisionID),
            "A row of the review key has no name" = key$name != "",
            "A rename of the review key gives no name" = key$action != "rename" | key$newName != "",
            "An open row of the review key has no question" = key$status != "open" | key$question != "")
  invisible(key)
}

# Complete the pooled rows of a key, any of whose columns may be missing, with their ids, and check them
finish_review_key <- function (rows) {
  for (column in setdiff(review_key_columns, names(rows))) rows[[column]] <- ""
  rows[] <- lapply(rows, blank_text)
  rows$status[rows$status == ""] <- "standing"
  rows$decisionID <- substr(vapply(with(rows, paste(step, name, source, recordID, action, newName, reason, sep = "|")),
                                   rlang::hash, character(1)), 1, 10)
  key <- rows[review_key_columns] %>% distinct(decisionID, .keep_all = TRUE) %>% arrange(name, step)
  check_review_key(key)
}

# ── The rows which every project's key has, each made from the project's own files ─────────────────────────────────

# The taxa of the checklist, each an acceptance. One which E-Flora BC lists as not established in the province is a question, and stays
# on the checklist until it is answered - see not_established_in_bc in scripts/curatorial_rules.R
accepted_rows <- function (names, ids, keptIn, listed_file = "workflow/keys/BC_non_established_plants.csv") {
  listed <- not_established_in_bc(listed_file, names)
  tibble(name = names, taxonID = ids, action = "accept", step = "checklist", keptIn, status = ifelse(listed == "", "standing", "open"),
         question = ifelse(listed == "", "", paste0(listed, ": keep it on the checklist, or exclude it?")))
}

# The decisions on single records, as scripts/consolidate_records.R applied them. One which could not be is a question
record_decision_rows <- function (file = "workflow/keys/record_decisions_applied.csv") {
  read_text(file) %>% transmute(name, source, recordID, action, newName = newValue, reason, decidedBy, date, step = "record", keptIn = "record_decisions.csv",
    status = if_else(applied == "no", "open", "standing"), question = if_else(applied == "no", paste0("not applied: ", problem, ". Which record is meant?"), ""))
}

# The names reported at species or below on which nothing is decided - none of `decided` - from the records which are not of a taxon on the
# checklist. One of which every record is of a cultivated plant is planted, until it is decided otherwise; any other is a question
undecided_rows <- function (file, decided, listed_file = "workflow/keys/BC_non_established_plants.csv") {
  rows <- read_text(file) %>%
    filter(!str_detect(identificationRemarks, "taxon key: |curator's decision for this (source: |record: DELETE)"), str_detect(scientificName, " "),
           taxonRank %in% c("species", "subspecies", "variety", "form", "hybrid", "complex"), !scientificName %in% decided) %>%
    group_by(name = scientificName) %>%
    summarise(taxonID = c(taxonID[taxonID != ""], "")[1], records = n(), cultivated = all(degreeOfEstablishment == "cultivated"), .groups = "drop") %>%
    mutate(step = "consolidation", keptIn = basename(file), listed = ifelse(cultivated, "", not_established_in_bc(listed_file, name)))
  rows %>% transmute(name, taxonID, step, keptIn, action = ifelse(cultivated, "planted", "undecided"), status = ifelse(cultivated, "standing", "open"),
    reason = ifelse(cultivated, "cultivated (iNaturalist)", ""),
    question = ifelse(cultivated, "", paste0("not yet decided (", records, ifelse(records == 1, " record", " records"), "): accept, exclude, or another name?",
                                             ifelse(listed == "", "", paste0(" ", listed, ".")))))
}

# The rows of the notes which the community adds through the website, always open, since each is for a curator to act on, and
# changes nothing itself - see notes/community-curation-design.md. One on a record on which a decision has since been made, among
# `decided_records`, is closed by it
community_notes <- function (folder = "static/curation", decided_records = character()) {
  votes <- function (x) {
    str_squish(paste0(ifelse(x$type == "taxonomy", "", paste0("present: ", x$present, ", planted: ", x$planted, ", waif: ", x$waif, ". ")), x$comment))
  }
  moved <- function (x) str_squish(paste0(ifelse(x$lat == "", "", paste0("position corrected to ", x$lat, ", ", x$long, ". ")), x$comment))
  rows <- function (file, reason_of) {
    x <- read_text(file.path(folder, file))
    tibble(name = x$taxonName, taxonID = x$taxonId, recordID = if ("recordId" %in% names(x)) observation_number(x$recordId) else "",
           action = "note", reason = reason_of(x), decidedBy = x$author, date = str_sub(x$submitted, 1, 10), step = "website",
           status = "open", question = "from the community: is there anything to act on?", keptIn = file)
  }
  bind_rows(rows("taxa.csv", votes), rows("observations.csv", moved)) %>%
    mutate(closed = recordID != "" & recordID %in% decided_records, status = if_else(closed, "superseded", status), question = if_else(closed, "", question)) %>%
    select(-closed)
}

# The taxa of the project's curated summary, each with its name there, ID, Common.Name, Family and Origin; the name Accepted for it, where its records go
# by that; and whether it is Listed, on the checklist. They are those of workflow/summaries, or in a project whose checklist is curated as a reviewers'
# list, those of the site's summary, with the taxa kept off the checklist too. Source scripts/utils.R first
project_taxa <- function () {
  file <- "workflow/summaries/Tracheophyta_summary.csv"
  if (file.exists(file)) return(read_text(file) %>% mutate(Accepted = "", Listed = TRUE))
  taxa <- read_summary(colClasses = "character") %>% mutate(across(everything(), blank_text))
  for (column in setdiff(c("acceptedName", "checklist_status"), names(taxa))) taxa[[column]] <- ""
  taxa %>% filter(inSummary == "1" | checklist_status != "", scientificName != "") %>%
    transmute(Taxon = scientificName, ID = id, Common.Name = commonName, Family = "", Origin = introduction_status, Accepted = acceptedName, Listed = inSummary == "1")
}

# The name which each taxon now has by the decisions of a project's key:
#   decisions      the one decision on each name, for every source - the reviewers' answer, or else an acceptance, or else any other which stands, or
#                  else the question. decisions_all has every one
#   accepted       the names on the checklist, and species_held the species of which it has more than one infrataxon
#   of             the name to which any is given, for as long as one leads to another. A species of which the checklist has a single infrataxon, and
#                  which isn't held at species, is that infrataxon - rule 3 of notes/curatorial-rules.md
#   of_record      that of a record, which keeps its own if a curator has rejected it, since what it was isn't known, or if nothing is decided
names_now <- function (key) {
  all <- key %>% filter(action != "note", source == "", recordID == "", status != "superseded")
  accepted <- unique(all$name[all$action == "accept"])
  all <- all %>% mutate(name = ifelse(name %in% accepted, name, str_remove(name, " sp\\.$")),
                        order = case_when(step == "review sheet" ~ 1, action == "accept" ~ 2, status == "standing" & action != "undecided" ~ 3, TRUE ~ 4)) %>%
    arrange(name, order, desc(date))
  decisions <- distinct(all, name, .keep_all = TRUE)
  below <- accepted[str_detect(accepted, " (ssp|var)\\. ")]
  infrataxa <- split(below, word(below, 1, 2))
  infrataxa <- infrataxa[!names(infrataxa) %in% accepted]
  single <- unlist(infrataxa[lengths(infrataxa) == 1])
  single <- single[!names(single) %in% decisions$name[decisions$action == "hold at species"]]
  of <- function (name) {
    for (i in 1:5) {
      at <- match(name, decisions$name)
      name <- ifelse(!name %in% accepted & !is.na(at) & decisions$action[at] == "rename", decisions$newName[at], name)
    }
    ifelse(name %in% names(single), unname(single[name]), name)
  }
  decided <- c(accepted, names(infrataxa), decisions$name[decisions$action != "undecided"])
  of_record <- function (name, remarks) {
    current <- of(name)
    rejected <- str_detect(remarks, "taxon key: |curator's decision for this source: ") & !name %in% accepted
    ifelse(rejected | !current %in% decided, name, current)
  }
  list(decisions = decisions, decisions_all = all, accepted = accepted, species_held = names(infrataxa)[lengths(infrataxa) > 1], of = of, of_record = of_record)
}

# Check that a working list follows the definitions above
check_working_list <- function (working) {
  if (!identical(names(working), working_list_columns)) {
    stop("The columns of the working list are not those of working_list_columns: ", paste(names(working), collapse = ", "))
  }
  expect_among(working$decision, names(working_list_goes_to), "decisions")
  stopifnot("A name has more than one row in the working list" = !duplicated(working$scientificName),
            "A decision goes to the wrong list" = working$goes_to == unname(working_list_goes_to[working$decision]))
  invisible(working)
}
