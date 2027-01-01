library(dplyr)
library(httr)
library(jsonlite)
library(sf)

source("scripts/utils.R")
source("scripts/project.R")

# Fetch from GBIF every record of the project's taxon within its boundary, and every one which names the place without a position
# there, e.g. a specimen never georeferenced, as project$gbif names them in scripts/project.R. Written to big_data, which is not checked
# in, as <file>_<date>.csv, with found saying which of the two a record was found by.
#
# The observations which GBIF has from iNaturalist are not asked for: scripts/fetch_inaturalist.R has them all, up to date. Nothing else is left
# out here, though much of it repeats other sources: scripts/deduplicate_records.R is where that is decided.
#
# Run from the project's root: Rscript scripts/fetch_gbif.R
# This script is shared between the projects by copyFrameworkOut.sh

settings <- project$gbif
out_file <- file.path("big_data", paste0(settings$file, "_", format(Sys.Date(), "%Y_%m_%d"), ".csv"))

fields <- c("gbifID", "datasetKey", "datasetName", "occurrenceID", "kingdom", "phylum", "class", "order", "family", "genus", "species", "infraspecificEpithet",
  "taxonRank", "scientificName", "acceptedScientificName", "verbatimIdentification", "locality", "verbatimLocality", "stateProvince", "island", "individualCount",
  "decimalLatitude", "decimalLongitude", "coordinateUncertaintyInMeters", "elevation", "eventDate", "basisOfRecord", "institutionCode", "collectionCode",
  "catalogNumber", "recordNumber", "identifiedBy", "dateIdentified", "license", "recordedBy", "establishmentMeans", "occurrenceRemarks", "habitat")

gbif_get <- function (path, query = list()) {
  response <- RETRY("GET", paste0("https://api.gbif.org/v1/", path), query = query, user_agent("R data preparation script"), timeout(120), times = 5, pause_base = 3)
  stop_for_status(response)
  fromJSON(content(response, as = "text", encoding = "UTF-8"), simplifyVector = FALSE)
}

to_row <- function (record) {
  lapply(setNames(fields, fields), function (field) {
    value <- record[[field]]
    if (is.null(value)) "" else gsub("[\r\n]+", " ", paste(unlist(value), collapse = " | "))
  })
}

inaturalist <- "50c9509d-22c7-4a22-a47d-8c48425ef4a7"
# A record of a plant looked for and not found is no record of it
present <- "PRESENT"

fetch <- function (found, ...) {
  facet <- gbif_get("occurrence/search", list(taxonKey = settings$taxon, occurrenceStatus = present, limit = 0, facet = "datasetKey", facetLimit = 1000, ...))$facets[[1]]
  datasets <- setdiff(sapply(facet$counts, `[[`, "name"), inaturalist)
  # Some datasets at a time, since an address may only be so long
  rows <- lapply(split(datasets, ceiling(seq_along(datasets) / 25)), function (some) {
    asked <- c(list(taxonKey = settings$taxon, occurrenceStatus = present, limit = 300, ...), setNames(as.list(some), rep("datasetKey", length(some))))
    pages <- list()
    offset <- 0
    repeat {
      answer <- gbif_get("occurrence/search", c(asked, list(offset = offset)))
      pages[[length(pages) + 1]] <- bind_rows(lapply(answer$results, to_row))
      offset <- offset + length(answer$results)
      if (answer$endOfRecords || length(answer$results) == 0) break
    }
    if (offset < answer$count * 0.995) stop("GBIF did not give every record ", found, call. = FALSE)
    bind_rows(pages)
  }) %>% bind_rows()
  cat(nrow(rows), "records", found, "from", length(datasets), "datasets\n")
  rows %>% mutate(found = found)
}

# GBIF is asked for a simple outline drawn around the boundary, since it takes no intricate one, whose ring runs anticlockwise. The records
# are then those within settings$margin metres of the boundary itself, e.g. of specimens placed only to the nearest minute, or else within it
margin <- if (is.null(settings$margin)) 0 else settings$margin
boundary <- st_read(settings$boundary, quiet = TRUE) %>% st_zm() %>% st_geometry() %>% st_transform(32610) %>% st_make_valid() %>% st_union()
outline <- function (metres) {
  around <- boundary %>% st_buffer(margin + metres) %>% st_simplify(dTolerance = metres / 2) %>% st_make_valid() %>% st_transform(4326) %>% st_cast("POLYGON")
  stopifnot(length(around) == 1)
  ring <- unname(around[[1]][[1]])
  ahead <- ring[-1, ]; behind <- ring[-nrow(ring), ]
  if (sum((ahead[, 1] - behind[, 1]) * (ahead[, 2] + behind[, 2])) > 0) ring <- ring[rev(seq_len(nrow(ring))), ]
  paste0("POLYGON((", paste(sprintf("%.4f %.4f", ring[, 1], ring[, 2]), collapse = ","), "))")
}
within <- fetch("within the boundary", geometry = outline(2000))
metres <- st_as_sf(within, coords = c("decimalLongitude", "decimalLatitude"), crs = 4326) %>% st_transform(32610) %>% st_distance(boundary) %>% as.numeric()
within <- within[metres <= margin, ]
cat(nrow(within), "of them within the boundary\n")

records <- bind_rows(within, fetch("naming the place", q = settings$place, country = settings$country)) %>% distinct(gbifID, .keep_all = TRUE)

# The search for the place finds it anywhere in a record, even in the name of a collector
named <- grepl(settings$place, do.call(paste, records[c("locality", "verbatimLocality", "island", "habitat", "occurrenceRemarks")]), ignore.case = TRUE)
records <- records %>% filter(found == "within the boundary" | named)

# The name as the source itself gives it, with any doubt it has of it. GBIF's own is that of its taxonomy: it leaves out a cf. or aff., and may be
# another name than the source's, so that a doubtful specimen would pass for a certain one, and a synonym for an identification made anew
records$verbatimScientificName <- ""
records$identificationQualifier <- ""
answered <- rep(FALSE, nrow(records))
ask <- function (rows) {
  pool <- curl::new_pool(host_con = 6)
  for (i in rows) local({
    at <- i
    handle <- curl::new_handle(useragent = "R data preparation script", timeout = 60, url = paste0("https://api.gbif.org/v1/occurrence/", records$gbifID[at], "/verbatim"))
    curl::multi_add(handle, pool = pool, done = function (response) {
      if (response$status_code != 200) return()
      record <- fromJSON(rawToChar(response$content), simplifyVector = FALSE)
      term <- function (name) { value <- record[[paste0("http://rs.tdwg.org/dwc/terms/", name)]]; if (is.null(value)) "" else trimws(gsub("\\s+", " ", value)) }
      name <- term("scientificName")
      if (name == "" && term("genus") != "") {
        marker <- c(subspecies = "ssp.", variety = "var.", var = "var.", subsp = "ssp.", form = "f.")[gsub("[^a-z]", "", tolower(term("taxonRank")))]
        below <- term("infraspecificEpithet")
        name <- paste(term("genus"), term("specificEpithet"), if (below != "") paste(if (is.na(marker)) "ssp." else marker, below))
      }
      records$verbatimScientificName[at] <<- trimws(gsub("\\s+", " ", name))
      records$identificationQualifier[at] <<- term("identificationQualifier")
      answered[at] <<- TRUE
    })
  })
  curl::multi_run(pool = pool)
}
# A thousand at a time, and any which GBIF was too busy to answer again
for (attempt in 1:4) for (rows in split(which(!answered), ceiling(seq_along(which(!answered)) / 1000))) ask(rows)
if (mean(answered) < 0.995) stop("GBIF did not give the source's own name of ", sum(!answered), " records", call. = FALSE)
missing <- records$verbatimScientificName == ""
cat(sum(!missing), "records given their source's own name,", sum(records$identificationQualifier != ""), "with a qualifier of it, and", sum(missing), "without one\n")
records$verbatimScientificName[missing] <- records$scientificName[missing]

titles <- sapply(unique(records$datasetKey), function (key) gbif_get(paste0("dataset/", key))$title)
records$datasetName <- titles[records$datasetKey]

timedWrite(records, out_file)
print(records %>% count(found, datasetName, sort = TRUE), n = 60)
