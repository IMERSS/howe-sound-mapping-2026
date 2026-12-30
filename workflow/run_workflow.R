# Run the workflow, from the sources of the records to the catalogue. Each step is a script of scripts/, which says what it reads and writes.
#
#   Rscript run_workflow.R        every step
#   Rscript run_workflow.R 2      from step 2 on
#
# 1 digitize each source          records/raw and ../big_data     -> records/digitized
# 2 eliminate what one source     records/digitized,              -> records/digitized/duplicate_records.csv, records/digitized/DarwinCore,
#   repeats of another, and write keys/source_precedence.csv,        keys/names_to_review.csv
#   one Darwin Core file for each keys/duplicate_decisions.csv
# 3 pool them into the catalogue  records/digitized/DarwinCore    -> synthesized, keys/review_key.csv, keys/georeferences_to_review.csv
#
# 4 pool the review decisions     keys, summaries, synthesized    -> keys/common_review_key.csv
# 5 write the working list        keys/common_review_key.csv      -> working_list
#
# The last step of Galiano's workflow, the review workbook, is still to come, and the website does not read the catalogue or working
# list yet.

# The scripts of a step which are apart in its list run side by side; those together, one after the other
steps <- list(
  list(c("digitize_GBIF.R", "digitize_CPNWH_vascular_plants.R"), "digitize_GBIF_specimens_by_locality.R", "digitize_UNESCO_2020_list.R", c("digitize_Whistler_BioBlitz_2015.R", "digitize_Biodiversity_Squamish_checklist.R"), "test_deduplicate_records.R"),
  list("write_one_DwC_file_per_source.R"),
  list("Tracheophyta_consolidate_occurrence_records_DwC.R"),
  list("pool_review_decisions.R"),
  list("Tracheophyta_working_list.R"))

arguments <- commandArgs(trailingOnly = TRUE)
from <- if (length(arguments) > 0) as.integer(arguments[1]) else 1
stopifnot(from %in% seq_along(steps))
file <- sub("^--file=", "", grep("^--file=", commandArgs(), value = TRUE))
setwd(file.path(if (length(file) > 0) dirname(normalizePath(file)) else getwd(), "scripts"))
run <- function(scripts) {
  for (script in scripts) {
    message("== ", script)
    if (system2(file.path(R.home("bin"), "Rscript"), script) != 0) return(script)
  }
  ""
}
for (step in steps[from:length(steps)]) {
  failed <- unlist(parallel::mclapply(step, run, mc.cores = length(step), mc.preschedule = FALSE))
  if (any(failed != "")) stop(paste(failed[failed != ""], collapse = ", "), " failed")
}
