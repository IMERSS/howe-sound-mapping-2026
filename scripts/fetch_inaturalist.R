library(dplyr)
library(httr)
library(jsonlite)
library(sf)

source("scripts/utils.R")
source("scripts/project.R")

# Fetch the project's iNaturalist observations: every one of its taxon which any of the queries of project$inaturalist in
# scripts/project.R finds, by iNaturalist project, place or date, once each - as src/inatObs.js of imerss-bioinfo fetches them, and with its
# columns, to which the groups of the taxon are added. Written to big_data, which is not checked in, as <file>_<date>-assigned.csv. The workflow reads the latest there, so run workflow/run_workflow.R next.
#
# It reads what iNaturalist shows to anyone, without signing in, so an obscured observation comes without its true position.
# Those which the previous download has are carried over from it, if iNaturalist still obscures the observation.
#
# Only those added or changed since the previous download are asked for, and take their places in it. One since deleted, or which no longer answers the
# query, e.g. now named as a moss, can't be told that way, and stays until every one is asked for again, as with no previous download.
#
# Run from the project's root: Rscript scripts/fetch_inaturalist.R
#                              Rscript scripts/fetch_inaturalist.R complete    to ask for every one
# This script is shared between the projects by copyFrameworkOut.sh

settings <- project$inaturalist
previous_file <- tail(sort(list.files("big_data", paste0("^", settings$file, "_.*-assigned\\.csv$"), full.names = TRUE)), 1)
out_file <- file.path("big_data", paste0(settings$file, "_", format(Sys.Date(), "%Y_%m_%d"), "-assigned.csv"))
if (length(previous_file) && previous_file == out_file) stop(out_file, " is already there: move it away to fetch it again", call. = FALSE)

previous <- if (length(previous_file)) read.csv(previous_file, colClasses = "character", na.strings = NULL, encoding = "UTF-8")
since <- if (!is.null(previous) && !"complete" %in% commandArgs(trailingOnly = TRUE)) {
  # A day more, for the hours between its time and ours
  format(as.Date(sub(".*_(\\d{4}_\\d{2}_\\d{2})-assigned\\.csv$", "\\1", previous_file), "%Y_%m_%d") - 1)
}

# iNaturalist asks for no more than about one request a second
inat_get <- function (path, query) {
  Sys.sleep(1)
  response <- RETRY("GET", paste0("https://api.inaturalist.org/v2/", path), query = query, user_agent("R data preparation script"), times = 5, pause_base = 5)
  stop_for_status(response)
  fromJSON(content(response, as = "text", encoding = "UTF-8"), simplifyVector = FALSE)
}

observation_fields <- paste0("(id:!t,time_observed_at:!t,observed_on:!t,quality_grade:!t,obscured:!t,location:!t,positional_accuracy:!t,captive:!t,",
  "positioning_method:!t,positioning_device:!t,user:(login:!t,name:!t),photos:(url:!t),",
  "taxon:(id:!t,name:!t,rank:!t,preferred_common_name:!t,ancestor_ids:!t))")

text <- function (value) if (is.null(value)) "" else as.character(value)

to_row <- function (o) {
  location <- if (is.null(o$location)) c("", "") else strsplit(o$location, ",")[[1]]
  list(id = text(o$id), time_observed_at = text(if (is.null(o$time_observed_at)) o$observed_on else o$time_observed_at), observed_on = text(o$observed_on),
    user_login = text(o$user$login), user_name = text(o$user$name), quality_grade = text(o$quality_grade), coordinates_obscured = tolower(text(o$obscured)),
    image_url = if (length(o$photos)) text(o$photos[[1]]$url) else "", positional_accuracy = text(o$positional_accuracy),
    positioning_method = text(o$positioning_method), positioning_device = text(o$positioning_device),
    scientific_name = text(o$taxon$name), common_name = text(o$taxon$preferred_common_name), captive = tolower(text(o$captive)),
    taxon_id = text(o$taxon$id), taxon_rank = text(o$taxon$rank), latitude = location[1], longitude = location[2],
    ancestors = paste(unlist(o$taxon$ancestor_ids), collapse = ","))
}

fetch_query <- function (query) {
  pages <- list()
  above <- 0
  repeat {
    answer <- inat_get("observations", c(query, list(taxon_id = settings$taxon, per_page = 200, order = "asc", order_by = "id",
                                              id_above = format(above, scientific = FALSE), fields = observation_fields)))
    if (above == 0) expected <- answer$total_results
    if (length(answer$results) == 0) break
    pages[[length(pages) + 1]] <- bind_rows(lapply(answer$results, to_row))
    above <- answer$results[[length(answer$results)]]$id
  }
  rows <- bind_rows(pages)
  asked <- paste(names(query), query, collapse = ", ")
  cat(nrow(rows), "observations of", asked, "- of", expected, "expected\n")
  if (nrow(rows) < expected * 0.995) stop("iNaturalist did not give every observation of ", asked, call. = FALSE)
  rows
}

observations <- bind_rows(lapply(settings$queries, function (query) fetch_query(if (is.null(since)) query else modifyList(query, list(updated_since = since)))))
asked_for <- observations$id
# Those outside settings$boundary, if it is given, are left out, since a query is only of a place or a square
if (!is.null(settings$boundary) && nrow(observations)) {
  boundary <- st_read(settings$boundary, quiet = TRUE) %>% st_zm() %>% st_geometry() %>% st_transform(4326) %>% st_make_valid() %>% st_union()
  observations <- observations %>% filter(longitude != "")
  points <- st_as_sf(observations, coords = c("longitude", "latitude"), crs = 4326)
  observations <- observations[lengths(st_intersects(points, boundary)) > 0, ]
  cat(nrow(observations), "of them within the boundary\n")
}
# Those which the project holds already, by settings$held, wherever they now are and whatever they are now named
if (!is.null(settings$held)) {
  held <- setdiff(settings$held(), observations$id)
  asked_for <- c(asked_for, held)
  again <- bind_rows(lapply(split(held, ceiling(seq_along(held) / 200)), function (some) {
    answer <- inat_get("observations", list(id = paste(some, collapse = ","), per_page = 200, fields = observation_fields))
    bind_rows(lapply(answer$results, to_row))
  }))
  cat(nrow(again), "of the", length(held), "others which the project holds\n")
  observations <- bind_rows(observations, again)
}
if (nrow(observations) == 0) {
  timedWrite(previous, out_file)
  cat("Nothing has been added or changed since", since, "\n")
  quit(status = 0)
}
observations <- observations %>% distinct(id, .keep_all = TRUE)

# The groups of each taxon, from its ancestors
groups <- c("phylum", "kingdom", "class", "order", "infraorder", "superfamily", "family", "subfamily", "genus")
lineages <- strsplit(observations$ancestors, ",")
ids <- unique(unlist(lineages))
taxa <- bind_rows(lapply(split(ids, ceiling(seq_along(ids) / 200)), function (some) {
  answer <- inat_get("taxa", list(id = paste(some, collapse = ","), per_page = 200, fields = "(id:!t,name:!t,rank:!t)"))
  bind_rows(lapply(answer$results, function (taxon) list(id = as.character(taxon$id), name = taxon$name, rank = taxon$rank)))
}))
if (length(setdiff(ids, taxa$id))) stop("iNaturalist did not give the taxa ", paste(setdiff(ids, taxa$id), collapse = ", "), call. = FALSE)
of_group <- lapply(setNames(groups, groups), function (group) { found <- taxa[taxa$rank == group, ]; setNames(found$name, found$id) })
each <- data.frame(row = rep(seq_along(lineages), lengths(lineages)), id = unlist(lineages))
for (group in groups) {
  found <- each[each$id %in% names(of_group[[group]]), ]
  observations[[group]] <- ""
  observations[[group]][found$row] <- of_group[[group]][found$id]
}

# The true positions which the previous download has
observations$private_latitude <- ""
observations$private_longitude <- ""
if (!is.null(previous)) {
  known <- previous[!previous$private_latitude %in% c("", "NA"), ]
  at <- match(observations$id, known$id)
  carried <- !is.na(at) & observations$coordinates_obscured == "true"
  observations$private_latitude[carried] <- known$private_latitude[at[carried]]
  observations$private_longitude[carried] <- known$private_longitude[at[carried]]
  cat(sum(carried), "true positions carried over from", previous_file, "-", sum(observations$coordinates_obscured == "true") - sum(carried), "obscured without one\n")
}

result <- observations %>% mutate(nameStatus = "accepted") %>%
  select(id:longitude, private_latitude, private_longitude, all_of(groups), nameStatus)
if (!is.null(since)) {
  cat(sum(result$id %in% previous$id), "observations changed and", sum(!result$id %in% previous$id), "added since", since, "\n")
  result <- bind_rows(previous[!previous$id %in% asked_for, ], result) %>% arrange(as.numeric(id)) %>% select(all_of(names(result)))
  # How many iNaturalist has in all, where the queries alone say what is wanted
  if (is.null(settings$boundary)) {
    in_all <- sum(sapply(settings$queries, function (query) inat_get("observations", c(query, list(taxon_id = settings$taxon, per_page = 1, fields = "(id:!t)")))$total_results))
    if (in_all < nrow(result)) cat("To note:", nrow(result) - in_all, "observations here are no longer among those of iNaturalist's which the project takes. A complete fetch removes them\n")
  }
}
timedWrite(result, out_file)
cat(nrow(result), "observations, the latest of", max(result$observed_on), "\n")
