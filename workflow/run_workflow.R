# Run the project's workflow, from the sources of its plant records to the list of every name reported with the decision on it. Run it whenever a
# source, a key or the reviewers' answers change:
#
#   Rscript workflow/run_workflow.R        every step, from the project's root
#   Rscript workflow/run_workflow.R 3      from step 3 on
#
#   1. sources       the project's own steps for reading its sources, those of project$workflow$sources in scripts/project.R, and one Darwin Core file
#                    for each source, by its own workflow/scripts/write_one_DwC_file_per_source.R
#   2. records       every source pooled, with the decisions on single records applied, by scripts/consolidate_records.R
#   3. decisions     the project's own keys, and no others, gathered into its common review key, by its own workflow/scripts/pool_review_decisions.R,
#                    after any steps of project$workflow$keys which prepare them
#   4. working list  every name reported, with its records and the decision on it, by scripts/write_working_list.R, and any further steps of
#                    project$workflow$lists
#   5. review list   the names in question, for the reviewers to fill in, by scripts/write_review_list.R
#
# Whichever step it begins from, it first collects what the reviewers have filled in in the review list. So save and close that, and run this again:
# from step 1 if they have given a name to another, so that its records follow. A project whose reviewers work elsewhere names no reviewList in
# bioreportr-prep.yaml, and has neither step. Each one runs only if the one before it succeeded. The site's data are then prepared from what this
# writes, by scripts/update_records.R, which runs this first.
# The steps are the same in every project, and its sources, keys, decisions and settings are its own. This script is shared between the projects by
# copyFrameworkOut.sh

source("scripts/project.R")
settings <- project$workflow
reviewed_here <- !is.null(config$reviewList)
own <- "workflow/scripts"

# Each step is a list of what runs side by side, and each of those the scripts which run one after another. Those which read the sources run from
# workflow/scripts, and the rest from the project's root
steps <- list(
  sources = c(settings$sources, list(file.path(own, "write_one_DwC_file_per_source.R"))),
  records = list("scripts/consolidate_records.R"),
  decisions = c(settings$keys, list(file.path(own, "pool_review_decisions.R"))),
  `working list` = c(list("scripts/write_working_list.R"), settings$lists),
  `review list` = if (reviewed_here) list("scripts/write_review_list.R"))

run <- function (scripts) {
  for (script in scripts) {
    message("== ", script)
    from_own <- script %in% unlist(steps$sources)
    command <- paste(if (from_own) paste("cd", own, "&&"), shQuote(file.path(R.home("bin"), "Rscript")), if (from_own) basename(script) else script)
    if (system(command) != 0) return(script)
  }
  ""
}
stop_if <- function (failed) if (any(failed != "")) stop(paste(failed[failed != ""], collapse = ", "), " failed: the steps after it were not run", call. = FALSE)

from <- as.integer(c(commandArgs(trailingOnly = TRUE), 1)[1])
stopifnot("There is no such step" = from %in% seq_along(steps))
if (reviewed_here) stop_if(run("scripts/collect_review_answers.R"))
for (step in names(steps)[from:length(steps)]) {
  message("\n", match(step, names(steps)), ". ", step)
  for (together in steps[[step]]) {
    # Those to run side by side are a list within the step
    stop_if(unlist(if (is.list(together)) parallel::mclapply(together, run, mc.cores = length(together), mc.preschedule = FALSE) else run(together)))
  }
}
