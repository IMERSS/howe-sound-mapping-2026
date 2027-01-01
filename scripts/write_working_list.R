library(dplyr)
library(stringr)

source("scripts/utils.R")
source("scripts/project.R")
source("scripts/review_key.R")
source("scripts/curatorial_rules.R")

# Write the project's working list of vascular plants: every name reported, with the decision on it from the project's own common review key, its
# records, and the evidence for it, by which its review is ordered. The checklist, the names excluded and those under review are all filtered from
# it. It is written afresh on every run, so never edit it: a decision is changed in the file which the key's keptIn names. Its columns are those of
# scripts/review_key.R. confidence, regionally_confirmed and to_review are Emma Menchions' score of the evidence for a name, whether the BC CDC lists
# it for the province, and whether it is still to be reviewed - see notes/curatorial-rules.md.
#
# Input:  workflow/keys/common_review_key.csv     the decisions, by workflow/scripts/pool_review_decisions.R
#         workflow/synthesized                    the records, by scripts/consolidate_records.R
#         the description of the taxa accepted, by project_taxa of scripts/review_key.R, and in workflow/summaries/archive that of those taken off
#         the checklist since
#         what an earlier review knew of each name, by project$workflow$reviewed_before, in a project which began from one: see below
#         workflow/records/digitized/DarwinCore/iNaturalist_DwC.csv, for the grade of each observation
#         the BC CDC's rankings, conservationRanks of bioreportr-prep.yaml, in big_data
# Output: commonWorkingList of bioreportr-prep.yaml
# Run from the project's root, by workflow/run_workflow.R. This script is shared between the projects by copyFrameworkOut.sh

first_of <- function (values) c(values[values != ""], "")[1]
listed <- function (values, sep = "; ") paste(unique(values[values != ""]), collapse = sep)

key <- check_review_key(read_text("workflow/keys/common_review_key.csv"))
taxa <- project_taxa()
summary <- taxa[taxa$Listed, ]
records <- bind_rows(lapply(c("consolidated", "not_on_summary"), function (part)
  read_text(paste0("workflow/synthesized/", project$consolidation$name, "_vascular_plant_records_", part, ".csv"))))
observations <- read_text("workflow/records/digitized/DarwinCore/iNaturalist_DwC.csv")

# ── The records of each name ───────────────────────────────

unnamed <- records$scientificName == ""
if (any(unnamed)) message(sum(unnamed), " records have no name")
now <- names_now(key)
records <- records %>% filter(!unnamed) %>%
  mutate(observation = str_detect(datasetName, "^iNaturalist"),
         graded = datasetName == "iNaturalist Research-grade Observations" |
           (observation & coalesce(observations$identificationVerificationStatus[match(occurrenceID, observations$occurrenceID)], "") == "research"),
         set_aside = str_detect(identificationRemarks, "curator's decision for this record: DELETE"),
         # The name under which a curator found a single record isn't one by which its new taxon is known, or others of that name would follow it
         renamed = str_detect(identificationRemarks, "curator's decision for this record: rename"),
         Taxon = now$of_record(scientificName, identificationRemarks),
         day = ifelse(set_aside, "", coalesce(str_extract(eventDate, "^\\d{4}(-\\d{2}(-\\d{2})?)?"), "")),
         origin = case_when(observation ~ "iNaturalist", datasetName != "" ~ datasetName, TRUE ~ institutionCode),
         reported = str_replace_all(verbatimIdentification, ";", ","))
counted <- records %>% group_by(Taxon) %>%
  summarise(rank = first_of(taxonRank), record_family = first_of(family), record_ID = first_of(taxonID[scientificName == Taxon]),
            n_total = sum(!set_aside), n_research_grade = sum(graded & !set_aside), n_need_id = sum(observation & !graded & !set_aside),
            n_specimens = sum(basisOfRecord == "PreservedSpecimen" & !set_aside), n_sources = n_distinct(origin[!set_aside]),
            n_cultivated = sum(degreeOfEstablishment == "cultivated" & !set_aside), n_set_aside = sum(set_aside),
            first_record_date = if (any(day != "")) min(day[day != ""]) else "", last_record_date = if (any(day != "")) max(day) else "",
            all_rejected = all(set_aside | (str_detect(identificationRemarks, "taxon key: |curator's decision for this source: ") & !Taxon %in% now$accepted)),
            remarks = listed(str_remove(identificationRemarks[str_detect(identificationRemarks, "(taxon key|curator's decision for this (source|record)): ")],
                                        "^.*(taxon key|curator's decision for this (source|record)): (DELETE: )?")),
            reported_as = listed(c(reported[!renamed], scientificName)), .groups = "drop")
# It is listed there only if it is found nowhere else, so that none is lost
elsewhere <- unlist(str_split(c(counted$reported_as, counted$Taxon, key$name), "; "))
former <- records %>% filter(renamed, !reported %in% elsewhere) %>% group_by(Taxon) %>% summarise(former = listed(reported), .groups = "drop")

# ── The decision on each name ──────────────────────────────

of_names <- function (rows, column, sep) rows %>% group_by(Taxon = name) %>% summarise("{column}" := listed(reason, sep), .groups = "drop")
questions <- now$decisions_all %>% filter(question != "") %>% group_by(Taxon = name) %>% summarise(question = listed(question), .groups = "drop")
notes <- key %>% filter(action == "note", recordID == "", status != "superseded") %>% of_names("taxonRemarks", " | ")
on_records <- key %>% filter(recordID != "", action != "note", status == "standing") %>%
  mutate(reason = str_replace(str_squish(paste0(recordID, " ", action, " ", newName, ": ", reason)), " : ", ": "), name = now$of(name)) %>% of_names("record_decisions", " | ")
known_as <- key %>% filter(action == "rename", source == "", recordID == "", status != "superseded") %>% mutate(reason = name, name = now$of(newName)) %>% of_names("known_as", "; ")

# The last description of each taxon in the older summaries, for one taken off the checklist since, which may have no records to describe it
earlier <- bind_rows(lapply(rev(sort(list.files("workflow/summaries/archive", "^Tracheophyta_summary_.*\\.csv$", full.names = TRUE))), function (file) {
  x <- read_text(file)
  names(x) <- make.names(names(x), unique = TRUE)
  x[c("Taxon", "ID", "Common.Name", "Family")]
}))
if (nrow(earlier) == 0) earlier <- summary[0, c("Taxon", "ID", "Common.Name", "Family")]
earlier <- earlier %>% mutate(across(everything(), blank_text)) %>% distinct(Taxon, .keep_all = TRUE)

below <- c("species", "subspecies", "variety", "form", "hybrid", "complex")
excluding <- c("reject", "not established", "planted")
working <- tibble(Taxon = union(counted$Taxon, c(now$accepted, now$decisions$name[now$decisions$action %in% c(excluding, "undecided")]))) %>%
  left_join(counted, by = "Taxon") %>% left_join(former, by = "Taxon") %>% left_join(known_as, by = "Taxon") %>% left_join(notes, by = "Taxon") %>%
  left_join(on_records, by = "Taxon") %>% left_join(questions, by = "Taxon") %>%
  left_join(now$decisions %>% select(Taxon = name, key_ID = taxonID, action, key_reason = reason, decided_by = decidedBy, decided_on = date), by = "Taxon") %>%
  mutate(across(starts_with("n_"), ~ coalesce(as.integer(.x), 0L)), all_rejected = coalesce(all_rejected, FALSE), across(where(is.character), blank_text),
         decision = case_when(action == "accept" ~ "accepted", action == "reject" ~ "rejected", action %in% c("not established", "planted") ~ "not established",
                              action == "hold at species" | Taxon %in% now$species_held ~ "held at species",
                              action == "hold at genus" | (rank != "" & !rank %in% below) | !str_detect(Taxon, " ") ~ "above species",
                              # A question open in the key is not settled by what was decided of its records
                              all_rejected & action != "undecided" ~ "rejected", TRUE ~ "undecided"),
         goes_to = unname(working_list_goes_to[decision]),
         reason = case_when(decision == "held at species" & Taxon %in% now$species_held ~ "the checklist has more than one of its infrataxa",
                            key_reason != "" ~ key_reason, decision %in% c("rejected", "not established") & remarks != "" ~ remarks,
                            decision == "rejected" & n_set_aside > 0 ~ "every record of it is set aside", TRUE ~ ""),
         doubt = case_when(decision != "accepted" ~ "", n_total == 0 & n_set_aside > 0 ~ "every record of it is set aside: still accepted?",
                           n_total == 0 ~ "no record now has this name: still accepted?",
                           n_cultivated == n_total ~ "every record of it is of a cultivated plant: still accepted?", TRUE ~ ""),
         # A name which no key has yet is a question too
         question = ifelse(action == "" & decision == "undecided", paste0("not yet decided (", n_total, ifelse(n_total == 1, " record", " records"), "): accept, exclude, or another name?"), question),
         question = str_remove_all(paste(question, doubt, sep = "; "), "^; |; $"))

# The description of a taxon is the summary's, or else that of its records, or else the last it had in an older summary
described <- function (column, from_records) {
  own <- summary[[column]][match(working$Taxon, summary$Taxon)]
  before <- blank_text(earlier[[column]][match(working$Taxon, earlier$Taxon)])
  from_records <- blank_text(from_records)
  blank_text(ifelse(!is.na(own), own, ifelse(from_records != "", from_records, before)))
}
# What the review which a project began from knew of each name: its flags, its score of the evidence, and how far its review had come are kept, and so are its
# description, where there is no other, its counts of the records, for a name of which none is pooled, and its first and last dates, where they are of a
# record which isn't pooled. The counts of the pool are checked first
known_before <- function (rows) {
  stopifnot("A record is counted under no name, or twice" = sum(rows$n_total) + sum(rows$n_set_aside) == nrow(records))
  if (is.null(project$workflow$reviewed_before)) return(rows)
  before <- project$workflow$reviewed_before()
  before <- before[match(rows$scientificName, before$scientificName), ]
  none <- rows$n_total == 0 & rows$n_set_aside == 0
  for (column in setdiff(names(before), "scientificName")) {
    own <- if (column %in% names(rows)) as.character(rows[[column]]) else rep("", nrow(rows))
    known <- blank_text(before[[column]])
    # Where it had no date it may say so in words
    if (str_detect(column, "_record_date$")) known <- coalesce(str_extract(known, "^\\d{4}.*"), "")
    kept <- if (column %in% c("vernacularName", "family", "introduction_status")) own == "" else
      if (column == "first_record_date") none | (known != "" & known < own) else if (column == "last_record_date") none | known > own else if (str_detect(column, "^n_")) none else if (column == "review_status") rows$decision == "undecided" else rep(TRUE, nrow(rows))
    rows[[column]] <- ifelse(kept & known != "", known, own)
  }
  rows %>% mutate(across(starts_with("n_"), ~ coalesce(as.integer(.x), 0L)))
}
origin <- blank_text(summary$Origin[match(working$Taxon, summary$Taxon)])
held <- with(read_text("scripts/taxon_questions.csv"), name[held == "name, origin and status"])
working <- working %>%
  mutate(scientificName = Taxon, taxonID = described("ID", ifelse(record_ID != "", record_ID, key_ID)), family = described("Family", record_family),
         vernacularName = described("Common.Name", observations$vernacularName[match(Taxon, observations$scientificName)]),
         introduction_status = ifelse(origin %in% c("native", "exotic"), origin, ""),
         is_doubtful = ifelse(decision == "rejected", "yes", ""), is_persisting_or_waif = ifelse(decision == "not established" & action != "planted", "yes", ""),
         is_planted = ifelse(action == "planted", "yes", ""), review_status = ifelse(decision == "undecided", "remaining", "complete"),
         verbatimIdentification = mapply(function (own, ...) listed(setdiff(unlist(str_split(c(...), "; ")), own)), Taxon, reported_as, former, known_as)) %>%
  known_before() %>%
  weigh_evidence(read_bc_ranks(file.path("big_data", config$conservationRanks)), .$n_need_id, held = held) %>%
  select(all_of(working_list_columns)) %>%
  # Those to be reviewed come first within each list
  arrange(match(goes_to, unique(working_list_goes_to)), match(to_review, c("yes", "maybe", "no")), desc(n_total), scientificName) %>% as.data.frame()

check_working_list(working)
checklist <- working$scientificName[working$goes_to == "checklist"]
beside <- intersect(word(checklist[str_detect(checklist, " (ssp|var)\\. ")], 1, 2), checklist)
# A question for the project's reviewers, which the report of scripts/update_records.R passes on
if (length(beside) > 0) message("To note: the checklist has a species beside its own subspecies or varieties: ", paste0("*", beside, "*", collapse = ", "))

dir.create(dirname(config$commonWorkingList), showWarnings = FALSE)
write.csv(working, config$commonWorkingList, row.names = FALSE, na = "")
print(working %>% group_by(goes_to, decision) %>% summarise(names = n(), records = sum(n_total), .groups = "drop") %>% as.data.frame(), row.names = FALSE)
gone <- setdiff(summary$Taxon, checklist)
new <- setdiff(checklist, summary$Taxon)
if (length(new) > 0) message("New to the checklist, to be described: ", paste(new, collapse = ", "))
if (length(gone) > 0) message("No longer on the checklist: ", paste(gone, collapse = ", "))
