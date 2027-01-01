library(dplyr)
library(stringr)

source("scripts/utils.R")
source("scripts/project.R")
source("scripts/review_list.R")

# Write the penultimate working list, the last before the ultimate list: every taxon on the checklist, excluded or under review, with all that is now
# known and decided of it, in the columns of the reviewers' Google Sheet - review_list_columns of scripts/review_list.R - so that the sheet may be
# brought up to date from it. It is written afresh each run, by scripts/assign_conservation_status.R once the site's summary is ready, and is sent
# nowhere. It has reviewers' initials and comments, so .gitignore keeps it out of the repository, which is public.
# Named in bioreportr-prep.yaml, as paths from the project's root:
#   penultimateList      the list written
#   penultimateChanges   if the project has a Google Sheet already, every cell in which the list differs from that sheet as it was last given,
#                        workingListOrig. The sheet may have been edited since, so change those cells alone rather than replace it
#   commonWorkingList    the list of every name reported with the decision on it
# The rows come from
#   the project's working list in those columns, workingListOrig, with the verdicts since applied to it, workingList, if it has one. The records of
#   each taxon of the ultimate list, and what is worked out from them, are that list's, which is the later. What the reviewers fill in is kept as it is
#   and after them the names never reviewed, from commonWorkingList
#   otherwise that list of every name reported, leaving out those which are of records only, e.g. a genus
# In either, taxon_name is the name settled by scripts/taxon_names.csv if there is one, and link_taxon_id, introduction_status and
# provincial_conservation_status are those which the site shows.
# This script is shared between the projects by copyFrameworkOut.sh

summary <- read_summary(colClasses = "character") %>% mutate(across(everything(), blank_text)) %>% filter(scientificName != "")
# With the taxa kept off the checklist, in a project whose summary has them
summary <- summary[summary$inSummary == "1" | if ("checklist_status" %in% names(summary)) summary$checklist_status != "" else FALSE, ]
has_sheet <- !is.null(config$workingListOrig)

if (has_sheet) {
  name_column <- project$curation$nameColumn
  original <- read_text(file.path("tabular_data", config$workingListOrig))
  penultimate <- read_text(file.path("tabular_data", config$workingList))
  stopifnot("The columns of the working list are not those of the review list" = identical(names(original), review_list_columns),
            "The curated list has other rows than the working list" = identical(original$taxon_name, head(penultimate$taxon_name, nrow(original))))
  ultimate <- read_text(file.path("tabular_data", config$list)) %>% mutate(across(everything(), ~ ifelse(.x == "NA", "", .x)))
  new <- ultimate[ultimate[[name_column]] %in% setdiff(summary$scientificName[summary$inSummary == "1"], penultimate$taxon_name), ] %>%
    mutate(review_status = "complete", TO_REVIEW = "no", annotation_status = "complete")
  penultimate <- bind_rows(penultimate, new[intersect(review_list_columns, names(new))]) %>% mutate(across(everything(), blank_text))
  at <- match(penultimate$taxon_name, ultimate[[name_column]])
  reviewers_own <- c("review_status", "TO_REVIEW", "taxon_name", review_flags, "critical_comments", "reviewed_by", "original_comment", "HJ_comment", "FPNW_comment",
                     "revised_comment", "hj_additions_deletions", "annotation_status")
  for (column in setdiff(intersect(review_list_columns, names(ultimate)), reviewers_own)) {
    later <- ultimate[[column]][at]
    # A record without an observer or a place is not to keep those of the record before it
    take <- !is.na(later) & (later != "" | str_detect(column, "^(first|last)_record_"))
    penultimate[[column]][take] <- later[take]
  }
  # The names never reviewed, which came with records gathered since the sheet was made, described by those which the site has of them
  never <- read_text(config$commonWorkingList) %>% filter(review_status == "never reviewed", !scientificName %in% penultimate$taxon_name)
  records <- read_text(project$obsFile) %>% filter(checklist == "underReview", iNaturalistTaxonId %in% never$taxonID) %>%
    mutate(scientificName = never$scientificName[match(iNaturalistTaxonId, never$taxonID)], identificationRemarks = "")
  never <- never %>% transmute(review_status = "remaining", TO_REVIEW = to_review, taxon_name = scientificName, critical_comments = question, link_name = scientificName, confidence, n_total,
                               n_research_grade, n_preserved_specimen = n_specimens, regionally_confirmed, introduction_status, verbatim_taxon_name = verbatimIdentification, common_name = vernacularName, family,
                               link_taxon_id = taxonID, annotation_status = "complete") %>%
    left_join(describe_records(list(records), never$scientificName) %>% mutate(across(everything(), as.character)), by = "link_name") %>%
    left_join(summary %>% distinct(link_taxon_id = id, .keep_all = TRUE) %>% select(link_taxon_id, taxon_rank = rank), by = "link_taxon_id")
  penultimate <- bind_rows(penultimate, never) %>% mutate(across(everything(), blank_text))
} else {
  every_name <- read_text(config$commonWorkingList)
  working <- every_name %>% filter(goes_to != "records only")
  # A species which the site holds at species, by scripts/taxon_id_corrections.csv, is one row, with the records of its infrataxa and those naming
  # it alone. Its confidence is scored afresh by the rules of notes/curatorial-rules.md, taking every record not of research grade as needing an
  # identification
  corrections <- read_text("scripts/taxon_id_corrections.csv")
  as_species <- corrections$correctId[match(paste(every_name$scientificName, every_name$taxonID), paste(corrections$name, corrections$id))]
  as_species <- ifelse(every_name$decision == "held at species", every_name$taxonID, as_species)
  with_species <- character()
  shown_as <- setNames(working$scientificName, working$scientificName)
  linked <- setNames(working$scientificName, working$scientificName)
  for (id in intersect(every_name$taxonID[every_name$decision == "held at species"], summary$id[summary$inSummary == "1"])) {
    rows <- every_name[as_species %in% id | (every_name$taxonID == id & every_name$goes_to == "checklist"), ]
    one <- match(rows$scientificName[rows$goes_to == "checklist"], working$scientificName)
    if (length(one) == 0) next
    total <- function (column) sum(as.numeric(rows[[column]]), na.rm = TRUE)
    dates <- function (column) sort(setdiff(rows[[column]], ""))
    shown <- summary[match(id, summary$id), ]
    known <- c(total("n_specimens") > 0, shown$provincial_status != "" | "yes" %in% rows$regionally_confirmed, total("n_total") >= 10,
               total("n_research_grade") > 0.25 * total("n_total"))
    kept <- one[1]
    for (column in c("n_total", "n_research_grade", "n_specimens")) working[[column]][kept] <- total(column)
    working$first_record_date[kept] <- c(dates("first_record_date"), "")[1]
    working$last_record_date[kept] <- tail(c("", dates("last_record_date")), 1)
    working$regionally_confirmed[kept] <- ifelse(known[2], "yes", "no")
    working$confidence[kept] <- c("low", "low", "medium-low", "medium-high", "high")[sum(known) + 1]
    working$to_review[kept] <- "no"
    working$question[kept] <- ""
    working$verbatimIdentification[kept] <- paste(setdiff(unique(unlist(str_split(rows$verbatimIdentification, ";\\s*"))), ""), collapse = "; ")
    with_species <- c(with_species, setNames(rep(working$scientificName[kept], nrow(rows)), rows$scientificName))
    shown_as[working$scientificName[kept]] <- shown$scientificName
    linked[working$scientificName[kept]] <- paste(rows$scientificName[rows$goes_to == "checklist"], collapse = "; ")
    if (length(one) > 1) working <- working[-one[-1], ]
  }
  lines <- function (...) vapply(seq_len(nrow(working)), function (i) paste(setdiff(vapply(list(...), `[`, "", i), ""), collapse = "\n"), "")
  penultimate <- working %>%
    transmute(review_status, TO_REVIEW = to_review, taxon_name = scientificName, is_doubtful, is_persisting_or_waif, is_planted,
              critical_comments = lines(to_lines(reason), to_lines(question), to_lines(taxonRemarks)), reviewed_by = str_replace_all(decided_by, fixed(" | "), ", "),
              link_name = scientificName, confidence, n_total, n_research_grade, n_preserved_specimen = n_specimens, regionally_confirmed, introduction_status,
              verbatim_taxon_name = verbatimIdentification, common_name = vernacularName, family, link_taxon_id = taxonID, annotation_status = "complete") %>%
    left_join(describe_records(config$reviewRecords, working$scientificName, with_species), by = "link_name") %>%
    left_join(summary %>% distinct(link_name = scientificName, .keep_all = TRUE) %>% select(link_name, taxon_rank = rank), by = "link_name")
  # The dates of the working list, for a name whose records have another. Whose record that was is not then known
  for (end in c("first_record_", "last_record_")) {
    date <- working[[paste0(end, "date")]]
    other <- blank_text(penultimate[[paste0(end, "date")]]) != date
    penultimate[[paste0(end, "date")]] <- date
    for (column in paste0(end, c("observer", "source", "id", "location"))) penultimate[[column]][other] <- ""
  }
  for (column in setdiff(review_list_columns, names(penultimate))) penultimate[[column]] <- ""
  penultimate <- penultimate %>% select(all_of(review_list_columns)) %>% mutate(across(everything(), blank_text))
}

if (!has_sheet) {
  penultimate$link_name <- unname(linked[penultimate$taxon_name])
  penultimate$taxon_name <- unname(shown_as[penultimate$taxon_name])
}
at <- match(penultimate$taxon_name, summary$scientificName)
for (column in c(link_taxon_id = "id", introduction_status = "introduction_status", provincial_conservation_status = "provincial_status")) {
  shown <- summary[[column]][at]
  field <- c(id = "link_taxon_id", introduction_status = "introduction_status", provincial_status = "provincial_conservation_status")[[column]]
  penultimate[[field]] <- ifelse(shown %in% c(NA, "", "unknown"), str_trim(penultimate[[field]]), shown)
}
settled <- read_text("scripts/taxon_names.csv")
named <- coalesce(settled$acceptedName[match(penultimate$link_taxon_id, settled$id)], penultimate$taxon_name)
# The name before is kept among its synonyms
renamed <- which(named != penultimate$taxon_name)
penultimate$verbatim_taxon_name[renamed] <- vapply(renamed, function (i) {
  paste(unique(setdiff(c(str_split(penultimate$verbatim_taxon_name[i], ";\\s*")[[1]], penultimate$taxon_name[i]), "")), collapse = "; ")
}, character(1))
penultimate$taxon_name <- named
penultimate$common_name <- coalesce(shown_common_name(penultimate$link_taxon_id, na_if(penultimate$common_name, "NA")), "")
stopifnot("Two rows of the penultimate list have one name" = !anyDuplicated(penultimate$taxon_name))

timedWrite(penultimate, config$penultimateList)
if (has_sheet && !is.null(config$penultimateChanges)) {
  had <- seq_len(nrow(original))
  # `row` is that of the sheet, whose first row is its headers
  changes <- bind_rows(lapply(review_list_columns, function (column) {
    rows <- which(penultimate[[column]][had] != blank_text(original[[column]]))
    tibble(row = rows + 1L, taxon_name = original$taxon_name[rows], field = column, was = original[[column]][rows], now = penultimate[[column]][rows])
  }), tibble(row = setdiff(seq_len(nrow(penultimate)), had) + 1L, taxon_name = penultimate$taxon_name[-had], field = "(new row)", was = "", now = "")) %>% arrange(row)
  timedWrite(changes, config$penultimateChanges)
}
