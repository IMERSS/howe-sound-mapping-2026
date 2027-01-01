# What the scripts which each digitize one source, digitize_*.R, have in common, beside the helpers of ../../scripts/source_files.R, which are shared
# between the projects. Each source keeps a file of its own - records of one source are never written into the file of another.

suppressMessages({
  library(readxl); library(dplyr); library(stringr); library(sf)
})
source("../../scripts/source_files.R")
# blank, specimen_number, surname, tidy_name and without_author, by which records are also compared for duplicates
source("../../scripts/deduplicate_records.R")

# The distance in metres of each point from the Átl'ḵa7tsem/Howe Sound Biosphere Region, by its boundary as the site has it
distance_from_region <- function(lat, lon) distance_from("../../spatial_data/vectors/Howe_Sound", lat, lon)

# The region's boundary was simplified for the downloads from GBIF, whose records lie up to 270 m beyond it, and
# passes over the summit of Castle Towers, whose specimens are placed to the nearest minute, 420 m beyond. A record this near is kept
near.boundary <- 500
