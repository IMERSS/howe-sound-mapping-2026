library(dplyr)

source("scripts/utils.R")
source("scripts/project.R")

# Assign each taxon of the checklist its reporting status afresh from its records, so that it follows the data each
# time they are refreshed rather than the ultimate list's status, fixed when that list was built. The status is
# assigned as checklist-catalogue-alignment-workflow's assign_occurrence_status assigns it, from the years of the
# taxon's records on the list - those of the catalogue marked "listed", or not marked at all:
#   confirmed   - recorded both before recentYear and since
#   unconfirmed - recorded only before it
#   new         - recorded only since it
# recentYear is the story's own, given in the settings of bioreportr.yaml, as the story page reads it - see the
# defaults of bioreportr.storyPage. The opening timeline's kinds of moment follow from these statuses - "Last seen" and
# "First noted" of an unconfirmed taxon, "Seen again" of a confirmed one, "Newly noticed" of a new one - see
# bioreportr.traces.buildEvents. A record annotated as excluded from the calculation of extirpation probability, e.g.
# of a planted population, in the file named as recordAnnotations in bioreportr.yaml, is not counted, as the story page
# doesn't count it as a sighting. A taxon none of whose records is dated keeps the status it had.
# So is its extirpation probability, solow_EP, from the same records, by solow_ep in scripts/utils.R, over the period of every dated record
# of the catalogue.
# Run after scripts/prepare_set_aside.R, which adds the records of the taxa restored to the list, and before
# scripts/intersectShapes.R. scripts/assign_accepted_names.R runs it too, for the taxa it has made one row alone, whose ids it gives as
# `only_taxa`. This script is shared between the projects by copyFrameworkOut.sh

recent_year <- yaml::read_yaml("bioreportr.yaml")$settings$recentYear %||% 2000

if (!exists("only_taxa")) only_taxa <- NULL
# A project whose workflow assigns the statuses, from sources without dates too, e.g. Harvey Janszen's checklist of Galiano Island, says so as
# workflowStatuses in scripts/project.R: from the dated records alone, many a plant he reported would become new
if (is.null(only_taxa) && isTRUE(project$workflowStatuses)) stop("This project's workflow assigns the reporting statuses: don't run this for all its taxa", call. = FALSE)

summary <- read_summary()
# A project may word its statuses in its own way - "reported" for "unconfirmed", and "new 2020", with the year of the first
# record, for "new". Its wording is kept, and only a status which differs in more than that is changed
plain_status <- function (status) case_when(startsWith(status, "new") ~ "new", status == "reported" ~ "unconfirmed", TRUE ~ status)
dated_new <- any(grepl("^new [0-9]{4}$", summary$reportingStatus))
historical <- if (any(summary$reportingStatus %in% "reported")) "reported" else "unconfirmed"
records <- timedReadText(project$obsFile)
# The period of the EP - from the earliest dated record of the catalogue to the latest, those set aside included
all_years <- suppressWarnings(as.integer(substr(records$eventDate, 1, 4)))
baseline_year <- min(all_years, na.rm = TRUE)
analysis_year <- max(all_years, na.rm = TRUE)
if ("checklist" %in% names(records)) {
  records <- records %>% filter(checklist %in% c("", "listed"))
}
# A dataset which is a species list rather than sightings, as project$ultimate names it, tells nothing of when a plant was seen
if (!is.null(project$ultimate$listOnlyDatasets)) {
  records <- records %>% filter(!stringr::str_detect(datasetName, project$ultimate$listOnlyDatasets))
}
annotations_file <- if (is.null(config$recordAnnotations)) NULL else file.path("tabular_data", config$recordAnnotations)
if (!is.null(annotations_file) && file.exists(annotations_file)) {
  excluded <- timedFread(annotations_file) %>% filter(excludeFromEP %in% c(TRUE, "TRUE")) %>% pull(occurrenceID)
  records <- records %>% filter(!(occurrenceID %in% excluded))
}

statuses <- records %>%
  transmute(id = iNaturalistTaxonId, year = suppressWarnings(as.integer(substr(eventDate, 1, 4)))) %>%
  filter(!is.na(year)) %>%
  group_by(id) %>%
  summarise(fresh = case_when(any(year < recent_year) & any(year >= recent_year) ~ "confirmed",
                              any(year < recent_year) ~ historical,
                              dated_new ~ paste("new", min(year)),
                              TRUE ~ "new"), .groups = "drop")
# A species is not new where a subspecies or variety of it was recorded before, though none was by the name of the species alone
infrataxon <- "^(\\S+ (?:× )?\\S+) (?:ssp|subsp|var|f)\\. .*$"
earlier <- records$scientificName[grepl(infrataxon, records$scientificName, perl = TRUE) & coalesce(suppressWarnings(as.integer(substr(records$eventDate, 1, 4))), 9999L) < recent_year]
known <- unique(records$iNaturalistTaxonId[records$scientificName %in% sub(infrataxon, "\\1", earlier, perl = TRUE)])
statuses <- statuses %>% mutate(fresh = ifelse(id %in% known & plain_status(fresh) == "new", "confirmed", fresh))

out <- summary %>%
  mutate(id = as.character(id)) %>%
  left_join(statuses, by = "id") %>%
  mutate(fresh = ifelse(plain_status(fresh) == plain_status(coalesce(reportingStatus, "")), reportingStatus, fresh),
         listed = !is.na(inSummary) & inSummary == 1 & (is.null(only_taxa) | id %in% only_taxa),
         changed = listed & !is.na(fresh) & coalesce(reportingStatus, "") != fresh)

changes <- out %>% filter(changed)
message("Reporting status changed for ", nrow(changes), " taxa",
        if (nrow(changes)) paste0(": ", paste0(changes$scientificName, " (", changes$reportingStatus, " → ", changes$fresh, ")",
                                               collapse = ", ")) else "")

out <- out %>%
  mutate(reportingStatus = ifelse(listed & !is.na(fresh), fresh, reportingStatus)) %>%
  select(-fresh, -changed)

# The EP of each listed taxon, from the years of its records as they now are
if ("solow_EP" %in% names(out)) {
  years_of <- records %>%
    transmute(id = iNaturalistTaxonId, year = suppressWarnings(as.integer(substr(eventDate, 1, 4)))) %>%
    filter(!is.na(year))
  years_of <- split(years_of$year, years_of$id)
  dated <- which(out$listed & out$id %in% names(years_of))
  was <- suppressWarnings(as.numeric(out$solow_EP))
  out$solow_EP <- as.character(out$solow_EP)
  out$solow_EP[dated] <- vapply(years_of[out$id[dated]], function (years) as.character(round(solow_ep(years, baseline_year, analysis_year), 3)), "")
  message("EP computed for ", length(dated), " listed taxa, of which ", sum(abs(coalesce(as.numeric(out$solow_EP), 0) - was) > 0.01, na.rm = TRUE), " moved by over 0.01")
}
out <- out %>% select(-listed)

write_summary(out)
