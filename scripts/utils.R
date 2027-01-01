library(sf)
library(stringr)

lat_lon <- function (data) {
  return (st_transform(data, "+proj=longlat +datum=WGS84"))
}

round_geom <- function (geom, digits) {
  if (inherits(geom, "POINT")) {
    st_point(round(as.numeric(geom), digits))
  } else if (inherits(geom, "MULTIPOINT")) {
    st_multipoint(round(as.matrix(geom), digits))
  } else if (inherits(geom, "LINESTRING")) {
    st_linestring(round(as.matrix(geom), digits))
  } else if (inherits(geom, "MULTILINESTRING")) {
    st_multilinestring(lapply(geom, round, digits = digits))
  } else if (inherits(geom, "POLYGON")) {
    st_polygon(lapply(geom, round, digits = digits))
  } else if (inherits(geom, "MULTIPOLYGON")) {
    st_multipolygon(lapply(geom, function(poly) {
      lapply(poly, round, digits = digits)
    }))
  } else if (inherits(geom, "GEOMETRYCOLLECTION")) {
    st_geometrycollection(lapply(geom, round_geom, digits = digits))
  } else {
    warning(paste("Unknown geometry type:", class(geom)[1]))
    geom
  }
}

# Accepts either a geometry list (sfc, as passed from feature_to_geojson in mapbox_map_common.R) or a single
# geometry (sfg). Note that lapply over an sfg would decompose it into its ring matrices.
round_and_simplify_geom <- function (geom, digits = 2) {
  if (inherits(geom, "sfg")) {
    return(round_geom(geom, digits = digits))
  }
  rounded_geoms <- lapply(geom, round_geom, digits = digits)
  # TODO: If we really want to simplify, should really use https://github.com/ateucher/rmapshaper but
  # this will work better in GeoJSON so let's do it later
  # simple  <- rounded_geoms_sf %>% st_simplify(preserveTopology = TRUE, dTolerance = 10^(-digits) / 2)
  # https://gis.stackexchange.com/questions/329110/removing-empty-polygon-from-sf-object-in-r
  # %>% dplyr::filter(!st_is_empty(.))
  st_sfc(rounded_geoms, crs = st_crs(geom))
}

round_and_simplify_sf <- function (sf_data, digits) {
  st_geometry(sf_data) <- round_and_simplify_geom(st_geometry(sf_data), digits = digits)
  sf_data
}

mx_read_simplify <- function (filename, digits = 2) {
  st_data <- st_read(filename, quiet=TRUE);
  dropped <- st_zm(st_data, drop = T, what = "ZM")
  trans <- lat_lon(dropped);
  rounded <- round_and_simplify_sf(trans, digits);
}

mx_read <- function (filename) {
  st_data <- st_read(filename, quiet=TRUE);
  dropped <- st_zm(st_data, drop = T, what = "ZM")
  return(lat_lon(dropped));
}

# Read a CSV file fast with the proper encoding - note that read.csv is generally faulty. Any further arguments are
# passed to data.table::fread, e.g. colClasses = "character" to read every column as text
timedFread <- function (toread, ...) {
  start <- Sys.time()
  frame <- data.table::fread(toread, encoding = "UTF-8", ...)
  end <- Sys.time()
  message("Read ", nrow(frame), " rows from ", toread, " in ", round((end - start), digits = 3), "s")
  # Otherwise traditional R indexing notation fails
  as.data.frame(frame)
}

# Write CSV quoting fields only where required (containing separator, quote or newline) as specified in
# https://www.ietf.org/rfc/rfc4180.txt - NA is written as an empty field
write_csv_correctly <- function (x, towrite) {
  data.table::fwrite(x, towrite, quote = "auto", qmethod = "double", eol = "\r\n")
}

# Read every column of a CSV file as text, its blanks as "", by readr, which undoes the doubling of the quotes within a field, so
# that its rows may be written back just as they were - data.table's fread, and so timedFread, keeps the doubled quotes, which each
# pass through timedWrite would double again. Any further arguments are passed to readr::read_csv, e.g. trim_ws = FALSE
timedReadText <- function (toread, ...) {
  start <- Sys.time()
  frame <- as.data.frame(readr::read_csv(toread, col_types = readr::cols(.default = "c"), na = character(), progress = FALSE, ...))
  message("Read ", nrow(frame), " rows from ", toread, " in ", round(Sys.time() - start, digits = 3), "s")
  frame
}

timedWrite <- function (x, towrite) {
  start <- Sys.time()
  write_csv_correctly(x, towrite)
  end <- Sys.time()
  message("Written ", nrow(x), " rows to ", towrite, " in ", round((end - start), digits = 3), "s")
}

#' Merge Multiple Named Lists
#'
#' Combines multiple named lists by merging values with the same keys.
#' Uses base R's \code{modifyList} recursively to merge all lists provided as arguments.
#' If a key exists in more than one list, values from later lists override earlier ones.
#'
#' @param ... Named lists to merge.
#' @return A single named list containing merged values from all input lists.
#'
#' @examples
#' lst1 <- list(a = 1, b = 2)
#' lst2 <- list(b = 3, c = 4)
#' merge_lists(lst1, lst2)
#' # Returns: list(a = 1, b = 3, c = 4)
merge_lists <- function(...) {
  Reduce(modifyList, list(...))
}

#' Convert Data Frame to List of Lists
#'
#' Converts a data frame into a list where each row becomes a named list.
#'
#' @param df A data frame to convert
#' @return A list of lists, where each element corresponds to a row from the data frame
#'
#' @examples
#' df <- data.frame(a = 1:3, b = letters[1:3])
#' df_to_list(df)
#' # [[1]]
#' # [[1]]$a
#' # [1] 1
#' # [[1]]$b
#' # [1] "a"
#'
# See https://claude.ai/share/079eb2f7-6a58-48be-9675-51174a96a9f1 for weird inner loop implementation
df_to_list <- function(df) {
  lapply(seq_len(nrow(df)), function(i) {
    row <- df[i, , drop = FALSE]
    setNames(lapply(row, `[[`, 1), names(row))
  })
}

#' Find Elements in a List by Field Value
#'
#' Searches a list of named lists or data frames for elements where the specified field matches the given value.
#' Returns a list of all matching elements.
#'
#' @param list A list of named lists or data frames to search.
#' @param field Character. The name of the field to match.
#' @param value The value to match against the specified field.
#' @return The first matching record or NULL if one is not found
#'
find_in_list = function (list, field, value) {
  matches <- Filter(function(element) !is.null(element[[field]]) && element[[field]] == value, list)
  if (length(matches) > 0) matches[[1]] else NULL
}

# Cribbed from https://kevinushey.github.io/blog/2018/02/21/string-encoding-and-r/
write_utf8 <- function(text, f) {
  # step 1: ensure our text is utf8 encoded
  utf8 <- enc2utf8(text)

  # step 2: create a connection with 'native' encoding
  # this signals to R that translation before writing
  # to the connection should be skipped
  con <- file(f, open = "w+", encoding = "native.enc")

  # step 3: write to the connection with 'useBytes = TRUE',
  # telling R to skip translation to the native encoding
  writeLines(utf8, con = con, useBytes = TRUE)

  # close our connection
  close(con)
}

write_json <- function (data, filename) {
  jsonData = jsonlite::toJSON(data, auto_unbox = TRUE, pretty = TRUE)

  write_utf8(jsonData, filename)
}

# Helpful utility to template an arbitrary list of string arguments and then dump them to the console with a terminating newline
wg <- function (...) {
  args <- list(...)
  line <- paste(sapply(args, str_glue, .envir = parent.frame()), collapse = "")

  # Output the result using writeLines
  message(line)
}

#' Execute a JavaScript file using Node.js
#'
#' Looks for the Node.js executable in the directory specified by the
#' environment variable R_NODE_PATH. If not found, assumes "node" is
#' available on the system PATH.
#'
#' @param js_file String. Path to the JavaScript file to execute.
#' @param args Character vector. Additional arguments to pass to the script (optional).
#' @param ... Further arguments passed to system2().
#' @return Integer exit status of the node process.
run_js <- function(js_file, args = character(), ...) {
  node_dir <- Sys.getenv("R_NODE_PATH", unset = "")

  # If R_NODE_PATH is set, construct full path to node
  if (nzchar(node_dir)) {
    node_path <- file.path(node_dir, "node")
  } else {
    node_path <- "node" # assume system path
  }

  if (!file.exists(js_file)) {
    stop("JavaScript file not found: ", js_file)
  }

  status <- system2(node_path, args = c(js_file, args), ...)
  if (status == 127) {
    stop("Unable to complete build - node.js is not installed. Please install from https://nodejs.org/en/download")
  } else if (status != 0) {
    stop(sprintf("Build failed with exit status %d.", status))
  }
  return(status)
}

# The id by which the site knows a taxon of a checklist which didn't reach its ultimate list - its iNaturalist id, or
# where its list gives none, that which scripts/prepare_set_aside_taxa.R assigned it by its name, if the project names
# that assignment as setAsideAssigned in bioreportr-prep.yaml and it has been made, or else "name:" and its name - see
# scripts/prepare_curation_history.R and scripts/prepare_excluded_taxa.R
set_aside_id <- function (link_taxon_id, taxon_name) {
  id <- as.character(link_taxon_id)
  missing <- is.na(id) | id == "" | id == "NA"
  assigned_file <- if (exists("config") && !is.null(config$setAsideAssigned)) file.path("tabular_data", config$setAsideAssigned) else ""
  if (any(missing) && file.exists(assigned_file)) {
    assigned <- data.table::fread(assigned_file, colClasses = "character")
    found <- assigned$iNaturalistTaxonId[match(taxon_name, assigned$scientificName)]
    id <- ifelse(missing & !is.na(found) & found != "", found, id)
    missing <- is.na(id) | id == "" | id == "NA"
  }
  ifelse(missing, paste0("name:", taxon_name), id)
}

# The working list of the project's workflow, in the format shared between the projects - see scripts/review_key.R - with the
# decision on every name reported, if the project names one as commonWorkingList in bioreportr-prep.yaml, a path from the
# project's root, or else NULL. Each script of the site takes from it which taxa are on the checklist, excluded or under review
common_working_list <- function () {
  if (is.null(config$commonWorkingList)) {
    return(NULL)
  }
  timedReadText(config$commonWorkingList)
}

# The rows of the ultimate list which the common working list sends to the checklist, leaving out any taxon whose decision has
# since changed - all of them, if the project has no such list
checklist_rows <- function (rows) {
  common <- common_working_list()
  if (is.null(common)) {
    return(rows)
  }
  names <- rows[[project$curation$nameColumn]]
  unknown <- setdiff(names, common$scientificName)
  if (length(unknown)) {
    stop("Taxa of the ultimate list are not in ", config$commonWorkingList, " - run workflow/run_workflow.R: ", paste(unknown, collapse = ", "))
  }
  rows[names %in% common$scientificName[common$goes_to == "checklist"], ]
}

# The names of the taxa which belong on the checklist but which the ultimate list lacks, having been built from an earlier
# state of the working list. They are restored to the checklist by scripts/prepare_set_aside.R, until the ultimate list is
# built again. They are those which the common working list sends to the checklist, or in a project without one, those which
# its working list carries there by its own rules - reviewed and annotated "complete", and flagged neither doubtful,
# persisting or waif, nor planted, as checklist-catalogue-alignment-workflow's ultimize_list applies them. By their names on
# the working list, the files those of config, read by scripts/project.R
working_list_restored <- function () {
  if (is.null(config$workingList) || is.null(config$list)) {
    return(character())
  }
  name <- project$curation$nameColumn
  listed <- timedFread(file.path("tabular_data", config$list))
  common <- common_working_list()
  if (!is.null(common)) {
    return(setdiff(common$scientificName[common$goes_to == "checklist"], listed[[name]]))
  }
  working <- timedFread(file.path("tabular_data", config$workingList))
  blank_or_no <- function (flag) is.na(flag) | trimws(flag) %in% c("", "no")
  carried <- working$review_status == "complete" & working$annotation_status == "complete" &
    blank_or_no(working$is_doubtful) & blank_or_no(working$is_persisting_or_waif) & blank_or_no(working$is_planted) &
    !is.na(working[[name]]) & working[[name]] != ""
  setdiff(working[[name]][carried], listed[[name]])
}

# The summary of the project's taxa, each under the name which its own checklist gives it, by which its lists, records and keys are
# joined to it. Once scripts/assign_accepted_names.R has run, the file has each under the name accepted by all the
# projects, as the site shows it, and that of the checklist as checklistName: here the two are exchanged, the accepted name
# becoming acceptedName, in the same place, until write_summary puts them back. So the scripts which prepare the summary may be
# run again in any order
read_summary <- function (file = project$summaryFile, ...) {
  summary <- timedFread(file, ...)
  if ("checklistName" %in% names(summary)) {
    accepted <- summary$scientificName
    own <- !is.na(summary$checklistName) & summary$checklistName != ""
    summary$scientificName <- ifelse(own, summary$checklistName, accepted)
    names(summary)[names(summary) == "checklistName"] <- "acceptedName"
    summary$acceptedName <- ifelse(own, accepted, "")
  }
  summary
}

# ── Common names ────────────────────────────────────────────
# The words of common names which keep a capital, being named after a person, a people or a place. All others are in lower case
proper_words <- str_split_1(str_squish("
  Aaron's Alaska Alaskan Aleutian Algerian Alison Allegheny American Amur Anderson's Arctic Armenian Asian Asiatic Atlantic Atlas Aucher Austrian
  Balkan Baltic Barclay's Berchtold's Bering Bermuda Bethlehem Bicknell's Bieberstein's Bigelow's Bohemian Boissier's Bolander's Brandegee's
  Braun's Brazilian Brewer's Broussa Brussels Bukhara Burkwood Buxbaum's Calder's California Callery Canada Canadian Canterbury Carolina Cascade
  Caucasian Chamisso's Chilean Chinese Christmas Chusan Collins' Cologne Columbia Columbian Conte's Cooley's Coville's Cretan Cusick's Dabeoc's
  Dalmatian Darwin's Daurian David's Davidson's Deptford Dewey's Diego Diels' Dixon's Douglas Douglas' Douglas's Druce's Drummond's Dudley's Dutch
  Eaton's Eau Elmer's Engelmann Engelmann's England English Eschscholtz's Eurasian European Forbes' Formosan Fowler's Franchet's Francisco French Fries'
  Gairdner's Garry German Geyer's Gmelin's Gray's Greek Greene's Hall's Harford's Hasse's Heldreich's Heller's Henderson's Hidcote Himalayan Hind's
  Hitchcock's Hjelmqvist's Hooker's Hornemann's Howell's Hupeh Iceland Idaho India Indian Irish Italian Ithuriel's Jacob's Japanese Jenny Jersey Jerusalem
  Joe John's Johnny Juba's Kellogg's Kentucky Kincaid's Klamath Korean Kotschy's Labrador Lamarck's Lapland Lemmon's Lenten Lewis Lewis' Leyland Liddon's
  Lindley's Lizzie Lobb's London Londonprides Lucie Luzon Lyall's Lyngbye's Mackenzie Macloskie's Macoun's Macrae's Madonna Maire's Maltese Mary Maximilian Mediterranean
  Meghalaya Menzies' Mexican Modoc Montpellier Moroccan Morrow's Muehlenberg's Naples Nelson's Nevada Nootka Norway Norwegian Nuttall's Oregon Oriental
  Ozette Pacific Paris Parnassus Parry's Patterson's Pennsylvania Pennsylvanian Persian Peru Peruvian Philadelphia Piper's Porsild's Portuguese Powell's
  Presl's Puget Purpus' Pursh's Pye Pyrenean Queensland Reeve's Reyes Richardson's Robbins' Robert Roberts Roemer's Ross's Russian San Sandberg's
  Scandinavian Scotch Scots Scouler's Scribner's Serbian Sharon Shasta Shuswap Siberian Siebold's Sierra Siskiyou Sitka Small's Smith's Solomon's Spanish St
  St. Stebbins' Stern's Suksdorf's Susan Susans Swedish Tahoe Taiwan Tatarian Texas Thunberg's Tiling's Tolmie's Torrey's Tracy's Turczaninow's Turkey
  Turkish Tyrol Utah Valais Vancouver Vasey's Veitch's Venus Venus' Venus's Victoria's Virginia Wahlenberg's Wales Wallace's Washington Waterer's Welsh Wheeler's
  William Wolf's Woods' Yellowstone York Yorkshire Zealand Éloy"), " ")
# Those which do so only beside another
proper_phrases <- c("Canary Islands", "Cape myrtle", "eupolypods I", "eupolypods II", "Great Basin", "Great Britain", "Lake Tahoe", "Le Conte's", "New England", "New World", "New York",
                    "New Zealand", "North America", "North American", "Northwest Territory", "Old World", "Pacific Northwest", "Point Reyes", "Puget Sound", "Rocky Mountain", "Rocky Mountains", "South African", "South American", "Vancouver Island")

# A common name in lower case, but for its proper names. That of a section or other part of a genus is left, since it is a scientific one
common_name_case <- function (name) {
  name <- str_squish(str_replace_all(name, "’", "'"))
  scientific <- str_detect(name, "(?i)\\b(sub)?(sect|gen|genus|section|series|clade)\\b|(?i)\\bsubg\\b")
  cased <- str_replace_all(name, "[^\\s;,()/–-]+", function (words) {
    at <- match(str_to_lower(words), str_to_lower(proper_words))
    ifelse(is.na(at), str_to_lower(words), proper_words[at])
  })
  for (phrase in proper_phrases) cased <- str_replace_all(cased, regex(paste0("\\b", phrase, "\\b"), ignore_case = TRUE), phrase)
  ifelse(scientific %in% TRUE, name, cased)
}

# The common name by which every project shows a taxon, by its id, from scripts/common_names.csv, or, for one not there, the name
# given, in the same case
shown_common_name <- function (id, name) {
  names <- readr::read_csv("scripts/common_names.csv", col_types = readr::cols(.default = "c"), progress = FALSE)
  shown <- names$commonName[match(as.character(id), names$id)]
  as.character(ifelse(is.na(shown), common_name_case(name), shown))
}

write_summary <- function (summary, file = project$summaryFile) {
  summary$commonName <- shown_common_name(summary$id, summary$commonName)
  if ("acceptedName" %in% names(summary)) {
    own <- summary$scientificName
    given <- !is.na(summary$acceptedName) & summary$acceptedName != ""
    summary$scientificName <- ifelse(given, summary$acceptedName, own)
    names(summary)[names(summary) == "acceptedName"] <- "checklistName"
    summary$checklistName <- ifelse(given, own, "")
  }
  timedWrite(summary, file)
}

# Replace the value of one field of each line of a CSV file as written, any quoted field being taken whole
set_field <- function (line, column, value) {
  pattern <- paste0("^((?:\"(?:[^\"]|\"\")*\"|[^,]*),){", column - 1, "}")
  prefix <- str_extract(line, pattern)
  rest <- substr(line, nchar(prefix) + 1, nchar(line))
  value <- ifelse(is.na(value), "", as.character(value))
  value <- ifelse(str_detect(value, "[\",]"), paste0("\"", str_replace_all(value, "\"", "\"\""), "\""), value)
  paste0(prefix, value, str_remove(rest, "^(?:\"(?:[^\"]|\"\")*\"|[^,]*)"))
}

# ── The memory of names ─────────────────────────────────────
# By the rules of notes/curatorial-rules.md no name is changed without the one before it being kept. A record has, in the fields of Darwin Core:
#   scientificName            the name now applied to it
#   previousIdentifications   every name applied to it before, the latest last, separated by " | "
#   verbatimIdentification    the name by which its source has it, never changed
name_separator <- " | "

# A list of names with another added, unless it is there already
add_name <- function (list, name) {
  list <- ifelse(is.na(list), "", list)
  there <- as.logical(mapply(function (all, one) one %in% all, str_split(list, fixed(name_separator)), name))
  as.character(ifelse(there | is.na(name) | name == "", list, ifelse(list == "", name, paste0(list, name_separator, name))))
}

# Whether each record goes by a name, or did before it was changed
identified_as <- function (records, name) {
  before <- if ("previousIdentifications" %in% names(records)) str_split(ifelse(is.na(records$previousIdentifications), "", records$previousIdentifications), fixed(name_separator)) else list()
  records$scientificName %in% name | vapply(before[seq_len(nrow(records))], function (all) any(all %in% name), logical(1))
}

# Change the name of the records of a file for that of `applied`, by the id of their taxon, keeping the name before it. Only the fields
# concerned are changed, so that the rest of each line is left as it was. `sources` is a function giving the name by which the source
# has each record, for a file without them
rename_records <- function (file, applied, sources = NULL) {
  records <- timedFread(file, colClasses = "character")
  lines <- readLines(file, encoding = "UTF-8")
  stopifnot("The records have fields of more than one line" = length(lines) == nrow(records) + 1)
  for (column in setdiff(c("verbatimIdentification", "previousIdentifications"), names(records))) {
    lines <- paste0(lines, ",", c(column, rep("", nrow(records))))
    records[[column]] <- ""
  }
  write_field <- function (column, at, value) if (length(at)) lines[at + 1] <<- set_field(lines[at + 1], which(names(records) == column), value)
  verbatim <- ifelse(is.na(records$verbatimIdentification), "", records$verbatimIdentification)
  if (any(verbatim == "") && !is.null(sources)) {
    found <- sources(records)
    at <- which(verbatim == "" & !is.na(found) & found != "")
    write_field("verbatimIdentification", at, found[at])
    verbatim[at] <- found[at]
  }
  now <- unname(applied[records$iNaturalistTaxonId])
  at <- which(!is.na(now) & now != records$scientificName)
  write_field("previousIdentifications", at, add_name(records$previousIdentifications[at], records$scientificName[at]))
  write_field("scientificName", at, now[at])
  con <- file(file, "wb")
  writeLines(lines, con, sep = "\r\n", useBytes = TRUE)
  close(con)
  # Read back, to be sure that nothing was lost
  after <- timedFread(file, colClasses = "character")
  stopifnot("A record was lost, or its fields moved" = nrow(after) == nrow(records) && identical(after$occurrenceID, records$occurrenceID) &&
              identical(after$iNaturalistTaxonId, records$iNaturalistTaxonId),
            "The name by which a source has a record was changed" = all(ifelse(is.na(after$verbatimIdentification), "", after$verbatimIdentification) == verbatim),
            "A record was renamed without its name before being kept" = all(identified_as(after[at, ], records$scientificName[at])))
  message("Renamed ", length(at), " records of ", file, ", each keeping its name before in previousIdentifications; ", sum(verbatim == ""),
          " have no name of their source")
}

# The species of a name - its first two words, or three for a hybrid written "Genus × epithet", or the whole formula of one between two species
species_of <- function (name) {
  stringr::str_extract(name, "^\\S+ (× )?\\S+( × .+)?")
}

# Every name under which a list knows its taxa - its verbatim names hold the synonyms under which the same plant is
# catalogued, separated by "; ", e.g. "Urtica dioica; Urtica gracilis"
names_of <- function (rows) {
  names <- unique(trimws(unlist(strsplit(as.character(c(rows[[project$curation$nameColumn]], rows$link_name, rows$verbatim_taxon_name)), ";"))))
  names[!is.na(names) & names != ""]
}

# The records fetched since the project's catalogues were made, new or identified anew, which workflow/scripts/sort_fetched_records.R writes to the
# file named as fetchedRecords in bioreportr-prep.yaml, or NULL in a project without one
fetched_records <- function () {
  if (is.null(config$fetchedRecords) || !file.exists(config$fetchedRecords)) NULL else
    timedReadText(config$fetchedRecords, trim_ws = FALSE)
}

# Whether each record is one of others - by its number on GBIF, or its occurrenceID
among_records <- function (records, others) {
  id <- function (x) ifelse(is.na(x) | x == "", NA, as.character(x))
  (id(records$gbifID) %in% setdiff(id(others$gbifID), NA)) | (id(records$occurrenceID) %in% setdiff(id(others$occurrenceID), NA))
}

# The penultimate catalogue with those records, all as text, each in place of the catalogue's own copy of it
with_fetched_records <- function (catalogue) {
  fetched <- fetched_records()
  if (is.null(fetched)) {
    return(catalogue)
  }
  fetched[] <- lapply(fetched, function (value) ifelse(value == "", NA, value))
  kept <- catalogue[!among_records(catalogue, fetched), ]
  kept[] <- lapply(kept, as.character)
  dplyr::bind_rows(kept, fetched)
}

# The names of the penultimate catalogue which never reached the working list, each described by its records. The names of
# the working list, and their species, are those under which the catalogue may name the same plant more or less finely - e.g.
# the catalogue's "Quercus garryana" is the list's "Quercus garryana var. garryana" - and known_ids those of any taxon already known
unlisted_names <- function (catalogue, workingList, rawList, known_ids) {
  working_names <- names_of(workingList)
  listed_species <- unique(species_of(working_names))
  listed <- unique(c(working_names, names_of(rawList)))
  catalogue %>%
    filter(!is.na(linkName) & linkName != "" & taxonRank %in% c("species", "subspecies", "variety", "hybrid", "form")) %>%
    filter(!(linkName %in% listed) & !(originalLinkName %in% listed) & !(species_of(linkName) %in% listed_species) &
             !(as.character(linkTaxonID) %in% known_ids)) %>%
    mutate(date = substr(as.character(eventDate), 1, 10), date = ifelse(is.na(date) | date == "", NA, date)) %>%
    group_by(scientificName = linkName) %>%
    summarise(
      id = as.character(first(na.omit(linkTaxonID))),
      commonName = first(na.omit(commonName[commonName != ""])),
      family = first(na.omit(family[family != ""])),
      n_records = n(),
      n_research_grade = sum(quality_grade == "research", na.rm = TRUE),
      n_specimens = sum(basisOfRecord %in% c("PreservedSpecimen", "PRESERVED_SPECIMEN")),
      n_need_id = sum(quality_grade %in% c("needs_id", "casual")),
      first_record_date = suppressWarnings(min(date, na.rm = TRUE)),
      last_record_date = suppressWarnings(max(date, na.rm = TRUE)),
      .groups = "drop"
    ) %>%
    filter(!is.na(id)) %>%
    mutate(first_record_date = ifelse(is.infinite(first_record_date), NA, first_record_date),
           last_record_date = ifelse(is.infinite(last_record_date), NA, last_record_date))
}

# The probability that a taxon is extirpated, from the years of its records, by Solow's (1993) method, as the site
# computes it for a population - see bioreportr.solowBayesFactor in static/bioreportr/js/solow.js - over the period from
# baseline_year to analysis_year, those of the earliest and latest dated records of the catalogue. It reproduces the
# solow_EP of checklist-catalogue-alignment-workflow's ultimate list. Used by scripts/apply_record_annotations.R and
# scripts/assign_reporting_status.R
solow_ep <- function (years, baseline_year, analysis_year) {
  years <- sort(years)
  T <- analysis_year - baseline_year
  n <- length(years)
  tn <- years[n] - baseline_year
  B <- if (n == 0 || tn <= 0) {
    0
  } else if (n == 1) {
    # The limit of the general factor below as n tends to 1, unbounded as the last record approaches the end of the
    # period - a record in the analysis year itself, or after it, is the strongest evidence that the taxon persists
    ln_ratio <- log(T / tn)
    if (ln_ratio <= 0) Inf else 1 / ln_ratio
  } else {
    denominator <- (T / tn) ^ (n - 1) - 1
    if (denominator <= 0) Inf else (n - 1) / denominator
  }
  pp <- if (is.infinite(B)) 1 else B / (1 + B)
  1 - pp
}
