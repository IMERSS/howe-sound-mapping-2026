library(dplyr)
library(stringr)

source("scripts/utils.R")
source("scripts/project.R")
source("scripts/curatorial_rules.R")

# Give each taxon of the checklist the name accepted by all the projects - that which iNaturalist now has for it, by its id - so
# that one plant has one name whichever site it is seen on, by the rules of notes/curatorial-rules.md. The rank of an infrataxon is
# written as iNaturalist has it, "ssp.", "var." or "f.", and no name keeps a "complex", "agg.", "s. lat.", "cf." or "?".
# The name which the project's own checklist gives a taxon, chiefly that of the regional floras, is kept as checklistName
# wherever it differs, and shown on the site beside it. It remains the name by which the project's lists, keys and records are
# joined to the summary - see read_summary in scripts/utils.R - so nothing upstream changes.
#   - A taxon named in scripts/taxon_questions.csv keeps the checklist's name, since which plant it is remains a question
#     for the reviewers. Take it out of that file once it is settled
#   - The id of a taxon which is wrong, by scripts/taxon_id_corrections.csv, is corrected first, in the summary and in its records.
#     Any other id which iNaturalist no longer has, or has for a complex of species, is reported, to be added there
#   - A taxon known only to its genus, or of no id, keeps the checklist's name, as does one kept off the checklist, which goes by the
#     name under which it was reported and reviewed
# iNaturalist's taxonomy is read from the database which the taxonomy.assignr package keeps on this machine, built once by
# taxonomy.assignr::open_dumps(), and never over the network.
# Run last of the scripts which prepare the summary and its records, and before scripts/prepare_curation_history.R, which takes
# its ids from the summary. It may be run again.
# This script is shared between the projects by copyFrameworkOut.sh

read_csv_text <- function (file) as.data.frame(readr::read_csv(file, col_types = readr::cols(.default = "c"), na = character(), progress = FALSE))
questions <- read_csv_text("scripts/taxon_questions.csv")
corrections <- read_csv_text("scripts/taxon_id_corrections.csv")

taxonomy_file <- file.path(taxonomy.assignr::dumps_dir(), "taxonomy-dumps.sqlite3")
if (!file.exists(taxonomy_file)) {
  stop("No taxonomy database at ", taxonomy_file, ": build it once with taxonomy.assignr::open_dumps()")
}
taxonomy <- DBI::dbConnect(RSQLite::SQLite(), taxonomy_file, flags = RSQLite::SQLITE_RO)
inat_taxa <- function (ids) {
  DBI::dbGetQuery(taxonomy, paste0("SELECT id, name, rank, active FROM inat_taxon WHERE id IN (", paste0("'", ids, "'", collapse = ", "), ")"))
}

summary <- read_summary() %>% mutate(id = as.character(id), parentId = as.character(parentId))
is_listed <- summary$inSummary %in% c(1, "1")

# ── The ids ────────────────────────────────────────────────

wrong <- match(paste(summary$scientificName, summary$id), paste(corrections$name, corrections$id))
wrong[!is_listed] <- NA
renumber <- setNames(corrections$correctId[wrong[!is.na(wrong)]], summary$id[!is.na(wrong)])
if (length(renumber)) {
  clash <- renumber[renumber %in% summary$id[is_listed]]
  if (length(clash)) {
    stop("Two taxa of the checklist would share an id: ", paste(clash, collapse = ", "))
  }
  message("Ids corrected: ", paste0(summary$scientificName[!is.na(wrong)], " (", names(renumber), " → ", renumber, ")", collapse = ", "))
  renumbered <- function (ids) ifelse(ids %in% names(renumber), renumber[ids], ids)
  # A taxon already there under the right id, e.g. as the parent of another, gives way to that of the checklist
  summary <- summary[!(summary$id %in% renumber), ]
  summary$parentId <- renumbered(summary$parentId)
  summary$id <- renumbered(summary$id)

  # In the records, only the field of the id on the lines which have it, so that the rest of each file is left as it was
  for (file in unique(file.path("tabular_data", c(config$catalogue, config$labels)))) {
    records <- timedFread(file, colClasses = "character")
    lines <- readLines(file, encoding = "UTF-8")
    stopifnot("The records have fields of more than one line" = length(lines) == nrow(records) + 1)
    column <- which(names(records) == "iNaturalistTaxonId")
    at <- which(records$iNaturalistTaxonId %in% names(renumber))
    lines[at + 1] <- set_field(lines[at + 1], column, renumber[records$iNaturalistTaxonId[at]])
    con <- file(file, "wb")
    writeLines(lines, con, sep = "\r\n", useBytes = TRUE)
    close(con)
    message("  of ", length(at), " records of ", file)
  }
}

# ── The names ──────────────────────────────────────────────

is_listed <- summary$inSummary %in% c(1, "1")
known <- inat_taxa(summary$id[is_listed])
row <- ifelse(is_listed, match(summary$id, known$id), NA)
ranks <- c(species = "", hybrid = "", subspecies = "ssp.", variety = "var.", form = "f.")
rank <- known$rank[row]
name <- known$name[row]
marked <- ifelse(rank %in% c("subspecies", "variety", "form"), str_replace(name, "\\s(?=\\S+$)", paste0(" ", ranks[rank], " ")), name)

own <- summary$scientificName
asked <- own %in% questions$name
named <- is_listed & !is.na(row) & !asked & rank %in% c(names(ranks), "complex") & !str_detect(own, " sp\\.$")
unsure <- is_listed & !is.na(row) & !asked & (known$active[row] == 0 | rank %in% "complex")
if (any(unsure, na.rm = TRUE)) {
  message("Taxa whose id is of a complex, or one which iNaturalist no longer has: ", paste0(own[which(unsure)], " (", summary$id[which(unsure)], ")", collapse = ", "))
}

accepted <- ifelse(named, marked, own)
twice <- unique(accepted[is_listed][duplicated(accepted[is_listed])])
if (length(twice)) {
  stop("Two taxa of the checklist would share a name: ", paste(twice, collapse = ", "))
}
differs <- named & accepted != own
summary$acceptedName <- ifelse(differs, accepted, "")
summary$iNaturalistTaxonName <- ifelse(named, name, summary$iNaturalistTaxonName)
ranked <- named & rank %in% names(ranks)
summary$rank <- ifelse(ranked, rank, summary$rank)
summary$infrataxon_status <- ifelse(ranked, ifelse(rank %in% c("subspecies", "variety", "form"), "infrataxon", "non-infrataxon"), summary$infrataxon_status)

plain <- name_key(own) == name_key(accepted)
message(sum(differs), " of ", sum(is_listed), " taxa of the checklist have an accepted name other than the checklist's, ", sum(differs & plain),
        " of them only in how it is written; ", sum(asked & is_listed), " keep the checklist's until a question about them is settled")
message("Renamed: ", paste0(own[differs & !plain], " → ", accepted[differs & !plain], collapse = ", "))
DBI::dbDisconnect(taxonomy)

write_summary(summary)
