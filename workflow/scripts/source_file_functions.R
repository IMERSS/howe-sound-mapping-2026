# Helpers shared by the scripts which each write one source's own file, digitize_*.R, and by write_one_DwC_file_per_source.R.
# Each source keeps a file of its own - records of one source are never written into the file of another.

suppressMessages({
  library(readxl); library(dplyr); library(stringr); library(sf)
})

raw.dir <- "../records/raw"
big.dir <- "../../big_data"                                   # originals too large, or too private, to be checked in
dig.dir <- "../records/digitized"
dwc.dir <- "../records/digitized/DarwinCore"                  # one file for each source, from which all records are pooled

# The boundary of the Átl'ḵa7tsem/Howe Sound Biosphere Region, as the site has it
region.file <- "../../spatial_data/vectors/Howe_Sound"

# The region's boundary was simplified for the downloads from GBIF, whose records lie up to 270 m beyond it, and
# passes over the summit of Castle Towers, whose specimens are placed to the nearest minute, 420 m beyond. A record this near is kept
near.boundary <- 500

read_text_csv <- function(path) {
  as.data.frame(readr::read_csv(path, col_types = readr::cols(.default = "c"), show_col_types = FALSE, name_repair = "minimal"))
}

blank <- function(x) { x <- as.character(x); ifelse(is.na(x) | x == "NA", "", str_squish(x)) }

# The distance in metres of each point from the region, 0 within it and NA without coordinates
distance_from_region <- function(lat, lon) {
  region <- st_transform(st_union(st_make_valid(st_zm(st_read(region.file, quiet = TRUE)))), 32610)
  lat <- suppressWarnings(as.numeric(lat)); lon <- suppressWarnings(as.numeric(lon))
  ok <- !is.na(lat) & !is.na(lon)
  out <- rep(NA_real_, length(lat))
  if (any(ok)) {
    points <- st_transform(st_as_sf(data.frame(lon = lon[ok], lat = lat[ok]), coords = c("lon", "lat"), crs = 4326), 32610)
    out[ok] <- as.numeric(st_distance(points, region))
  }
  out
}

# The number of a specimen without its prefix, zeros and suffix, by which UBC's are matched between exports: V012345 is 12345
specimen_number <- function(x) str_remove(str_extract(blank(x), "^[A-Z]*[- ]?\\d+[a-zA-Z]?$"), "^[A-Z]*[- ]?0*")

# The first collector's surname, in lower case, to compare specimens whose numbers differ
surname <- function(x) {
  first <- str_split_i(blank(x), "\\s*(;|\\||&| and |, (?=[A-Z][a-z]+ [A-Z])|/)\\s*", 1)
  first <- ifelse(str_detect(first, "^[A-Za-z'-]{3,}, "), str_extract(first, "^[^,]+"), word(first, -1))
  str_to_lower(coalesce(str_remove_all(first, "[^A-Za-z]"), ""))
}

write_source <- function(x, path) {
  x[] <- lapply(x, blank)
  write.csv(x, path, row.names = FALSE, na = "")
  message(basename(path), ": ", nrow(x), " rows")
}
