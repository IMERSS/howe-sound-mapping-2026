# The working list of the region's vascular plants: every name reported, with the decision on it from the common review key, its records, and
# the evidence for it, by which its review is ordered. It is written afresh on every run, so never edit it: a decision is changed in the file
# which the key's keptIn names. Its columns are those of Galiano's and the Saanich Peninsula's - see ../../scripts/review_key.R.
#
# confidence, regionally_confirmed and to_review are Emma Menchions' score of the evidence for a name, whether the BC CDC lists it for the
# province, and whether it is still to be reviewed - see ../../notes/curatorial-rules.md.
#
# Input:  ../keys/common_review_key.csv, ../summaries/Tracheophyta_summary.csv, ../synthesized, ../records/digitized/DarwinCore/iNaturalist_DwC.csv,
#         for the grade of each observation, and the BC CDC's rankings, in ../../big_data
# Output: ../working_list/Howe_Sound_Tracheophyta_working_list.csv
# With Rscript, run from this script's directory

suppressMessages({ library(dplyr); library(stringr) })
source("../../scripts/review_key.R")
source("../../scripts/curatorial_rules.R")

key <- check_review_key(read_text("../keys/common_review_key.csv"))
summary <- read_text("../summaries/Tracheophyta_summary.csv")
grades <- read_text("../records/digitized/DarwinCore/iNaturalist_DwC.csv")
records <- bind_rows(lapply(c("consolidated", "not_on_summary"), function (part)
  read_text(paste0("../synthesized/Howe_Sound_vascular_plant_records_", part, ".csv"))))
listed <- function (values, sep = "; ") paste(unique(values[values != ""]), collapse = sep)
first_of <- function (values) c(values[values != ""], "")[1]

# The records of each name. Those which GBIF has from iNaturalist are its research-grade observations
unnamed <- records$scientificName == ""
if (any(unnamed)) message(sum(unnamed), " records have no name")
counted <- records %>% filter(!unnamed) %>%
  mutate(observation = str_detect(datasetName, "^iNaturalist"),
         graded = datasetName == "iNaturalist Research-grade Observations" |
           (observation & coalesce(grades$identificationVerificationStatus[match(occurrenceID, grades$occurrenceID)], "") == "research"),
         set_aside = str_detect(identificationRemarks, "curator's decision for this record: DELETE"),
         day = ifelse(set_aside, "", coalesce(str_extract(eventDate, "^\\d{4}(-\\d{2}(-\\d{2})?)?"), "")),
         origin = case_when(observation ~ "iNaturalist", datasetName != "" ~ datasetName, TRUE ~ institutionCode)) %>%
  group_by(Taxon = scientificName) %>%
  summarise(ID = first_of(taxonID), rank = first_of(taxonRank), record_family = first_of(family), n_total = sum(!set_aside), n_research_grade = sum(graded & !set_aside),
            n_need_id = sum(observation & !graded & !set_aside), n_specimens = sum(basisOfRecord == "PreservedSpecimen" & !set_aside),
            n_sources = n_distinct(origin[!set_aside]), n_cultivated = sum(degreeOfEstablishment == "cultivated" & !set_aside), n_set_aside = sum(set_aside),
            first_record_date = if (any(day != "")) min(day[day != ""]) else "", last_record_date = if (any(day != "")) max(day) else "",
            reported_as = listed(str_replace_all(verbatimIdentification, ";", ",")), .groups = "drop")

# The decision standing on each name, for every source and record
decisions <- key %>% filter(recordID == "", source == "", status != "superseded", !is.na(review_key_actions[action]))
stopifnot("A name has more than one decision" = !duplicated(decisions$name))
of_names <- function (rows, column, sep) rows %>% group_by(Taxon = name) %>% summarise("{column}" := listed(reason, sep), .groups = "drop")
notes <- key %>% filter(action == "note", recordID == "", status != "superseded") %>% of_names("Notes", " | ")
on_records <- key %>% filter(recordID != "", action != "note", status == "standing") %>%
  mutate(reason = paste0(recordID, " ", action, ": ", reason)) %>% of_names("record_decisions", " | ")
known_as <- key %>% filter(action == "rename", source == "", recordID == "", status != "superseded") %>% mutate(reason = name, name = newName) %>% of_names("known_as", "; ")

infrataxa <- word(summary$Taxon[str_detect(summary$Taxon, " (ssp|var)\\. ")], 1, 2)
below <- c("species", "subspecies", "variety", "form", "hybrid", "complex")
at <- function (names, column) blank_text(summary[[column]][match(names, summary$Taxon)])

working <- tibble(Taxon = union(counted$Taxon, decisions$name)) %>%
  left_join(counted, by = "Taxon") %>% left_join(known_as, by = "Taxon") %>% left_join(notes, by = "Taxon") %>% left_join(on_records, by = "Taxon") %>%
  left_join(decisions %>% select(Taxon = name, taxonID, action, reason, decided_by = decidedBy, decided_on = date, question), by = "Taxon") %>%
  mutate(across(starts_with("n_"), ~ coalesce(as.integer(.x), 0L)), across(where(is.character), blank_text),
         decision = case_when(action != "" ~ unname(review_key_actions[action]), Taxon %in% infrataxa ~ "held at species",
                              !rank %in% below | !str_detect(Taxon, " ") ~ "above species", n_total == 0 & n_set_aside > 0 ~ "rejected", TRUE ~ "undecided"),
         goes_to = unname(working_list_goes_to[decision]),
         reason = ifelse(decision == "rejected" & reason == "", "every record of it is set aside", reason),
         question = ifelse(decision == "accepted" & n_total == 0, str_remove(paste0(question, "; no record now has this name: still accepted?"), "^; "), question),
         ID = case_when(at(Taxon, "ID") != "" ~ at(Taxon, "ID"), taxonID != "" ~ taxonID, TRUE ~ ID),
         common_name = at(Taxon, "Common.Name"), family = ifelse(at(Taxon, "Family") != "", at(Taxon, "Family"), record_family),
         introduction_status = ifelse(at(Taxon, "Origin") %in% c("native", "exotic"), at(Taxon, "Origin"), ""),
         is_doubtful = ifelse(decision == "rejected", "yes", ""), is_planted = ifelse(action == "planted", "yes", ""),
         is_persisting_or_waif = ifelse(action == "not established", "yes", ""), review_status = ifelse(decision == "undecided", "remaining", "complete"),
         verbatim_taxon_name = mapply(function (a, b, own) listed(setdiff(c(str_split_1(a, "; "), str_split_1(b, "; ")), own)), reported_as, known_as, Taxon)) %>%
  weigh_evidence(read_bc_ranks(file.path("../../big_data", yaml::read_yaml("../../bioreportr-prep.yaml")$data$conservationRanks)), .$n_need_id,
                 held = with(read_text("../../scripts/taxon_questions.csv"), name[held == "name, origin and status"])) %>%
  select(all_of(working_list_columns)) %>%
  arrange(match(goes_to, unique(working_list_goes_to)), match(to_review, c("yes", "maybe", "no")), desc(n_total), Taxon)
check_working_list(working)
stopifnot("A record is counted under no name, or twice" = sum(working$n_total) + sum(working$n_set_aside) == sum(!unnamed))

dir.create("../working_list", showWarnings = FALSE)
write.csv(working, "../working_list/Howe_Sound_Tracheophyta_working_list.csv", row.names = FALSE)
print(working %>% group_by(goes_to, decision) %>% summarise(names = n(), records = sum(n_total), .groups = "drop") %>% as.data.frame(), row.names = FALSE)
