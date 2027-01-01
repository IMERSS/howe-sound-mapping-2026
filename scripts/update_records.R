# Bring the project up to date with iNaturalist and GBIF, in one command, by the rules of notes/curatorial-rules.md, 22 to 26:
#
#   1. fetch     what was added to or changed on iNaturalist since the last fetch, and what GBIF has
#   2. sort      each record into those already represented, those identified anew, which are updated, and those which are new, by
#                workflow/run_workflow.R. A name never decided on goes under review
#   3. prepare   the site's data, by the steps which project$update names in scripts/project.R, in order
#   4. check     that the checklist is as it was. If not, it stops here, before the site is built
#   5. build     the panes which count the plants, and the site
#
# It ends with a short report, big_data/update_report.md, of what there is for people to look at. It commits and publishes nothing.
#
# Run from the project's root: Rscript scripts/update_records.R
# with, if wanted, any of
#   complete      ask iNaturalist for every observation, not only those changed: once or twice a year, to lose those since deleted
#   no-fetch      prepare the site again without fetching, e.g. once the reviewers have made decisions
#   go-on         build the site after a check which stopped it, once somebody has looked at the report
#   ../another-project ../and-another     the projects to update, one after another, in place of this one. A . is this one
#
# If a step fails, run it again: what was fetched the same day isn't fetched twice, and the report still tells of all that has changed.
# This script is shared between the projects by copyFrameworkOut.sh

arguments <- commandArgs(trailingOnly = TRUE)
rscript <- file.path(R.home("bin"), "Rscript")
options_given <- intersect(arguments, c("complete", "no-fetch", "go-on"))
projects <- setdiff(arguments, options_given)
if (any(!file.exists(file.path(projects, "scripts", "update_records.R")))) stop("Neither an option nor a project: ", paste(projects[!file.exists(file.path(projects, "scripts", "update_records.R"))], collapse = ", "), call. = FALSE)

if (length(projects) > 0) {
  # One at a time, since iNaturalist asks for no more than a request a second
  home <- getwd()
  ended <- vapply(projects, function (path) {
    setwd(path); on.exit(setwd(home))
    message("\n######## ", basename(getwd()))
    system2(rscript, c("scripts/update_records.R", options_given))
  }, integer(1))
  for (path in projects) message(basename(normalizePath(path)), ": ", if (ended[[path]] == 0) "up to date" else "stopped - see above", ", ", file.path(path, "big_data/update_report.md"))
  quit(status = max(ended))
}

suppressPackageStartupMessages(library(dplyr))
source("scripts/utils.R")
source("scripts/project.R")

today <- format(Sys.Date(), "%Y_%m_%d")
log_dir <- "big_data/update_log"
before_file <- "big_data/before_update.rds"
report_file <- "big_data/update_report.md"
dir.create(log_dir, showWarnings = FALSE, recursive = TRUE)

# ---- What the project has ----

read_all_text <- function (file) {
  x <- timedReadText(file)
  x[] <- lapply(x, function (v) coalesce(v, ""))
  x
}
changes_file <- "workflow/records/digitized/identification_changes.csv"
present <- function () {
  records <- bind_rows(lapply(config$reviewRecords %||% project$obsFile, function (file) {
    x <- read_all_text(file)
    transmute(x, id = occurrenceID, from = ifelse(grepl("inaturalist", occurrenceID), "iNaturalist", "Other sources"))
  }))
  working <- read_all_text(config$commonWorkingList)
  summary <- read_all_text(project$summaryFile)
  list(records = records, review = working$scientificName[working$goes_to == "under review"],
       checklist = summary %>% filter(inSummary == "1") %>% transmute(id, name = scientificName, status = sub("^new .*", "new", reportingStatus)),
       changes = if (file.exists(changes_file)) read_all_text(changes_file))
}
# As it was before the update began, kept until it has ended, so that one which failed or was stopped is still told of whole
if (!file.exists(before_file)) saveRDS(present(), before_file)
before <- readRDS(before_file)

# ---- The steps ----

notes <- character()
run <- function (what, command, arguments) {
  began <- Sys.time()
  log <- file.path(log_dir, paste0(gsub("[^A-Za-z0-9]+", "_", what), ".log"))
  status <- suppressWarnings(system2(command, arguments, stdout = log, stderr = log))
  lines <- readLines(log, warn = FALSE)
  if (status != 0) {
    message(paste(tail(lines, 12), collapse = "\n"))
    stop(what, " failed, so the steps after it were not run. All it said is in ", log, ". Run this again once it is put right", call. = FALSE)
  }
  notes <<- c(notes, sub("^To note: ?", "", grep("^To note:", lines, value = TRUE)))
  message(sprintf("%-52s %4.0f s", what, as.numeric(difftime(Sys.time(), began, units = "secs"))))
}
run_r <- function (script, ...) run(script, rscript, c(script, ...))

if (!"go-on" %in% options_given) {
  if (!"no-fetch" %in% options_given) {
    for (fetch in list(c("scripts/fetch_inaturalist.R", project$inaturalist$file, "-assigned"), c("scripts/fetch_gbif.R", project$gbif$file, ""))) {
      if (file.exists(file.path("big_data", paste0(fetch[2], "_", today, fetch[3], ".csv")))) message(fetch[1], ": fetched already today")
      else run_r(fetch[1], intersect(options_given, "complete"))
    }
  }
  run_r("workflow/run_workflow.R")
  for (step in project$update$steps) run_r(step)
}

# ---- What has changed ----

now <- present()
of_checklist <- match(now$checklist$id, before$checklist$id)
gained <- now$checklist$name[is.na(of_checklist)]
lost <- before$checklist$name[!before$checklist$id %in% now$checklist$id]
moved <- which(now$checklist$status != before$checklist$status[of_checklist])
anew <- if (is.null(now$changes)) data.frame(route = character()) else anti_join(now$changes, before$changes %||% now$changes[0, ], by = c("route", "record", "former", "now"))
listed <- function (names, most = 40) if (length(names) == 0) "none" else paste0(paste0("*", head(names, most), "*", collapse = ", "), if (length(names) > most) paste0(" and ", length(names) - most, " more"))

wrong <- c(if (length(lost)) paste0("The checklist has lost ", listed(lost)),
           if (length(gained)) paste0("The checklist has gained ", listed(gained)),
           if (length(moved) > 0.05 * nrow(now$checklist)) paste0(length(moved), " of the ", nrow(now$checklist), " plants of the checklist have another status, more than new records are likely to account for"),
           if (nrow(now$records) < 0.99 * nrow(before$records)) paste0("There are ", nrow(before$records) - nrow(now$records), " fewer records than before"))
stopped <- length(wrong) > 0 && !"go-on" %in% options_given

sorted <- sapply(c("iNaturalist", "Other sources"), function (from) {
  ids <- now$records$id[now$records$from == from]
  new <- sum(!ids %in% before$records$id)
  changed <- sum(anew$route == if (from == "iNaturalist") "iNaturalist" else "GBIF")
  c(max(0, length(ids) - new - changed), changed, new)
})
specimens <- anew %>% filter(route == "GBIF")
report <- c(
  paste0("# Update of ", format(Sys.Date(), "%Y-%m-%d")), "",
  if (stopped) c("**Stopped before the site was built, for somebody to look at this first:**", "", paste("-", wrong), "",
                 "If it is as it should be, e.g. by a decision of the reviewers, run `Rscript scripts/update_records.R go-on`.", ""),
  "| Records | iNaturalist | Other sources |", "|---|---|---|",
  paste0("| ", c("Already represented", "Identified anew", "New"), " | ", format(sorted[, 1], big.mark = ",", trim = TRUE), " | ", format(sorted[, 2], big.mark = ",", trim = TRUE), " |"), "",
  "## To look at", "",
  paste0("- **New under review, ", length(setdiff(now$review, before$review)), ":** ", listed(setdiff(now$review, before$review))),
  paste0("- **No longer under review, ", length(setdiff(before$review, now$review)), ":** ", listed(setdiff(before$review, now$review))),
  paste0("- **Status changed, ", length(moved), ":** ", if (length(moved) == 0) "none" else paste0("*", now$checklist$name[moved], "* (", before$checklist$status[of_checklist][moved], " to ", now$checklist$status[moved], ")", collapse = ", ")),
  paste0("- **Specimens and others identified anew, ", nrow(specimens), "**", if (nrow(specimens)) ":" else ""),
  if (nrow(specimens)) with(head(specimens, 40), paste0("  - ", source, " ", record, ": ", ifelse(former == "", "not named", paste0("*", former, "*")), " to *", now, "* - ", done)),
  if (nrow(specimens) > 40) paste0("  - and ", nrow(specimens) - 40, " more, in `", changes_file, "`"),
  if (length(notes)) paste("-", notes), "",
  paste0("The checklist has ", nrow(now$checklist), " plants", if (length(c(lost, gained)) == 0) ", as before", ", and ", length(now$review), " names are under review. Nothing has been committed or published."))
writeLines(report, report_file)
if (stopped) {
  message("\n", paste(report, collapse = "\n"))
  quit(status = 1)
}

# ---- The panes and the site ----

for (pane in project$update$panes) {
  run(paste("knit", pane), rscript, c("-e", shQuote(sprintf("source('R/knit_render.R', local = TRUE)$value(normalizePath('content/story/%s.Rmd'), encoding = 'UTF-8')", pane))))
}
run_r("R/build.R")
source("R/npm.R")
npm <- find_npm()
Sys.setenv(PATH = paste(dirname(npm), Sys.getenv("PATH"), sep = .Platform$path.sep))
run("npm run build", npm, c("run", "build"))

file.remove(before_file)
message("\n", paste(report, collapse = "\n"), "\n\nLook at the site, then commit it. This report is in ", report_file)
