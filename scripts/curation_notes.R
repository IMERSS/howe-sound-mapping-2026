library(dplyr)
library(stringr)

# The signatures of a project's reviewers, and the splitting of a field into which they have written their notes one
# after another, e.g. "Likely planted (EM) I've seen it by Interurban Rd (JM)", into the notes each signs. Read by
# scripts/prepare_curation_history.R, which writes the notes one by one for the story page, and by
# scripts/standardize_critical_comments.R, which rewrites the field in the workflow's lists in a standard form, a note to a
# line, each closed by its signature - "Likely planted (EM)" - which these functions split again exactly.
# Expects `settings`, the project's project$curation of scripts/project.R.
# This script is shared between the projects by copyFrameworkOut.sh

# Spell out the initials of each reviewer, as a list of names
spell_out <- function (text) {
  for (initials in names(settings$reviewers)) {
    text <- str_replace_all(text, paste0("\\b", initials, "\\b"), settings$reviewers[[initials]])
  }
  text
}

# The pattern of a reviewer's signature - parentheses holding nothing but reviewers' initials, e.g. "(TL)" or "(AS, PD)";
# or reviewers' initials alone to the end of a clause - before ";", "." or the end of the note - led by a dash, e.g.
# "-QC" or "- AS, HJ", or following the end of a sentence or quotation, e.g. 'naturalized." QC' or "escape? QC"
reviewer_initials <- paste0("(?:", paste(names(settings$reviewers), collapse = "|"), ")\\b")
initials_list <- paste0(reviewer_initials, "(?:\\s*[,&/]\\s*", reviewer_initials, ")*(?=\\s*(?:[;.]|$))")
signature <- paste0("\\(\\s*(?:", reviewer_initials, "[\\s,;&/]*)+\\)",
                    "|[\u2013\u2014-]\\s*", initials_list,
                    "|(?<=[?!.\"\u201d] )", initials_list)

# Spell out the initials of the reviewers who signed a note, in their signatures alone - initials anywhere else, e.g. those
# by which Harvey Janszen names the collectors of specimens, "FL Finnerty Cove 1993", are left as written
expand_initials <- function (text) {
  str_replace_all(text, signature, spell_out)
}

# The signatures by which the notes of the split field are told apart - those above, and also reviewers' initials alone
# closing a clause after any word, e.g. "DELETE TL." or "...Harrison TL. Orcas island", which reviewers wrote without
# parentheses. Only splitting reads them so: elsewhere, initials so placed may be those of a collector, e.g. "FL."
split_signature <- paste0(signature, "|(?<=\\s)", initials_list)

# An editor's instruction closing a note, "DELETE", addressed to those compiling the list rather than to its readers,
# which is left out of the note shown - a note of nothing more is then a fragment, see project$curation$noteKinds
strip_instruction <- function (comment) {
  str_trim(str_remove(comment, "\\s*\\bDELETE[.!]*$"))
}

# The notes of a cell, each with the initials of those who signed it - the text before each signature is the note it
# signs, and a signature with no text before it, e.g. the second of "(TL) (EM)", is added to the note before
split_cell <- function (text, reviewed) {
  locations <- str_locate_all(text, split_signature)[[1]]
  notes <- list()
  start <- 1
  tidy <- function (body) str_trim(str_remove(body, "^[\\s.;,]+"))
  for (k in seq_len(nrow(locations))) {
    body <- tidy(substr(text, start, locations[k, 1] - 1))
    initials <- str_extract_all(substr(text, locations[k, 1], locations[k, 2]), reviewer_initials)[[1]]
    if (body != "") {
      notes[[length(notes) + 1]] <- list(comment = body, initials = initials, attribution = "signed")
    } else if (length(notes)) {
      notes[[length(notes)]]$initials <- unique(c(notes[[length(notes)]]$initials, initials))
    }
    start <- locations[k, 2] + 1
  }
  rest <- tidy(substr(text, start, nchar(text)))
  if (rest != "") {
    # An unsigned note is credited to the taxon's reviewer, if it has only one besides any automatic review
    reviewers <- str_trim(str_split(reviewed, ",")[[1]])
    reviewers <- setdiff(reviewers[reviewers %in% names(settings$reviewers)], "")
    notes[[length(notes) + 1]] <- if (length(reviewers) == 1) list(comment = rest, initials = reviewers, attribution = "inferred") else
      list(comment = rest, initials = character(), attribution = "none")
  }
  if (!length(notes)) {
    return(tibble(seq = integer(), author = character(), initials = character(), attribution = character(), comment = character()))
  }
  bind_rows(lapply(seq_along(notes), function (i) tibble(
    seq = i,
    author = if (length(notes[[i]]$initials)) paste(unname(settings$reviewers[notes[[i]]$initials]), collapse = ", ") else settings$unattributed %||% "Reviewers",
    initials = paste(notes[[i]]$initials, collapse = ", "),
    attribution = notes[[i]]$attribution,
    comment = notes[[i]]$comment)))
}

# The notes of a cell as split_cell splits them, any note of a curator reviewing outside the workflow - appended to the cell
# word for word, with its signature, by scripts/apply_curatorial_notes.R - being first cut out of it, so that it is
# split from whatever came before it even where that ended without punctuation or signature
split_text <- function (text, reviewed, externals) {
  for (external in externals) {
    at <- str_locate(text, fixed(external))[1, ]
    if (!is.na(at[1])) {
      after <- substr(text, at[2] + 1, nchar(text))
      signature_end <- str_locate(after, paste0("^\\s*\\(\\s*", reviewer_initials, "(?:\\s*[,&/]\\s*", reviewer_initials,
                                                 ")*\\s*\\)"))[1, 2]
      if (is.na(signature_end)) signature_end <- 0
      parts <- list(split_cell(substr(text, 1, at[1] - 1), reviewed),
                    split_cell(paste0(external, substr(after, 1, signature_end)), reviewed),
                    split_text(substr(after, signature_end + 1, nchar(after)), reviewed, setdiff(externals, external)))
      return(bind_rows(parts) %>% mutate(seq = row_number()))
    }
  }
  split_cell(text, reviewed)
}

# The kind of each note, by the first of project$curation$noteKinds whose pattern it matches
kind_of <- function (comment) {
  kind <- rep("assessment", length(comment))
  for (name in rev(names(settings$noteKinds))) {
    kind[str_detect(comment, regex(settings$noteKinds[[name]]))] <- name
  }
  kind
}

