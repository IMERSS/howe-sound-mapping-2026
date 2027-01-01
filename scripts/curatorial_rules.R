library(dplyr)
library(stringr)

# The common curatorial rules of the projects which can be worked out rather than judged - see notes/curatorial-rules.md, which
# says what each is and why. They are used both upstream, by each project's workflow, to put names before its reviewers, and
# downstream, by scripts/assign_conservation_status.R and scripts/assign_accepted_names.R, to describe the taxa the reviewers
# have accepted. Nothing here accepts a name or removes one.
# This script defines functions alone. It is shared between the projects by copyFrameworkOut.sh

# A value, or "" if it has none
rule_text <- function (x) {
  x <- str_squish(as.character(x))
  ifelse(is.na(x) | x %in% c("NA", "Na", "N/A", "na"), "", x)
}

# A name without the marks by which the projects and their references write it differently: its case, the sign of a hybrid, the
# rank of its infrataxon, and any "cf.", "agg.", "complex" or "s. lat."
name_key <- function (name) {
  key <- str_replace_all(str_to_lower(rule_text(name)), "×|\\bx\\b", " ")
  key <- str_remove_all(key, "\\b(s\\.|sens\\.|sensu) ?lat[a-z]*\\.?|\\b(ssp|subsp|var|cf|agg|complex)\\b\\.?|\\bf\\.")
  str_squish(str_replace_all(key, "[.?]", " "))
}
species_key <- function (name) word(name_key(name), 1, 2)

# ── The rankings of the BC Conservation Data Centre ────────

# The table of rankings, named as conservationRanks in bioreportr-prep.yaml. Rows whose columns are shifted, their provincial status
# not a rank - e.g. in the table of 10 April 2026, Betula pumila and Spiraea douglasii var. douglasii, whose provincial status
# reads as a date - are reported and left out
read_bc_ranks <- function (file) {
  if (!file.exists(file)) {
    stop("The BC CDC's table of rankings is not at ", file, " - it is a file of big_data, which is not checked in")
  }
  ranks <- as.data.frame(data.table::fread(file, encoding = "UTF-8", colClasses = "character"))
  status <- rule_text(ranks$provincial_status)
  shifted <- status != "" & !str_detect(status, "^S[0-9HXUN?]")
  if (any(shifted)) {
    message("Left out ", sum(shifted), " rows of the rankings whose provincial status is not a rank: ",
            paste(ranks$scientificName[shifted], collapse = ", "))
  }
  ranks <- ranks[!shifted, ]
  ranks$id <- ifelse(rule_text(ranks$iNaturalistTaxonId) == "0", "", rule_text(ranks$iNaturalistTaxonId))
  ranks$key <- name_key(ranks$scientificName)
  ranks
}

# The row of the table for each taxon, in passes, each taking only a single, unambiguous match among the taxa still unmatched:
#   1. by its scientific name, before its id, since the ids were assigned to the table by its names, and some of them wrongly -
#      e.g. Festuca rubra ssp. vallicola has that of its species - then by the accepted name, if the project gives it apart
#   2. by its iNaturalist id
#   3. by a synonym which the table gives
#   4. by its variety, then its subspecies, where the project has them apart from the name
# A species of which the table ranks only subspecies or varieties has no row of its own, and is left to bc_of_infrataxa. An infrataxon
# which the table doesn't have is never given the status of its species
match_bc <- function (ranks, name, id, variety = "", subspecies = "", accepted = "") {
  matched <- rep(NA_integer_, length(name))
  pass <- rep("", length(name))
  take <- function (label, values, keys, rows = seq_along(keys), eligible = TRUE) {
    once <- !keys %in% keys[duplicated(keys)] & keys != ""
    hit <- rows[once][match(values, keys[once])]
    now <- is.na(matched) & !is.na(hit) & rule_text(values) != "" & eligible
    matched[now] <<- hit[now]
    pass[now] <<- label
    message("  by ", label, ": ", sum(now))
  }
  message("Matched to the BC CDC's rankings")
  take("scientific name", name_key(name), ranks$key)
  take("accepted name", name_key(rep_len(accepted, length(name))), ranks$key)
  # The id of a species may have been given to one of the infrataxa ranked in its place, whose status is not always the species'
  row_species <- species_key(ranks$scientificName)[match(rule_text(id), ranks$id)]
  take("iNaturalist id", rule_text(id), ranks$id, eligible = is.na(row_species) | row_species != name_key(name))
  synonyms <- str_split(rule_text(ranks$scientificName_synonyms), "[;|]")
  of_row <- rep(seq_along(synonyms), lengths(synonyms))
  synonyms <- distinct(data.frame(key = name_key(unlist(synonyms)), row = of_row))
  take("synonym", name_key(name), synonyms$key, synonyms$row)
  take("variety", name_key(variety), name_key(ranks$variety))
  take("subspecies", name_key(subspecies), name_key(ranks$subspecies))
  message("  unmatched: ", sum(is.na(matched)), " of ", length(matched))
  data.frame(row = matched, pass = pass)
}

# The rows of the infrataxa which the table ranks of each species which it doesn't rank itself - none for any other name
bc_of_infrataxa <- function (ranks, name, matched) {
  ranked <- split(seq_len(nrow(ranks)), species_key(ranks$scientificName))
  key <- name_key(name)
  lapply(seq_along(key), function (i) {
    if (is.na(matched[i]) && str_count(key[i], " ") == 1) as.integer(ranked[[key[i]]]) else integer()
  })
}

# The one value which all the rows share, or "" if they differ, or there are none. Ranks alike but for the year of their review are
# shared without it, and an infrataxon whose rank is unknown (SU) is left out where others are ranked
shared_value <- function (values) {
  if (length(values) == 0) return("")
  known <- !str_detect(values, "^(SU\\b|Unknown)")
  if (any(known)) values <- values[known]
  if (n_distinct(values) > 1) values <- str_remove(values, " \\((19|20)\\d{2}\\)$")
  if (n_distinct(values) == 1) values[1] else ""
}

# Whether each taxon is native to BC or exotic, as the table has it, or "" where it doesn't say
bc_origin <- function (ranks, matched, infrataxa) {
  origin <- str_to_lower(rule_text(ranks$Origin))
  origin[!origin %in% c("native", "exotic")] <- ""
  own <- ifelse(is.na(matched), "", origin[matched])
  ifelse(own != "", own, vapply(infrataxa, function (rows) shared_value(origin[rows]), ""))
}

# ── The evidence for a name ────────────────────────────────

# Whether each name is confirmed for the region: whether the BC CDC lists it, or its species, for the province, by any of the names
# or the id by which the project knows it. `names` is a list of the names of each, or a vector of one name each. An infrataxon
# whose species is listed counts, since the marks of rank are left out of account
regionally_confirmed <- function (ranks, names, id) {
  synonyms <- name_key(unlist(str_split(rule_text(ranks$scientificName_synonyms), "[;|]")))
  known <- setdiff(c(ranks$key, species_key(ranks$scientificName), synonyms), c("", NA))
  by_name <- vapply(names, function (each) any(name_key(each) %in% known), TRUE)
  ifelse(by_name | (rule_text(id) != "" & rule_text(id) %in% ranks$id), "yes", "no")
}

# The confidence which the evidence gives in a name, from "high" to "low" - Emma Menchions' score, by which
# checklist-catalogue-alignment-workflow orders the review of the Saanich Peninsula's plants, with the thresholds she set. It asks
# four things of a name: whether it has a voucher specimen, whether it is confirmed for the region, whether it has at least 10
# records, and whether under 75 percent of them still need an identification. It is "high" for a name with all four,
# "medium-high" with three, "medium-low" with two and "low" with fewer. A name `new` to the checklist with but a single record, or
# all of whose records need an identification, is always "low"
evidence_score <- function (n_total, n_specimens, n_need_id, confirmed, new = FALSE, min_records = 10, max_need_id = 75) {
  number <- function (x) coalesce(suppressWarnings(as.numeric(x)), 0)
  n_total <- number(n_total)
  need_id <- ifelse(n_total == 0, 0, 100 * number(n_need_id) / n_total)
  met <- (number(n_specimens) > 0) + (confirmed == "yes") + (n_total >= min_records) + (need_id < max_need_id)
  score <- c("low", "low", "medium-low", "medium-high", "high")[met + 1]
  ifelse(new & (n_total <= 1 | need_id >= 100), "low", score)
}

# Whether a name is to be reviewed - Emma Menchions' TO_REVIEW: "yes" for one still open on little evidence, "maybe" for one open on
# better, which a reviewer may settle at a glance, and "no" for one decided. Where her workflow accepts a new name of high
# confidence automatically, it is "maybe" here: the evidence orders the review, but reviewers decide. One which a reference lists
# as not established in BC is always "yes", however many records it has
review_priority <- function (open, score, not_established) {
  case_when(!open ~ "no", not_established != "" ~ "yes", score %in% c("high", "medium-high") ~ "maybe", TRUE ~ "yes")
}

# Fill in the columns of a working list - see working_list_columns in scripts/review_key.R - which weigh the evidence for each name and
# order its review: confidence and regionally_confirmed, each where the list has none already, and to_review; and give each name its
# origin as the BC CDC has it, but for any `held` until a question about it is settled. `n_need_id` is how many records of each still
# need an identification - for iNaturalist's, all but those of research grade. A name which is no taxon of its own is not scored
weigh_evidence <- function (working, ranks, n_need_id, held = character()) {
  scored <- working$goes_to != "records only"
  matched <- match_bc(ranks, working$scientificName, working$taxonID)$row
  origin <- bc_origin(ranks, matched, bc_of_infrataxa(ranks, working$scientificName, matched))
  confirmed <- regionally_confirmed(ranks, working$scientificName, working$taxonID)
  unset <- function (column) if (column %in% names(working)) rule_text(working[[column]]) == "" else rep(TRUE, nrow(working))
  working$introduction_status <- ifelse(origin != "" & !working$scientificName %in% held, origin, rule_text(working$introduction_status))
  working$regionally_confirmed <- ifelse(!scored, "", ifelse(unset("regionally_confirmed"), confirmed, working$regionally_confirmed))
  score <- evidence_score(working$n_total, working$n_specimens, n_need_id, working$regionally_confirmed, new = working$goes_to != "checklist")
  working$confidence <- ifelse(!scored, "", ifelse(unset("confidence"), score, working$confidence))
  open <- working$decision == "undecided" | rule_text(working$question) != ""
  working$to_review <- review_priority(open, working$confidence, ifelse(str_detect(rule_text(working$question), "E-Flora BC lists it"), "listed", ""))
  message("To review: ", paste(names(table(working$to_review)), table(working$to_review), collapse = ", "))
  working
}

# ── The plants not established in BC ───────────────────────

# What E-Flora BC's list of the plants not established in the province says of each name, by its own name for it or the one adopted for
# that, or "" if nothing. An infrataxon goes with its species. The list is a file of each project's workflow/keys, whose
# column Kept.On.Checklist holds the reviewers' reason for keeping one, which settles the question. A plant listed is a question
# for the reviewers, and is never removed by it
not_established_in_bc <- function (file, names) {
  listed <- as.data.frame(readr::read_csv(file, col_types = readr::cols(.default = "c"), na = character(), progress = FALSE))
  if (!"Kept.On.Checklist" %in% colnames(listed)) listed$Kept.On.Checklist <- ""
  own <- name_key(listed$Taxon)
  adopted <- name_key(listed$Name.Adopted)
  vapply(names, function (name) {
    key <- name_key(name)
    if (key == "") return("")
    at <- which(own == key | adopted == key)
    if (length(at) == 0 && str_count(key, " ") > 1) at <- which(own == word(key, 1, 2) | adopted == word(key, 1, 2))
    if (length(at) == 0 || any(rule_text(listed$Kept.On.Checklist[at]) != "")) return("")
    as <- if (key %in% own[at]) "" else paste0(", as ", paste(listed$Taxon[at], collapse = " and "), ",")
    paste0("E-Flora BC lists it", as, " as not established in BC")
  }, "", USE.NAMES = FALSE)
}

# The decisions on names which every project follows - those of scripts/taxon_names.csv and scripts/taxon_id_corrections.csv which name who decided
# them - as rows of a project's review key, for the taxa of its checklist, by the names and ids it has them under. They are notes, since the checklist
# keeps its own name for each taxon, beside which the site shows the name decided. The correction of an id alone isn't a decision, so names nobody
decided_names <- function (names, ids, folder = "scripts") {
  read <- function (file) as.data.frame(readr::read_csv(file.path(folder, file), col_types = readr::cols(.default = "c"), na = character(), progress = FALSE))
  settled <- read("taxon_names.csv")
  corrections <- read("taxon_id_corrections.csv")
  ids <- as.character(ids)
  corrected <- match(paste(names, ids), paste(corrections$name, corrections$id))
  at <- match(ifelse(is.na(corrected), ids, corrections$correctId[corrected]), settled$id)
  # A name settled comes before the correction of its id
  either <- function (name, correction) dplyr::coalesce(settled[[name]][at], corrections[[correction]][corrected], "")
  rows <- data.frame(name = names, taxonID = ids, action = "note", topic = "name", goesTo = "taxon key", reason = either("basis", "reason"),
                     decidedBy = either("decidedBy", "decidedBy"), date = either("date", "date"), step = "consolidation",
                     keptIn = ifelse(is.na(at), "taxon_id_corrections.csv", "taxon_names.csv"))
  rows[rows$decidedBy != "", ]
}
