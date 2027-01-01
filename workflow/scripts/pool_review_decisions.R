# Pool the decisions and notes on the names of the region's vascular plants into one common review key, one row for each - see
# scripts/review_key.R for its columns, which are those of Galiano's and the Saanich Peninsula's. None of the files it is made
# from is changed: change a decision in the file which keptIn names.
#
# Input:  workflow/summaries/Tracheophyta_summary.csv             each taxon of the checklist, an acceptance
#         workflow/keys/checklist_decisions.csv                   the decisions made since on what is on the checklist
#         workflow/keys/review_key.csv                            the names given to another, and those dropped by the review, with its reasons
#         workflow/keys/source_name_decisions.csv                 the names given to another in one source alone
#         workflow/keys/record_decisions_applied.csv              the decisions on single records
#         workflow/keys/BC_non_established_plants.csv             E-Flora BC's list of the plants not established in the province, which is a
#                                                           question, and never removes one: see notes/curatorial-rules.md
#         workflow/synthesized/Howe_Sound_vascular_plant_records_not_on_summary.csv   the names on which nothing is decided
#         static/curation                             the community's notes
#         scripts/taxon_names.csv, taxon_id_corrections.csv   the decisions on names which every project follows
#         workflow/keys/review_sheet_answered.csv                 the reviewers' answers, collected from the review list, once there are any. Each
#                                                           stands in place of any decision above on its name
# Output: workflow/keys/common_review_key.csv
# Run from the project's root, by workflow/run_workflow.R

suppressMessages({ library(dplyr); library(stringr) })
source("scripts/review_list.R")
source("scripts/curatorial_rules.R")

summary <- read_text("workflow/summaries/Tracheophyta_summary.csv")
key <- read_text("workflow/keys/review_key.csv")
infrataxa <- word(summary$Taxon[str_detect(summary$Taxon, " (ssp|var)\\. ")], 1, 2)
# A species is held at species where the checklist has more than one of its infrataxa. Where it has one alone, its records are that one's, so
# there is nothing to decide - rule 3 of notes/curatorial-rules.md
several <- infrataxa[duplicated(infrataxa)]

# The checklist, with any decision made on it since
made <- read_text("workflow/keys/checklist_decisions.csv") %>% mutate(step = "checklist", keptIn = "checklist_decisions.csv")
unmade <- summary %>% filter(!Taxon %in% made$name)
accepted <- accepted_rows(unmade$Taxon, unmade$ID, "Tracheophyta_summary.csv")

# The names which the key gives to another, and those which the review dropped. One dropped for no reason that decides it, e.g. "possibly
# introduced", is a question
note <- str_remove(key$Critical.Note, "^DELETE:\\s*")
from_key <- key %>% transmute(name = Taxon, newName = Matched.Taxon, reason = note, step = "consolidation", keptIn = "review_key.csv",
  action = case_when(Matched.Taxon != "" ~ "rename", str_detect(note, "planted") ~ "planted", str_detect(note, "non-established|domesticated") ~ "not established",
                     str_detect(note, "misreported") ~ "reject", Taxon %in% several ~ "hold at species", Taxon %in% infrataxa ~ "", note != "" ~ "undecided", TRUE ~ "")) %>%
  filter(action != "", !name %in% c(summary$Taxon, made$name), newName != name) %>% mutate(status = "", question = "")
unsettled <- from_key$action == "undecided"
from_key$status[unsettled] <- "open"
from_key$question[unsettled] <- paste0("noted in review \"", from_key$reason[unsettled], "\": accept, exclude, or another name?")
from_sources <- read_text("workflow/keys/source_name_decisions.csv") %>%
  transmute(name = Taxon, source, action = "rename", newName = Matched.Taxon, reason = Critical.Note, step = "consolidation", keptIn = "source_name_decisions.csv")

# Every other name reported, on which nothing is decided
undecided <- undecided_rows("workflow/synthesized/Howe_Sound_vascular_plant_records_not_on_summary.csv", c(from_key$name, made$name, infrataxa))

on_records <- record_decision_rows()

pooled <- bind_rows(accepted, made, from_key, from_sources, undecided, on_records, decided_names(summary$Taxon, summary$ID),
                    community_notes(decided_records = on_records$recordID)) %>%
  apply_review_answers("workflow/keys/review_sheet_answered.csv") %>% finish_review_key()
write.csv(pooled, "workflow/keys/common_review_key.csv", row.names = FALSE)
print(table(pooled$action, pooled$status))
