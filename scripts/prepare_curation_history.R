library(dplyr)
library(stringr)

source("scripts/utils.R")
source("scripts/project.R")

# Prepare the history of the curatorial notes on each taxon, shown by the History tab of the curation pane, the Notes
# tab of the atlas's panel and the back of each card of the Lost Plants gallery. The notes are read from the columns of
# the project's checklist named by project$curation$history, in scripts/project.R - each field of the output, named as
# the story's curationHistorySources name it, from the first of its columns which holds a note. A field may be one of
# project$curation$expandInitials, whose reviewers' initials are spelled out, or project$curation$reviewedBy, naming
# who has reviewed the taxon.
# Each taxon is given the id by which the site knows it, matched on its scientific name in the prepared summary, which
# must be prepared first - see scripts/prepare_summary.R. If the project names a working list in bioreportr-prep.yaml,
# the taxa it holds which didn't reach the checklist - excluded by the curators, or still under review - are given
# their history from the same columns of the working list, keyed by their iNaturalist id, or by "name:" and their name
# where they have none, so that the Lost Plants gallery's Excluded and Under review tabs show their notes from this one
# file - see scripts/prepare_excluded_taxa.R. The output is copied into the site by R/build.R
# If the project names a file of curation notes, as curationNotes in bioreportr.yaml, the notes of the field named by
# project$curation$splitField - those its reviewers have added one after another to a single cell, each signed with their
# initials, e.g. "Likely planted (EM) I've seen it by Interurban Rd (JM)" - are also written to it one by one, so that each
# may be shown as a note of its own, cited to its author, as the published accounts and the notes added through the site
# are - see bioreportr.curation.loadHistory. Each note has:
#   id, scientificName - the taxon, as in the history
#   seq                - its place among the taxon's notes, in the order they were written
#   author             - its author's name, spelled out from their initials; or that of the taxon's one reviewer, by
#                        reviewedBy, for a note unsigned; or project$curation$unattributed where it can't be told
#   attribution        - "signed", "inferred" from the one reviewer, or "none"
#   kind               - "assessment"; or one of project$curation$noteKinds, by the pattern it matches, e.g. "gloss" for
#                        the expansion of an abbreviation, which the story page may leave out - see hiddenNoteKinds
#   date, verdict      - from the file of curatorial notes from which the note came, if it is one of those applied to the
#                        working list by scripts/apply_curatorial_notes.R, named as curatorialNotes in bioreportr-prep.yaml
#   comment            - its text, as written
# This script is shared between the projects by copyFrameworkOut.sh

settings <- project$curation
list_file <- file.path("tabular_data", config$list)
history_file <- file.path("tabular_data", config$curationHistory)
name_column <- settings$nameColumn

# The reviewers' signatures, and the splitting of the notes of a field into the notes each signs - see
# scripts/curation_notes.R
source("scripts/curation_notes.R")

# Name the reviewers of a taxon, each once, crediting any automatic review to its reviewer as project$curation$automatic
# says - e.g. "EM, Automatic (EM)" being simply "Emma Menchions"
name_reviewers <- function (text) {
  for (pattern in names(settings$automatic)) {
    text <- str_replace_all(text, fixed(pattern), settings$automatic[[pattern]])
  }
  named <- spell_out(text)
  vapply(str_split(named, ",\\s*"), function (names) paste(unique(names[names != ""]), collapse = ", "), character(1))
}

# A note's text, or "" if it has none
clean <- function (text) {
  text <- ifelse(is.na(text) | text == "NA", "", as.character(text))
  # data.table's fread keeps the doubled quotes by which a CSV file escapes those within a field, which are undone here
  str_trim(str_replace_all(text, fixed("\"\""), "\""))
}

# The first note among the given columns of each row
first_note <- function (rows, columns) {
  notes <- rep("", nrow(rows))
  for (column in intersect(columns, names(rows))) {
    notes <- ifelse(notes == "", clean(rows[[column]]), notes)
  }
  notes
}

# The notes of a list's rows, each with its scientificName
notes_of <- function (rows) {
  fields <- lapply(names(settings$history), function (field) {
    notes <- first_note(rows, settings$history[[field]])
    if (field %in% settings$expandInitials) expand_initials(notes) else
      # identical(), since a project whose notes name no reviewer has no reviewedBy field
      if (identical(field, settings$reviewedBy)) name_reviewers(notes) else notes
  })
  names(fields) <- names(settings$history)
  bind_cols(tibble(scientificName = rows[[name_column]]), as_tibble(fields))
}

# The fields which hold notes, as distinct from who reviewed them - a taxon with none of them has no history
note_fields <- setdiff(names(settings$history), settings$reviewedBy)

has_notes <- function (history) {
  history %>% filter(if_any(all_of(note_fields), ~ .x != ""))
}

# The list's taxa which are still on the checklist - see checklist_rows in scripts/utils.R
rawList <- checklist_rows(timedFread(list_file))
# With the notes on them of the curators reviewing outside the workflow, which scripts/apply_curatorial_notes.R adds to the working list alone
if (!is.null(config$workingList) && !is.null(settings$splitField)) {
  curated <- timedFread(file.path("tabular_data", config$workingList))
  column <- settings$history[[settings$splitField]]
  for (notes_file in config$curatorialNotes) {
    given <- timedFread(file.path("tabular_data", notes_file))
    at <- match(given[[name_column]][!given$comment %in% c(NA, "")], rawList[[name_column]])
    at <- at[!is.na(at)]
    rawList[[column]][at] <- curated[[column]][match(rawList[[name_column]][at], curated[[name_column]])]
    rawList[[settings$history[[settings$reviewedBy]]]][at] <- curated[[settings$history[[settings$reviewedBy]]]][match(rawList[[name_column]][at], curated[[name_column]])]
  }
}
taxa <- read_summary() %>%
  filter(!is.na(scientificName) & scientificName != "") %>%
  select(id, scientificName) %>%
  distinct(scientificName, .keep_all = TRUE)

listed <- notes_of(rawList) %>%
  inner_join(taxa, by = "scientificName") %>%
  mutate(id = as.character(id)) %>%
  has_notes()

# The rows of the working list which didn't reach the checklist, if the project has one
setAsideHistory <- if (is.null(config$workingList)) NULL else {
  workingList <- timedFread(file.path("tabular_data", config$workingList))
  setAside <- workingList[!(workingList[[name_column]] %in% rawList[[name_column]]), ]
  notes_of(setAside) %>%
    mutate(id = set_aside_id(setAside[[settings$idColumn]], setAside[[name_column]])) %>%
    has_notes()
}

history <- bind_rows(listed, setAsideHistory) %>%
  distinct(id, .keep_all = TRUE) %>%
  select(id, scientificName, all_of(names(settings$history)))

timedWrite(history, history_file)

# ── The notes of the split field, one by one ───────────────

notes_file <- yaml::read_yaml("bioreportr.yaml")$data$curationNotes
split_field <- settings$splitField
if (!is.null(notes_file) && !is.null(split_field)) {
  columns <- settings$history[[split_field]]
  reviewed_columns <- settings$history[[settings$reviewedBy]]
  cells_of <- function (rows, ids) tibble(id = ids, scientificName = rows[[name_column]],
                                          text = first_note(rows, columns), reviewed = first_note(rows, reviewed_columns))
  listedRows <- rawList[rawList[[name_column]] %in% listed$scientificName, ]
  cells <- cells_of(listedRows, as.character(taxa$id[match(listedRows[[name_column]], taxa$scientificName)]))
  if (!is.null(config$workingList)) {
    cells <- bind_rows(cells, cells_of(setAside, set_aside_id(setAside[[settings$idColumn]], setAside[[name_column]])))
  }
  cells <- cells %>% filter(text != "", id %in% history$id) %>% distinct(id, .keep_all = TRUE)
  # The notes of the curators reviewing outside the workflow, named as curatorialNotes in bioreportr-prep.yaml
  external <- bind_rows(lapply(config$curatorialNotes, function (external_file)
    timedReadText(file.path("tabular_data", external_file)))) %>%
    mutate(comment = str_trim(comment)) %>%
    # A verdict without a comment adds no note
    filter(comment != "")
  notes <- bind_rows(lapply(seq_len(nrow(cells)), function (i)
    split_text(cells$text[i], cells$reviewed[i], external$comment[external$taxon_name == cells$scientificName[i]]) %>%
      mutate(id = cells$id[i], scientificName = cells$scientificName[i]))) %>%
    mutate(comment = strip_instruction(comment), kind = kind_of(comment), date = "", verdict = "")
  # They keep the date and verdict of their file - a note matched by its taxon, its author and its text
  if (nrow(external)) {
    for (i in seq_len(nrow(external))) {
      match <- which(notes$scientificName == external$taxon_name[i] & notes$comment == external$comment[i] &
                     notes$author == paste(settings$reviewers[str_trim(str_split(external$reviewed_by[i], ",")[[1]])], collapse = ", "))
      notes$date[match] <- external$recorded_on[i]
      notes$verdict[match] <- external$verdict[i]
    }
  }
  notes <- notes %>% select(id, scientificName, seq, author, attribution, kind, date, verdict, comment)
  message("Split ", nrow(cells), " cells of ", split_field, " into ", nrow(notes), " notes: ",
          paste(names(table(notes$attribution)), table(notes$attribution), collapse = ", "), "; by kind ",
          paste(names(table(notes$kind)), table(notes$kind), collapse = ", "), "; ", sum(notes$verdict != ""), " with a verdict")
  timedWrite(notes, file.path("tabular_data", notes_file))
}
