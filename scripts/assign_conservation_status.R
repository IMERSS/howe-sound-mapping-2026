library(dplyr)
library(stringr)

source("scripts/utils.R")
source("scripts/project.R")

# Assign each taxon of the prepared summary its conservation status and its origin, from the BC Conservation Data Centre's table
# of rankings, named as conservationRanks in bioreportr-prep.yaml, a file of big_data (not checked in) - so that every project has
# the same for the same plant, by the rules of notes/curatorial-rules.md. Each taxon is matched to its row of the table by
# match_bc in scripts/curatorial_rules.R. This began as the 2026 synthesis of the Átl’ka7tsem/Howe Sound Biosphere
# (adfsimon-bioinfo/Howe_Sound/2026_synthesis/scripts/assign_consevation_rankings.R), whose appendix tables write the statuses so:
#   provincial_status - the provincial rank with the year of its review, e.g. "S5 (2019)"
#   bc_list           - the BC list, e.g. "Yellow", "Blue", "Red" or "Exotic"
#   national_status   - COSEWIC's status with the year of its assessment, e.g. "Endangered (2008)", "Not at Risk" left out
#   sara_status       - the schedule and status under the Species at Risk Act, e.g. "S1: Endangered (2005)"
#   provincial_concern - whether the taxon is of conservation concern, as the Conservation filter reads it: "concern"
#                        for a taxon on BC's Red or Blue list, or assessed by COSEWIC or listed under SARA as at risk;
#                        "secure" for one on the Yellow list; "unknown" for any other, e.g. an exotic or unranked taxon.
#                        Derived afresh from the statuses, rather than kept from the checklist, so that it follows the
#                        CDC's current ranks - a rank of S3S4 is on the Yellow list, and not of concern. A taxon with no
#                        BC list, since the table doesn't have it, is judged by the rank its checklist gives it: of
#                        concern if S3 or rarer across its whole range, and secure if it reaches S4 or S5
#   introduction_status - "native" or "exotic", as the table has it. A taxon of which it says neither keeps its checklist's,
#                        or is "unknown" if that gives none
# A species of which the table ranks only subspecies or varieties has the status and origin which they all share, any whose
# rank is unknown (SU) left out. Where they differ its provincial status is given as "ranked by subspecies", and its origin is its checklist's.
# A plant which the table has by another name, or no longer ranks, is found by scripts/bc_cdc_names.csv.
# A taxon the table doesn't rank keeps any provincial or national status its checklist gives it, in the columns
# provincial_conservation_status and national_conservation_status, or as project$conservation names them. conservation_source says which was used. Run after
# scripts/prepare_summary_final.R, whose output it extends in place; the output is copied into the site by R/build.R.
# This script is shared between the projects by copyFrameworkOut.sh

source("scripts/curatorial_rules.R")

ranks_file <- file.path("big_data", config$conservationRanks)
list_file <- file.path("tabular_data", config$list)
status_columns <- c("provincial_status", "bc_list", "national_status", "sara_status", "conservation_source")

clean <- rule_text

year_of <- function (date) {
  year <- str_extract(clean(date), "(19|20)\\d{2}")
  ifelse(is.na(year), "", year)
}

# A status, with "Not at Risk" left out, as the synthesis leaves it out
without_not_at_risk <- function (status) {
  status <- str_replace_all(clean(status), regex("\\bNot\\s+at\\s+Risk\\b", ignore_case = TRUE), "")
  str_trim(str_replace_all(status, "^[:;,-]+\\s*|\\s*[:;,-]+$", ""))
}

with_year <- function (status, date) {
  status <- without_not_at_risk(status)
  year <- year_of(date)
  ifelse(status != "" & year != "", paste0(status, " (", year, ")"), status)
}

sara_of <- function (schedule, status, date) {
  schedule <- str_extract(clean(schedule), "\\d+")
  prefix <- ifelse(is.na(schedule), "", paste0("S", schedule))
  status <- without_not_at_risk(status)
  body <- case_when(
    prefix != "" & status != "" ~ paste0(prefix, ": ", status),
    prefix != "" ~ prefix,
    TRUE ~ status
  )
  year <- year_of(date)
  ifelse(body != "" & year != "", paste0(body, " (", year, ")"), body)
}

ranks <- read_bc_ranks(ranks_file) %>%
  mutate(provincial_status = with_year(provincial_status, `Prov Status Review Date`),
         bc_list = clean(bc_list),
         national_status = with_year(national_status, `COSEWIC Date`),
         sara_status = sara_of(`SARA Schedule`, SARA_status, `SARA Date`))

summary <- read_summary() %>%
  mutate(id = as.character(id)) %>%
  select(-any_of(status_columns))

# The summary's own taxa, and any taxa kept off the list which scripts/prepare_set_aside.R has added, marked by their
# checklist_status - so that it may run before or after that step
taxa <- summary %>% filter(inSummary %in% c(1, "1") |
                             if_any(any_of("checklist_status"), ~ coalesce(as.character(.x), "") != ""))
# A plant which the table has by another name is matched by that, given in scripts/bc_cdc_names.csv, whether the checklist has it by
# its accepted name or not
accepted <- if ("acceptedName" %in% names(taxa)) ifelse(clean(taxa$acceptedName) == "", taxa$scientificName, taxa$acceptedName) else taxa$scientificName
bc_names <- timedFread("scripts/bc_cdc_names.csv", colClasses = "character")
other <- bc_names[match(accepted, bc_names$name), ]
# One of several names is a complex, of which the table ranks the species
bc_species <- lapply(str_split(clean(other$bcName), "; ?"), function (each) if (length(each) > 1) match(name_key(each), ranks$key) else integer())
one_name <- clean(other$bcName) != "" & lengths(bc_species) == 0
of_bc <- match_bc(ranks, ifelse(one_name, other$bcName, taxa$scientificName), taxa$id, taxa$variety, taxa$subspecies, accepted)
# A taxon in question whose origin and status turn on the answer keeps those of its checklist - see scripts/taxon_questions.csv
questions <- timedFread("scripts/taxon_questions.csv")
held <- taxa$scientificName %in% questions$name[questions$held == "name, origin and status"]
of_bc$row[held] <- NA
matched <- of_bc$row
infrataxa <- bc_of_infrataxa(ranks, taxa$scientificName, matched)
infrataxa[lengths(bc_species) > 0] <- bc_species[lengths(bc_species) > 0]
infrataxa[held] <- list(integer())
# The status of each taxon in one column of the table, or that which the infrataxa of a species share
status_in <- function (column) {
  ifelse(is.na(matched), vapply(infrataxa, function (rows) shared_value(ranks[[column]][rows]), ""), ranks[[column]][matched])
}

# The origins, reporting those changed
origin <- bc_origin(ranks, matched, infrataxa)
was <- clean(taxa$introduction_status)
changed <- origin != "" & origin != was
message("Origin taken from the BC CDC for ", sum(changed), " taxa which had another or none: ",
        paste0(taxa$scientificName[changed], " (", ifelse(was[changed] == "", "none", was[changed]), " → ", origin[changed], ")", collapse = ", "))
at <- match(taxa$id[changed], summary$id)
summary$introduction_status[at] <- origin[changed]
# A plant whose origin nothing gives is "unknown" in every project, as the Introduction filter has it
nowhere <- summary$id %in% taxa$id & clean(summary$introduction_status) %in% c("", "unlisted")
summary$introduction_status[nowhere] <- "unknown"

ranked <- taxa %>%
  transmute(id,
            provincial_status = status_in("provincial_status"),
            provincial_status = ifelse(provincial_status == "" & lengths(infrataxa) > 0, "ranked by subspecies", provincial_status),
            bc_list = status_in("bc_list"),
            national_status = status_in("national_status"),
            sara_status = status_in("sara_status"),
            conservation_source = case_when(!is.na(matched) ~ paste0("BC CDC, by ", of_bc$pass),
                                            lengths(infrataxa) == 0 ~ "",
                                            TRUE ~ "BC CDC, by the infrataxa it ranks"))

# A taxon the table doesn't rank keeps any status its checklist gives it
# The checklist's columns naming each taxon and giving its statuses, as project$conservation names them in
# scripts/project.R, by default those of checklist-catalogue-alignment-workflow's lists
columns <- modifyList(list(name = "taxon_name", provincial = "provincial_conservation_status",
                           national = "national_conservation_status"), as.list(project$conservation))
# A checklist's COSEWIC status may be a code, e.g. "E", which is spelled out as the table spells its statuses, "Not at
# Risk" being left out as the synthesis leaves it out
cosewic_codes <- c(XX = "Extinct", XT = "Extirpated", E = "Endangered", T = "Threatened", SC = "Special Concern",
                   NAR = "", DD = "Data Deficient")
spell_cosewic <- function (status) {
  status <- clean(status)
  ifelse(status %in% names(cosewic_codes), unname(cosewic_codes[status]), without_not_at_risk(status))
}

listed <- timedFread(list_file)
checklist <- tibble(scientificName = listed[[columns$name]],
                    listProvincial = clean(listed[[columns$provincial]]),
                    listNational = spell_cosewic(listed[[columns$national]])) %>%
  distinct(scientificName, .keep_all = TRUE)

ranked <- ranked %>%
  left_join(taxa %>% select(id, scientificName), by = "id") %>%
  left_join(checklist, by = "scientificName") %>%
  mutate(across(c(provincial_status, bc_list, national_status, sara_status), clean),
         # "unlisted" is no rank. The rank of a plant which the table doesn't have is the same in every project, as scripts/bc_cdc_names.csv gives it
         listProvincial = ifelse(clean(listProvincial) == "unlisted", "", listProvincial),
         shared = clean(other$provincialStatus),
         provincial_status = ifelse(shared != "", shared, provincial_status),
         conservation_source = ifelse(shared != "", "BC CDC, by scripts/bc_cdc_names.csv", conservation_source),
         fromList = provincial_status == "" & national_status == "" & conservation_source == "" & (coalesce(listProvincial, "") != "" | coalesce(listNational, "") != ""),
         provincial_status = ifelse(fromList, coalesce(listProvincial, ""), provincial_status),
         national_status = ifelse(fromList, coalesce(listNational, ""), national_status),
         conservation_source = ifelse(fromList, "checklist", conservation_source)) %>%
  select(id, all_of(status_columns))

# Whether a taxon is of conservation concern, from its BC list and its national statuses - "Data Deficient" is no
# assessment of risk, and "Not at Risk" is already left out. A taxon with no BC list is judged by its provincial rank, as the
# lists are: S1 to S3 are those of the Red and Blue lists, and a rank which reaches S4 or S5, e.g. S3S4, of the Yellow
concern_of <- function (bc_list, national_status, sara_status, provincial_status) {
  rank <- str_remove(provincial_status, "\\s*\\(.*$")
  commonest <- suppressWarnings(as.integer(str_extract(rank, "(?<=S)[1-5](?=[^1-5]*$)")))
  unlisted <- bc_list == "" & !is.na(commonest)
  national_risk <- national_status != "" & !str_detect(national_status, "^Data Deficient")
  sara_risk <- sara_status != "" & !str_detect(sara_status, "Data Deficient|Not at Risk")
  case_when(bc_list %in% c("Red", "Blue") | national_risk | sara_risk ~ "concern",
            bc_list == "Yellow" ~ "secure",
            unlisted & commonest <= 3 ~ "concern",
            unlisted ~ "secure",
            TRUE ~ "unknown")
}

out <- summary %>%
  select(-any_of("provincial_concern")) %>%
  left_join(ranked, by = "id") %>%
  mutate(across(all_of(status_columns), ~ coalesce(.x, "")),
         provincial_concern = concern_of(bc_list, national_status, sara_status, provincial_status))

write_summary(out)

# The origin of each record, establishmentMeans, is that of its taxon, in the terms of Darwin Core - one reintroduced is so whatever its taxon's. One
# of a taxon without an origin here, e.g. one off the checklist, keeps its source's
of_origin <- c(native = "native", exotic = "introduced", unknown = "uncertain")
for (file in Filter(file.exists, c(project$obsFile, file.path("tabular_data", config$labels)))) {
  records <- timedReadText(file, trim_ws = FALSE)
  was <- if ("establishmentMeans" %in% names(records)) recode(records$establishmentMeans, unknown = "uncertain", exotic = "introduced") else rep("", nrow(records))
  records$establishmentMeans <- ifelse(was == "nativeReintroduced", was, coalesce(unname(of_origin[out$introduction_status[match(records$iNaturalistTaxonId, out$id)]]), was))
  timedWrite(records, file)
}

# The list for the reviewers' Google Sheet, brought up to date with the summary
if (!is.null(config$penultimateList)) source("scripts/write_penultimate_list.R")
