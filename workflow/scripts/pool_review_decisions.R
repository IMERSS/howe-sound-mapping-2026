# Pool the decisions and notes on the names of the region's vascular plants into one common review key, one row for each - see
# ../../scripts/review_key.R for its columns, which are those of Galiano's and the Saanich Peninsula's. None of the files it is made
# from is changed: change a decision in the file which keptIn names.
#
# Input:  ../summaries/Tracheophyta_summary.csv             each taxon of the checklist, an acceptance
#         ../keys/checklist_decisions.csv                   the decisions made since on what is on the checklist
#         ../keys/review_key.csv                            the names given to another, and those dropped by the review, with its reasons
#         ../keys/source_name_decisions.csv                 the names given to another in one source alone
#         ../keys/record_decisions_applied.csv              the decisions on single records
#         ../keys/BC_non_established_plants.csv             E-Flora BC's list of the plants not established in the province, which is a
#                                                           question, and never removes one: see ../../notes/curatorial-rules.md
#         ../synthesized/Howe_Sound_vascular_plant_records_not_on_summary.csv   the names on which nothing is decided
#         ../../static/curation                             the community's notes
# Output: ../keys/common_review_key.csv
# With Rscript, run from this script's directory

suppressMessages({ library(dplyr); library(stringr) })
source("../../scripts/review_key.R")
source("../../scripts/curatorial_rules.R")

summary <- read_text("../summaries/Tracheophyta_summary.csv")
key <- read_text("../keys/review_key.csv")
others <- read_text("../synthesized/Howe_Sound_vascular_plant_records_not_on_summary.csv")
infrataxa <- word(summary$Taxon[str_detect(summary$Taxon, " (ssp|var)\\. ")], 1, 2)

asked <- function (rows, question) rows %>% mutate(status = "open", question = question)
listed_as <- function (names) not_established_in_bc("../keys/BC_non_established_plants.csv", names)

# The checklist, with any decision made on it since
made <- read_text("../keys/checklist_decisions.csv") %>% mutate(step = "checklist", keptIn = "checklist_decisions.csv")
accepted <- summary %>% filter(!Taxon %in% made$name) %>%
  transmute(name = Taxon, taxonID = ID, action = "accept", step = "checklist", keptIn = "Tracheophyta_summary.csv", listed = listed_as(Taxon),
            status = ifelse(listed == "", "standing", "open"),
            question = ifelse(listed == "", "", paste0(listed, ": keep it on the checklist, or exclude it?"))) %>% select(-listed)

# The names which the key gives to another, and those which the review dropped. One dropped for no reason that decides it, e.g. "possibly
# introduced", is a question
note <- str_remove(key$Critical.Note, "^DELETE:\\s*")
from_key <- key %>% transmute(name = Taxon, newName = Matched.Taxon, reason = note, step = "consolidation", keptIn = "review_key.csv",
  action = case_when(Matched.Taxon != "" ~ "rename", str_detect(note, "planted") ~ "planted", str_detect(note, "non-established|domesticated") ~ "not established",
                     str_detect(note, "misreported") ~ "reject", Taxon %in% infrataxa ~ "hold at species", note != "" ~ "undecided", TRUE ~ "")) %>%
  filter(action != "", !name %in% c(summary$Taxon, made$name), newName != name)
unsettled <- from_key$action == "undecided"
from_key <- bind_rows(from_key[!unsettled, ], asked(from_key[unsettled, ], paste0("noted in review \"", from_key$reason[unsettled], "\": accept, exclude, or another name?")))
from_sources <- read_text("../keys/source_name_decisions.csv") %>%
  transmute(name = Taxon, source, action = "rename", newName = Matched.Taxon, reason = Critical.Note, step = "consolidation", keptIn = "source_name_decisions.csv")

# Every other name reported at species or below, on which nothing is decided. One of which every record is of a cultivated plant is planted,
# until it is decided otherwise
undecided <- others %>%
  filter(!str_detect(identificationRemarks, "taxon key: |curator's decision for this record: DELETE"), str_detect(scientificName, " "),
         taxonRank %in% c("species", "subspecies", "variety", "form", "hybrid", "complex"), !scientificName %in% c(from_key$name, made$name, infrataxa)) %>%
  group_by(name = scientificName) %>%
  summarise(taxonID = c(taxonID[taxonID != ""], "")[1], records = n(), cultivated = all(degreeOfEstablishment == "cultivated"), .groups = "drop") %>%
  mutate(step = "consolidation", keptIn = "Howe_Sound_vascular_plant_records_not_on_summary.csv")
planted <- undecided %>% filter(cultivated) %>%
  mutate(action = "planted", reason = "known only from plants marked as captive or cultivated on iNaturalist") %>% select(-records, -cultivated)
undecided <- undecided %>% filter(!cultivated) %>% mutate(action = "undecided", listed = listed_as(name)) %>%
  asked(paste0("not yet decided (", .$records, ifelse(.$records == 1, " record", " records"), "): accept, exclude, or another name?",
               ifelse(.$listed == "", "", paste0(" ", .$listed, ".")))) %>% select(-records, -cultivated, -listed)

on_records <- read_text("../keys/record_decisions_applied.csv") %>%
  transmute(name, source, recordID, action, newName = newValue, reason, decidedBy, date, step = "record", keptIn = "record_decisions.csv",
            status = ifelse(applied == "no", "open", "standing"), question = ifelse(applied == "no", paste0("not applied: ", problem, ". Which record is meant?"), ""))

pooled <- finish_review_key(bind_rows(accepted, made, from_key, from_sources, planted, undecided, on_records, community_notes("../../static/curation")))
write.csv(pooled, "../keys/common_review_key.csv", row.names = FALSE)
print(table(pooled$action, pooled$status))
