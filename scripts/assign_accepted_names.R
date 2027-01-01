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
# joined to the summary - see read_summary in scripts/utils.R - so nothing upstream changes. The records take the accepted name.
#   - A taxon named in scripts/taxon_questions.csv keeps the checklist's name, since which plant it is remains a question
#     for the reviewers. Take it out of that file once it is settled
#   - A taxon whose id is in scripts/taxon_names.csv has the name given there instead of iNaturalist's, chiefly that of the BC CDC, whether
#     or not there is still a question about it
#   - The id of a taxon which is wrong, by scripts/taxon_id_corrections.csv, is corrected first, in the summary and in its records.
#     Any other id which iNaturalist no longer has, or has for a complex of species, is reported, to be added there
#   - An infrataxon given the id of its species there is held at species. Where the checklist has more than one of a species they
#     become one row, with the values of the one which comes first in that file, and any it lacks from the next. Its status and
#     extirpation probability are then worked out afresh from all their records, by scripts/assign_reporting_status.R. So are those
#     of an infrataxon which takes the place of its species, and so the records which name only that. Where the checklist has the
#     species itself as well, the infrataxon is left beside it, since taking a row off a checklist is for its reviewers
#   - No name is changed without the one before it being kept. A record keeps the name of its source in verbatimIdentification, and every
#     name applied to it before in previousIdentifications - see rename_records in scripts/utils.R. Every name and id which a taxon of the
#     checklist has had is a row of the project's nameHistory, named in bioreportr-prep.yaml, to which this script only ever adds, so that it
#     outlives the files prepared afresh, and is given in the summary as previousNames. If either would lose a name, this script stops
#   - A taxon known only to its genus, or of no id, keeps the checklist's name, as does one kept off the checklist, which goes by the
#     name under which it was reported and reviewed
# iNaturalist's taxonomy is read from the database which the taxonomy.assignr package keeps on this machine, built once by
# taxonomy.assignr::open_dumps(), and never over the network.
# Run last of the scripts which prepare the summary and its records, and before scripts/prepare_curation_history.R, which takes
# its ids from the summary. It may be run again.
# This script is shared between the projects by copyFrameworkOut.sh

questions <- timedReadText("scripts/taxon_questions.csv")
corrections <- timedReadText("scripts/taxon_id_corrections.csv")
settled <- timedReadText("scripts/taxon_names.csv")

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

# Every name by which the checklist has a taxon, with the id it was under, before either is changed
today <- as.character(Sys.Date())
named_as <- tibble(name = summary$scientificName, nameId = summary$id, source = "checklist")[is_listed, ]

# ── The ids ────────────────────────────────────────────────

wrong <- match(paste(summary$scientificName, summary$id), paste(corrections$name, corrections$id))
wrong[!is_listed] <- NA
beside <- which(corrections$correctId[wrong] %in% summary$id[is_listed & is.na(wrong)] & str_count(summary$scientificName, "\\S+") > 2)
if (length(beside)) {
  message("Left beside its species, which the checklist has too: ", paste(summary$scientificName[beside], collapse = ", "))
  wrong[beside] <- NA
}
renumber <- setNames(corrections$correctId[wrong[!is.na(wrong)]], summary$id[!is.na(wrong)])
if (length(renumber)) {
  clash <- renumber[renumber %in% summary$id[is_listed]]
  if (length(clash)) {
    stop("Two taxa of the checklist would share an id: ", paste(clash, collapse = ", "))
  }
  message("Ids corrected: ", paste0(summary$scientificName[!is.na(wrong)], " (", names(renumber), " → ", renumber, ")", collapse = ", "))
  renumbered <- function (ids) ifelse(ids %in% names(renumber), renumber[ids], ids)
  # A taxon already there under the right id, e.g. as the parent of another, gives way to that of the checklist
  replaced <- summary[summary$id %in% renumber, ]
  summary$corrected <- wrong
  summary <- summary[!(summary$id %in% renumber), ]
  summary$parentId <- renumbered(summary$parentId)
  summary$id <- renumbered(summary$id)
  # One which took the place of its own parent has the parent of that
  own_parent <- which(summary$parentId == summary$id)
  summary$parentId[own_parent] <- replaced$parentId[match(summary$id[own_parent], replaced$id)]
  for (column in c("commonName", "image")) {
    shown <- c(commonName = "commonName", image = "iNaturalistTaxonImage")[[column]]
    given <- rule_text(corrections[[column]][summary$corrected])
    summary[[shown]] <- ifelse(given != "", given, summary[[shown]])
  }

  # Those given one id are one row
  joined <- unique(unname(renumber[duplicated(renumber)]))
  for (one in joined) {
    rows <- which(summary$id == one)
    rows <- rows[order(summary$corrected[rows])]
    message("Held at species as one row: ", paste(summary$scientificName[rows], collapse = ", "))
    for (column in names(summary)) {
      values <- summary[[column]][rows]
      summary[[column]][rows[1]] <- c(values[rule_text(values) != ""], values[1])[1]
    }
    summary$scientificName[rows[1]] <- inat_taxa(one)$name
    summary[rows[1], intersect(c("subspecies", "variety", "solow_EP"), names(summary))] <- NA
    summary <- summary[-rows[-1], ]
  }
  summary$corrected <- NULL
  took_over <- replaced$id[replaced$rank %in% "species" & str_count(summary$scientificName[match(replaced$id, summary$id)], "\\S+") > 2]
  summary[summary$id %in% took_over, intersect(c("subspecies", "variety", "solow_EP"), names(summary))] <- NA
  joined <- union(joined, took_over)
  # One of them has a voucher if any of its records is a specimen
  if (length(took_over)) {
    records <- timedFread(file.path("tabular_data", config$labels), colClasses = "character")
    specimens <- records$iNaturalistTaxonId[str_to_lower(str_remove_all(records$basisOfRecord, "_")) == "preservedspecimen"]
    summary$provenance_status[summary$id %in% intersect(took_over, specimens)] <- "voucher"
  }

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
given <- ifelse(is_listed, settled$acceptedName[match(summary$id, settled$id)], NA)
asked <- own %in% questions$name & is.na(given)
named <- is_listed & !is.na(row) & !asked & rank %in% c(names(ranks), "complex") & !str_detect(own, " sp\\.$")
unsure <- is_listed & !is.na(row) & !asked & (known$active[row] == 0 | rank %in% "complex")
if (any(unsure, na.rm = TRUE)) {
  message("Taxa whose id is of a complex, or one which iNaturalist no longer has: ", paste0(own[which(unsure)], " (", summary$id[which(unsure)], ")", collapse = ", "))
}

accepted <- ifelse(!is.na(given), given, ifelse(named, marked, own))
twice <- unique(accepted[is_listed][duplicated(accepted[is_listed])])
if (length(twice)) {
  stop("Two taxa of the checklist would share a name: ", paste(twice, collapse = ", "))
}
differs <- (named | !is.na(given)) & accepted != own
summary$acceptedName <- ifelse(differs, accepted, "")
summary$iNaturalistTaxonName <- ifelse(named, name, summary$iNaturalistTaxonName)
ranked <- named & rank %in% names(ranks)
summary$rank <- ifelse(ranked, rank, summary$rank)
summary$infrataxon_status <- ifelse(ranked, ifelse(rank %in% c("subspecies", "variety", "form"), "infrataxon", "non-infrataxon"), summary$infrataxon_status)

# The rank of a name given is that which it is written with, and a species which iNaturalist has within another stands beside that
infra <- names(ranks)[match(str_extract(given, "(?<= )(ssp|var|f)\\.(?= )"), ranks)]
given_rank <- ifelse(is.na(given), NA, coalesce(infra, "species"))
summary$rank <- coalesce(given_rank, summary$rank)
if ("taxon_rank" %in% names(summary)) summary$taxon_rank <- coalesce(given_rank, as.character(summary$taxon_rank))
summary$infrataxon_status <- ifelse(is.na(given), summary$infrataxon_status, ifelse(is.na(infra), "non-infrataxon", "infrataxon"))
above <- match(summary$parentId, summary$id)
raised <- given_rank %in% "species" & summary$rank[above] %in% "species"
summary$parentId[raised] <- summary$parentId[above[raised]]

plain <- name_key(own) == name_key(accepted)
message(sum(differs), " of ", sum(is_listed), " taxa of the checklist have an accepted name other than the checklist's, ", sum(differs & plain),
        " of them only in how it is written; ", sum(asked & is_listed), " keep the checklist's until a question about them is settled")
message("Renamed: ", paste0(own[differs & !plain], " → ", accepted[differs & !plain], collapse = ", "))
DBI::dbDisconnect(taxonomy)

# ── The memory of names ────────────────────────────────────

ids_now <- summary$id[is_listed]
name_of <- setNames(accepted[is_listed], ids_now)
# The id which each now has
renumbered_id <- function (ids) ifelse(ids %in% corrections$id & !ids %in% ids_now, corrections$correctId[match(ids, corrections$id)], ids)
if (length(renumber)) named_as$id <- ifelse(named_as$nameId %in% names(renumber), renumber[named_as$nameId], named_as$nameId) else named_as$id <- named_as$nameId

# The names since given to another by the reviewers, but for those which differ only in how they are written
review <- timedReadText("workflow/keys/common_review_key.csv")
review <- review[review$action == "rename" & review$recordID == "" & review$source == "" & review$status != "superseded", ]
given_to <- setNames(c(ids_now, named_as$id), c(accepted[is_listed], named_as$name))
renamed <- tibble(id = unname(given_to[review$newName]), name = review$name, nameId = "", source = "review") %>% filter(!is.na(id), name_key(name) != name_key(review$newName[match(name, review$name)]))

history_file <- file.path("tabular_data", config$nameHistory)
history_columns <- c("id", "name", "nameId", "source", "since")
history <- if (file.exists(history_file)) timedReadText(history_file) else as_tibble(setNames(rep(list(character()), length(history_columns)), history_columns))
before <- history
history <- bind_rows(history, bind_rows(named_as, renamed, tibble(id = ids_now, name = unname(name_of), nameId = ids_now, source = "site")) %>% mutate(since = today)) %>%
  mutate(id = renumbered_id(id)) %>% distinct(id, name, nameId = ifelse(nameId == "", id, nameId), .keep_all = TRUE) %>%
  arrange(accepted[match(id, summary$id)], since)
stopifnot("The history of names would lose one" = all(paste(before$name, before$nameId) %in% paste(history$name, history$nameId)))
timedWrite(history, history_file)
earlier <- history %>% filter(id %in% ids_now, name != name_of[id]) %>% distinct(id, name) %>% group_by(id) %>% summarise(names = paste(name, collapse = name_separator))
summary$previousNames <- coalesce(earlier$names[match(summary$id, earlier$id)], "")

# The name by which the source has each record, for a project whose records don't give it, from whichever of its catalogues is at hand
catalogues <- file.path("big_data", c(config$ultimateCatalogue, config$penultimateCatalogue))
of_catalogue <- function (records) {
  found <- rep(NA_character_, nrow(records))
  for (file in catalogues[file.exists(catalogues)]) {
    source <- timedFread(file, colClasses = "character", select = c("occurrenceID", "verbatimScientificName", "originalLinkName"))
    source$name <- ifelse(rule_text(source$verbatimScientificName) != "", source$verbatimScientificName, rule_text(source$originalLinkName))
    source <- distinct(source[rule_text(source$occurrenceID) != "", c("occurrenceID", "name")])
    # Two records of one occurrenceID, by two names, can't be told apart
    source <- source[!source$occurrenceID %in% source$occurrenceID[duplicated(source$occurrenceID)], ]
    found <- coalesce(found, source$name[match(records$occurrenceID, source$occurrenceID)])
  }
  found
}
for (file in unique(file.path("tabular_data", c(config$catalogue, config$labels)))) rename_records(file, name_of, of_catalogue)

write_summary(summary)

# The status and extirpation probability of the taxa now one row, from all their records
if (length(renumber) && length(joined)) {
  only_taxa <- joined
  source("scripts/assign_reporting_status.R")
}
