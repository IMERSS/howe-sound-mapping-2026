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
# A taxon of the checklist without an extirpation probability, solow_EP - one restored to the list from the working list,
# which the ultimate list, where the EP is computed, lacks, see scripts/prepare_set_aside.R - is given one from the same
# records, by solow_ep in scripts/utils.R, over the period of every dated record of the catalogue, as the workflow
# computes it.
# Run after scripts/prepare_set_aside.R, which adds the records of the taxa restored to the list, and before
# scripts/intersectShapes.R. This script is shared between the projects by copyFrameworkOut.sh

recent_year <- yaml::read_yaml("bioreportr.yaml")$settings$recentYear %||% 2000

summary <- read_summary()
records <- readr::read_csv(project$obsFile, col_types = readr::cols(.default = readr::col_character()), na = character(),
                           progress = FALSE)
# The period of the EP - from the earliest dated record of the catalogue to the latest, those set aside included
all_years <- suppressWarnings(as.integer(substr(records$eventDate, 1, 4)))
baseline_year <- min(all_years, na.rm = TRUE)
analysis_year <- max(all_years, na.rm = TRUE)
if ("checklist" %in% names(records)) {
  records <- records %>% filter(checklist %in% c("", "listed"))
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
                              any(year < recent_year) ~ "unconfirmed",
                              TRUE ~ "new"), .groups = "drop")

out <- summary %>%
  mutate(id = as.character(id)) %>%
  left_join(statuses, by = "id") %>%
  mutate(listed = !is.na(inSummary) & inSummary == 1,
         changed = listed & !is.na(fresh) & coalesce(reportingStatus, "") != fresh)

changes <- out %>% filter(changed)
message("Reporting status changed for ", nrow(changes), " taxa",
        if (nrow(changes)) paste0(": ", paste0(changes$scientificName, " (", changes$reportingStatus, " → ", changes$fresh, ")",
                                               collapse = ", ")) else "")

out <- out %>%
  mutate(reportingStatus = ifelse(listed & !is.na(fresh), fresh, reportingStatus)) %>%
  select(-fresh, -changed)

# The EP of each listed taxon which lacks one, from the years of its records
if ("solow_EP" %in% names(out)) {
  years_of <- records %>%
    transmute(id = iNaturalistTaxonId, year = suppressWarnings(as.integer(substr(eventDate, 1, 4)))) %>%
    filter(!is.na(year))
  years_of <- split(years_of$year, years_of$id)
  lacking <- which(out$listed & (is.na(out$solow_EP) | trimws(as.character(out$solow_EP)) == "") & out$id %in% names(years_of))
  out$solow_EP <- as.character(out$solow_EP)
  for (r in lacking) {
    out$solow_EP[r] <- as.character(round(solow_ep(years_of[[out$id[r]]], baseline_year, analysis_year), 3))
  }
  message("EP computed for ", length(lacking), " listed taxa which lacked one",
          if (length(lacking)) paste0(": ", paste0(out$scientificName[lacking], " (", out$solow_EP[lacking], ")", collapse = ", ")) else "")
}
out <- out %>% select(-listed)

write_summary(out)
