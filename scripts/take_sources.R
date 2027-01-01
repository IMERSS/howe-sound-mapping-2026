# Write one Darwin Core file for each source of a project's plant records, into the one folder from which all are pooled. A project's own
# workflow/scripts/write_one_DwC_file_per_source.R sources this, takes each of its sources, and then writes them all:
#
#   take(source, x, from)    the records x of a source, in the terms of Darwin Core, made from the files from
#   take_inaturalist()       iNaturalist, from the latest download of scripts/fetch_inaturalist.R
#   take_gbif()              GBIF, from the latest of scripts/fetch_gbif.R, each record under the source which holds it
#   write_sources()          their files, once all are taken
#
# Output: workflow/records/digitized/DarwinCore/<source>_DwC.csv   one file for each source
#         workflow/records/digitized/DarwinCore_sources.csv        what each was made from, and the rows read, left out and written
#         workflow/records/digitized/duplicate_records.csv         every record eliminated as a repeat of another, and the record it repeats
#         workflow/records/digitized/possible_duplicates.csv       records which may repeat another, but are kept
#         workflow/records/digitized/records_left_out.csv          every record left out for any other reason, and why
#         workflow/keys/names_to_review.csv, workflow/keys/summary_names_to_check.csv
#
# Rules:
# - One source, one file. A record which several sources have is eliminated as redundant from all but one of them, by deduplicate_records.R
#   and the order of precedence in keys/source_precedence.csv. It stays in the catalogue, once. A source without a row there is a list or survey,
#   never taken for a repeat.
# - Every source counts in its own right. A species list is a source like the rest, and each of its entries a record.
# - Every group which a source reports is kept. The vascular plants are those whose phylum is Tracheophyta.
# - Only Darwin Core terms, with valid values. Each file has only the terms which its source fills, in one order throughout.
# - scientificName is the current name of a vascular plant, by the taxon key and the curated summary, without its authority, which is in
#   scientificNameAuthorship. The name exactly as the source has it is in verbatimIdentification, and 'sp.' and 'cf.' are in
#   identificationQualifier.
# - A name misspelled in a source is corrected by records/digitized/source_name_corrections.csv, before the key. Differences of
#   format alone, e.g. x for ×, var for var., are evened out in the sources and the key alike.
# - A name on the summary is current, whatever the key says of it. The key is looked to only for the names which are not.
# - taxonID is the iNaturalist ID of the name: that of the summary, or for a name not in it, that which taxonomy.assignr finds for the
#   very same name. The package comes after the key, offline, and changes no name: see inaturalist_taxonomy.R. What it makes of the
#   names which the key and summary do not have is given for them in keys/names_to_review.csv, and the names of the summary which it questions are
#   in keys/summary_names_to_check.csv.
# - The curator's decisions on what one source meant by a name, in keys/source_name_decisions.csv, come before the key. A record
#   whose name either marks DELETE is kept under the name reported, with the reason in identificationRemarks.
# - An infrataxon known to neither is given the current name of its species, and is listed in keys/names_to_review.csv.
# - A species of which the summary has more than one infrataxon is held at the species where its source gives no infrataxon.
# - Dates are only as precise as the source's. A survey dated by its year stays so.
# - Entries of a list the same in every field are written once, with the numbers of the others in otherCatalogNumbers.
#
# The project's taxon keys, and what it fetches, are in its scripts/project.R. Source this from workflow/scripts.
# This script is shared between the projects by copyFrameworkOut.sh

source("../../scripts/source_files.R")
source("../../scripts/deduplicate_records.R")
source("../../scripts/inaturalist_taxonomy.R")
source("../../scripts/gbif_records.R")
source("../../scripts/sort_fetched.R")
# The settings are named by paths from the project's root
source.settings <- local({ here <- setwd("../.."); on.exit(setwd(here)); source("scripts/project.R", local = TRUE); project[c("gbif", "inaturalist", "consolidation")] })
sources.file <- "../../scripts/gbif_sources.csv"

# The project's taxon keys, in order, the first to have a name deciding it. Names which the reviewers have given to another in the review list come
# from their answers, if the project names these among its keys
taxon.key <- bind_rows(lapply(source.settings$consolidation$taxonKeys, function(file) {
  path <- file.path("../keys", file)
  if (file != "review_sheet_answered.csv") return(read_text_table(path) %>% select(any_of(c("Taxon", "Matched.Taxon", "Critical.Note"))))
  if (file.exists(path)) read_text_table(path) %>% filter(answer == "rename") %>% transmute(Taxon = name, Matched.Taxon = answerNewName, Critical.Note = "", answered = TRUE)
}))
taxon.key$Critical.Note <- blank(taxon.key$Critical.Note)
renamed.to <- if (is.null(taxon.key$answered)) character() else taxon.key$Matched.Taxon[taxon.key$answered %in% TRUE]

key.names <- tidy_name(taxon.key$Taxon)
key.row <- function(x) coalesce(match(x, taxon.key$Taxon), match(tidy_name(x), key.names))

# Names misspelled in the transcription of a source
spellings <- read_text_table("../records/digitized/source_name_corrections.csv")
corrected_names <- function(from, name) {
  for (i in which(spellings$source == from)) {
    misspelled <- paste0("^", spellings$misspelled[i], "(?![a-zë-])")
    hit <- str_detect(tidy_name(name), misspelled)
    name[hit] <- str_replace(tidy_name(name[hit]), misspelled, spellings$corrected[i])
  }
  name
}
summary. <- read_text_table("../summaries/Tracheophyta_summary.csv")
plain <- function(x) str_replace(str_replace_all(x, " (ssp|subsp|var|f)\\. ", " "), "^(\\S+) × (\\S+)$", "\\1 \\2")
infrataxa <- word(summary.$Taxon[str_detect(summary.$Taxon, " (ssp|var)\\. ")], 1, 2)
several.infrataxa <- unique(infrataxa[duplicated(infrataxa)])
to.review <- list()

# Names which the key excludes, and to which it may swap others: their records are given the name, and the reason that it is excluded
excluded <- taxon.key$Taxon[taxon.key$Matched.Taxon == "" & str_detect(taxon.key$Critical.Note, "^DELETE")]

source.decisions <- read_text_table("../keys/source_name_decisions.csv")

rank_of_name <- function(name) parse_names(name)$rank

# The ID by which iNaturalist has each taxon of the summary now, or NA where taxa share one. Some of the summary's are those of another taxon, or
# of one which iNaturalist has replaced. They are found once, when first needed
summary.IDs <- NULL
find_summary_IDs <- function() {
  corrections <- read_text_table("../../scripts/taxon_id_corrections.csv")
  ID <- coalesce(corrections$correctId[match(paste(summary.$Taxon, summary.$ID), paste(corrections$name, corrections$id))], summary.$ID)
  own <- inaturalist_taxa(summary.$Taxon, parse_names(summary.$Taxon)$rank)
  ID <- ifelse(own$method %in% names(how)[how %in% c("the same name", "a synonym, by the Catalogue of Life")] & !is.na(own$id), own$id, ID)
  ifelse(ID %in% c("", ID[duplicated(ID)]), NA, ID)
}

# The current name of each vascular plant: name is as parsed, verbatim as reported
current_names <- function(from, name, verbatim) {
  # An abbreviated name, e.g. of a checklist, may be in the key, but one which the source lists under two genera is not to be resolved by it
  ambiguous <- str_detect(verbatim, "^[A-Z]\\. ") & verbatim %in% verbatim[!duplicated(paste(verbatim, name)) & duplicated(verbatim)]
  in_summary <- function(x) as.character(ifelse(x %in% summary.$Taxon, x, NA))
  by_key <- function(x) {
    to <- taxon.key$Matched.Taxon[key.row(x)]
    as.character(ifelse(to %in% c(summary.$Taxon, excluded, renamed.to), to, NA))
  }
  resolve <- function(x) coalesce(in_summary(x), summary.$Taxon[match(plain(x), plain(summary.$Taxon))], by_key(x))
  undivided <- function(x, found) str_count(x, " ") == 1 & x %in% several.infrataxa & (is.na(found) | word(found, 1, 2) == x)

  current <- coalesce(resolve(name), as.character(ifelse(ambiguous, NA, coalesce(by_key(verbatim), in_summary(verbatim)))))
  held <- undivided(name, current)

  # An infrataxon known to neither: its species
  species <- ifelse(str_detect(name, "^[A-Z][a-zë-]+ [a-zë-]+ (?!×)"), word(name, 1, 2), NA)
  bySpecies <- is.na(current) & !is.na(species)
  asSpecies <- resolve(species)
  bySpecies <- bySpecies & (!is.na(asSpecies) | species %in% several.infrataxa)
  # never another infrataxon of the same species
  current[bySpecies] <- ifelse(is.na(asSpecies) | word(asSpecies, 1, 2) == species, species, asSpecies)[bySpecies]
  current[held] <- NA

  decision <- source.decisions[source.decisions$source == from, ]
  decided <- match(name, decision$Taxon)
  current[!is.na(decided)] <- na_if(decision$Matched.Taxon[decided[!is.na(decided)]], "")
  held <- held & is.na(decided)

  key.note <- function(x) taxon.key$Critical.Note[key.row(x)]
  note <- coalesce(as.character(ifelse(current %in% excluded, key.note(current), NA)), key.note(verbatim), key.note(name), key.note(paste(name, "sp.")), "")
  note <- ifelse((is.na(current) | current %in% excluded) & str_detect(note, "^DELETE"), paste("taxon key:", str_remove(note, "^DELETE:\\s*")), "")
  source.note <- decision$Critical.Note[decided]
  note <- ifelse(is.na(decided) | blank(source.note) == "", note, paste("curator's decision for this source:", str_remove(source.note, "^DELETE:\\s*")))

  # A name which neither has, by which iNaturalist now calls a taxon of the summary, as its ID shows: that taxon. Its records are kept
  # when iNaturalist renames it. The IDs of the summary which iNaturalist has since replaced are corrected by ../../scripts/taxon_id_corrections.csv
  unknown <- which(is.na(current) & !held & is.na(decided) & note == "" & str_detect(name, " "))
  if (length(unknown) > 0) {
    if (is.null(summary.IDs)) summary.IDs <<- find_summary_IDs()
    ID <- summary.IDs
    asked <- unique(name[unknown])
    taxa <- inaturalist_taxa(asked, parse_names(asked)$rank)
    current[unknown] <- summary.$Taxon[match(ifelse(taxa$exact, taxa$id, "none"), ID)][match(name[unknown], asked)]
  }

  open <- is.na(current) & !held & note == "" & str_detect(name, " ")
  review <- open | (bySpecies & is.na(decided))
  if (any(review)) to.review[[from]] <<- data.frame(source = from, name, verbatim, writtenAs = coalesce(current, name),
    outcome = ifelse(open, "not known to the key or summary: left as reported", "infrataxon not known: given its species"))[review, ]

  # 'sp.' and 'cf.' of the summary's own names go with the qualifiers
  found <- coalesce(current, name)
  row <- match(found, summary.$Taxon)
  now <- str_squish(str_remove(found, " sp\\.$| cf\\.?(?= )"))
  qualifier <- ifelse(str_detect(found, " cf\\.? "), paste("cf.", word(found, -1)), ifelse(str_detect(found, " sp\\.$"), "sp.", ""))
  data.frame(name = now, changed = now != name, qualifier, note, row)
}

# Divide a name as reported into the plain name, what qualifies it, its epithets and its rank
parse_names <- function(reported) {
  name <- tidy_name(reported)
  words <- str_match(name, "^((?:× )?\\S+)\\s+(.*)$")  # the genus, which may be a hybrid one
  name <- ifelse(is.na(words[, 3]) | str_detect(name, " / "), name, paste(words[, 2], str_to_lower(words[, 3])))
  qualifier <- rep("", length(name))
  take <- function(pattern, label = NULL) {
    hit <- str_detect(name, pattern)
    found <- if (is.null(label)) str_squish(str_extract(name[hit], pattern)) else label
    qualifier[hit] <<- found
    name[hit] <<- str_squish(str_remove(name[hit], pattern))
  }
  cf <- str_detect(name, "\\scf\\.?\\s")
  qualifier[cf] <- paste("cf.", str_match(name[cf], "\\scf\\.?\\s+(.*)$")[, 2])
  name[cf] <- str_replace(name[cf], "\\scf\\.?\\s+", " ")
  complex <- str_detect(name, " complex$")
  name[complex] <- str_remove(name[complex], " complex$")
  take("\\s\\(\\?\\)$", "?"); take("\\s\\([^)]*\\)$"); take("\\ssens\\. lat\\.$", "s.l."); take("\\svars\\.$"); take("\\sagg\\.$"); take("\\sgp$"); take("\\sspp?\\.?$")
  unknown <- str_detect(name, "^Unknown")
  name[unknown] <- "Plantae"
  # A variety of the same name as its subspecies adds nothing to it, e.g. Festuca rubra ssp. pruinosa var. pruinosa
  name <- str_replace(name, "\\b(ssp|subsp)\\. (\\S+) var\\. \\2$", "\\1. \\2")
  part <- str_match(name, "^(×?\\s?[A-Z][a-zë-]+)(?:\\s+(×\\s)?([a-zë-]+))?(?:\\s+(?:(ssp|subsp|var|f)\\.\\s+)?([a-zë-]+))?(?:\\s+(ssp|subsp|var|f)\\.\\s+([a-zë-]+))?$")
  formula <- str_detect(name, "^\\S+ [^×]+ × ")
  part[is.na(part)] <- ""
  marker <- ifelse(part[, 7] != "", part[, 7], part[, 5])
  data.frame(name, qualifier, unknown, genus = ifelse(formula, word(name, 1), part[, 2]), specific = ifelse(formula, "", part[, 4]),
    infraspecific = ifelse(formula, "", ifelse(part[, 8] != "", part[, 8], part[, 6])),
    rank = case_when(unknown ~ "kingdom", formula | part[, 3] != "" ~ "hybrid", marker %in% c("ssp", "subsp") ~ "subspecies", marker == "var" ~ "variety",
                     marker == "f" ~ "form", part[, 6] != "" ~ "infraspecific name", part[, 4] != "" ~ "species", part[, 2] != "" ~ "genus", TRUE ~ ""))
}

# The records of each source, taken here, and written once all of them are, with the redundant out of them all
taken <- list()
# x holds the source's records, those of vascular plants first so that they keep their numbers; prefix numbers those without numbers of their own; read is
# the count before any were left out, and leftOut why these were; asideFor says of each record why it is to be left out, if it is; replaces names older files
# which this takes the place of. into is given for a download whose records are of many sources: the source of each
take <- function(source, x, from, read = nrow(x), prefix = NULL, leftOut = "", replaces = "", asideFor = rep("", nrow(x)), into = NULL) {
  force(read); force(asideFor)
  x[] <- lapply(x, blank)
  if (!is.null(prefix)) x$catalogNumber <- paste0(prefix, seq_len(nrow(x)))
  for (f in setdiff(c(source_terms, "verbatimScientificName"), names(x))) x[[f]] <- ""
  x$verbatimIdentification <- ifelse(x$verbatimIdentification != "", x$verbatimIdentification, ifelse(x$verbatimScientificName != "", x$verbatimScientificName, x$scientificName))
  taken[[source]] <<- list(x = x, from = from, read = read, prefix = prefix, leftOut = leftOut, replaces = replaces, asideFor = asideFor, routed = !is.null(into),
                           into = if (is.null(into)) rep(source, nrow(x)) else into)
}

# Set aside the records which a digitized file marks as left out, by its column leftOut, keeping what they were and why
left.out <- list()
counted <- function(source, x, number, name, date, place) {
  gone <- x$leftOut != ""
  if (any(gone)) left.out[[source]] <<- data.frame(source, record = x[[number]], name = x[[name]], eventDate = x[[date]], recordedBy = "", locality = x[[place]], reason = x$leftOut)[gone, ]
  x[!gone, ]
}
reasons <- function(source) if (is.null(left.out[[source]])) "" else { n <- sort(table(left.out[[source]]$reason), decreasing = TRUE); paste(n, names(n), collapse = "; ") }

# ---- What is fetched ----

date_of <- function(file) str_replace_all(str_extract(file, "\\d{4}_\\d{2}_\\d{2}"), "_", "-")
# The latest download of each, and that before it, if there is one. formerly is the name of those from before scripts/fetch_inaturalist.R
downloads_of <- function(file, formerly = NULL) {
  files <- list.files(big.dir, paste0("^(", paste(c(formerly, file), collapse = "|"), ")_\\d{4}_\\d{2}_\\d{2}.*\\.csv$"), full.names = TRUE)
  tail(files[order(date_of(files))], 2)
}
from_root <- function(file) str_remove(file, "^(\\.\\./)+")

read_inaturalist <- function(file) {
  x <- as.data.frame(data.table::fread(file, colClasses = "character", na.strings = NULL, showProgress = FALSE))
  x[] <- lapply(x, blank)
  x %>% filter(phylum == "Tracheophyta")
}
inaturalist.downloads <- character()
# Every observation is kept, and marked for what it is: one which iNaturalist has as captive is cultivated, and one without a date is undated
take_inaturalist <- function(formerly = NULL, replaces = "") {
  inaturalist.downloads <<- downloads_of(source.settings$inaturalist$file, formerly)
  download <- tail(inaturalist.downloads, 1)
  all <- read_inaturalist(download)
  # An obscured observation has its true position, where the export gives it. One without keeps a position which iNaturalist has moved by some
  # kilometres, so its accuracy says nothing of it. The website doesn't map these
  true.position <- all$private_latitude != ""
  inat <- all %>% mutate(moved = tolower(coordinates_obscured) == "true" & !true.position, latitude = ifelse(true.position, private_latitude, latitude),
                         longitude = ifelse(true.position, private_longitude, longitude), positional_accuracy = ifelse(moved, "", positional_accuracy)) %>%
    distinct(id, .keep_all = TRUE) %>% filter(scientific_name != "") %>% transmute(
    scientificName = scientific_name, vernacularName = common_name, class, order, family, genus, taxonRank = recode(taxon_rank, genushybrid = "hybrid"), datasetName = "iNaturalist",
    # Identified as iNaturalist itself publishes its observations: the address is the occurrenceID, and the number the catalogNumber
    institutionCode = "iNaturalist", occurrenceID = paste0("https://www.inaturalist.org/observations/", id), catalogNumber = id,
    recordedBy = ifelse(user_name == "", user_login, user_name), eventDate = str_sub(observed_on, 1, 10), basisOfRecord = "HumanObservation",
    decimalLatitude = latitude, decimalLongitude = longitude, geodeticDatum = ifelse(latitude == "", "", "WGS84"), coordinateUncertaintyInMeters = positional_accuracy,
    identificationVerificationStatus = quality_grade, degreeOfEstablishment = ifelse(tolower(captive) == "true", "cultivated", ""),
    informationWithheld = ifelse(moved, "true position, obscured on iNaturalist", ""), georeferenceRemarks = ifelse(moved, "position obscured by iNaturalist", ""))
  take("iNaturalist", inat, from_root(download), read = nrow(all), leftOut = if (nrow(inat) < nrow(all)) "repeated or unnamed observations" else "", replaces = replaces)
}

gbif.now <- NULL
read_gbif <- function(file) read_gbif_records(file, sources.file, source.settings$gbif$elsewhere)
# own is the source of a survey which GBIF has under numbers of its own, if there is one: its records there are given those of the project's copy
take_gbif <- function(own = NULL) {
  download <- tail(downloads_of(source.settings$gbif$file), 1)
  gbif.now <<- read_gbif(download)
  for (s in own) {
    at <- gbif.now$source == s & gbif.now$asideFor == ""
    gbif.now$occurrenceID[at] <<- survey_numbers(gbif.now[at, ], taken[[s]]$x)
  }
  # dateIdentified is only for sorting what was fetched
  take("GBIF", gbif.now[setdiff(names(gbif.now), c("source", "route", "asideFor", "dateIdentified"))], from_root(download), asideFor = gbif.now$asideFor, into = gbif.now$source)
}

# ---- Writing ----

# The records of a source without numbers of its own are numbered in the order of its rows, e.g. TURNER1998:56, and decisions are made on them
# by these numbers. So a list which comes back with its rows in another order is stopped here, before any number passes to another record
keeps_numbers <- function(x, path) {
  if (!file.exists(path)) return(invisible())
  had <- read.csv(path, colClasses = "character")
  if (is.null(had$catalogNumber)) return(invisible())
  had <- had[str_detect(had$catalogNumber, "^[A-Z0-9-]+:\\d+$"), ]
  at <- match(had$catalogNumber, x$catalogNumber)
  moved <- !is.na(at) & had$verbatimIdentification != x$verbatimIdentification[at] & had$verbatimIdentification %in% x$verbatimIdentification
  if (any(moved)) stop(basename(path), ": ", sum(moved), " numbers would pass to other records, e.g. ", had$catalogNumber[moved][1], ", of ", had$verbatimIdentification[moved][1],
                       ". Keep the rows of its source in their earlier order, with any new ones after them")
}

# Resolve the names of a source's records, and write its file
index <- list()
write_one <- function(source, x, from, read, prefix, leftOut, replaces, redundant, reinterpreted) {
  fill <- function(field, value) x[[field]] <<- ifelse(x[[field]] == "", value, x[[field]])
  if (all(x$phylum == "")) x$phylum <- "Tracheophyta"
  x$kingdom[x$phylum == "Tracheophyta"] <- "Plantae"
  fill("stateProvince", "British Columbia"); fill("country", "Canada"); fill("countryCode", "CA"); fill("occurrenceStatus", "present")

  # Names. Taxa above the genus are left as given, their rank known from the source
  names. <- parse_names(corrected_names(source, x$scientificName))
  x$scientificName <- names.$name
  x$identificationQualifier <- ifelse(x$identificationQualifier == "", names.$qualifier, x$identificationQualifier)
  below <- x$taxonRank %in% c("", "genus", "species", "subspecies", "variety", "form", "hybrid")
  x$genus <- ifelse(below & !names.$unknown, names.$genus, x$genus)
  x$specificEpithet <- ifelse(below, names.$specific, ""); x$infraspecificEpithet <- ifelse(below, names.$infraspecific, "")
  suprageneric <- below & x$taxonRank == "" & names.$rank == "genus" & str_detect(x$scientificName, "(aceae|idae|phyta|phyceae|ales)$|^(Annelida|Amphipoda|Collembola)$")
  x$taxonRank <- ifelse(x$taxonRank != "" | suprageneric, x$taxonRank, names.$rank)
  x$genus[suprageneric | names.$unknown] <- ""
  x$phylum[names.$unknown] <- ""

  vascular <- which(x$phylum == "Tracheophyta")
  now <- current_names(source, x$scientificName[vascular], x$verbatimIdentification[vascular])
  # The curator's reinterpretation of a name, by the key, is noted on the record
  for (i in seq_len(nrow(reinterpreted))) {
    at <- vascular[now$name == reinterpreted$to[i] & x$scientificName[vascular] == reinterpreted$from[i]]
    x$previousIdentifications[at] <- joined(x$previousIdentifications[at], rep(reinterpreted$from[i], length(at)), sep = " | ")
    x$identificationRemarks[at] <- joined(x$identificationRemarks[at], rep(reinterpreted$remark[i], length(at)))
  }
  x$scientificName[vascular] <- now$name
  x$identificationRemarks[vascular] <- joined(x$identificationRemarks[vascular], now$note)
  renamed <- vascular[now$changed]
  reparsed <- parse_names(x$scientificName[renamed])
  x$genus[renamed] <- reparsed$genus; x$specificEpithet[renamed] <- reparsed$specific; x$infraspecificEpithet[renamed] <- reparsed$infraspecific
  x$taxonRank[renamed] <- ifelse(str_detect(x$scientificName[renamed], " (complex|agg\\.)$"), "complex", reparsed$rank)
  x$identificationQualifier[vascular] <- ifelse(x$identificationQualifier[vascular] == "", now$qualifier, x$identificationQualifier[vascular])
  x$scientificNameAuthorship[renamed] <- ""  # that of the name reported
  known <- vascular[!is.na(now$row)]; row <- now$row[!is.na(now$row)]
  x$scientificNameAuthorship[known] <- ifelse(summary.$Subtaxon.Author[row] != "", summary.$Subtaxon.Author[row], summary.$Taxon.Author[row])
  x$taxonID[known] <- summary.$ID[row]
  x$class[known] <- summary.$Class[row]; x$order[known] <- summary.$Order[row]; x$family[known] <- summary.$Family[row]

  # The iNaturalist taxon of those which the summary does not have
  other <- vascular[is.na(now$row)]
  if (length(other) > 0) {
    taxa <- inaturalist_taxa(x$scientificName[other], x$taxonRank[other])
    other <- other[taxa$exact]
    x$taxonID[other] <- taxa$id[taxa$exact]
    # iNaturalist names an infrataxon without its rank, e.g. Polystichum imbricans imbricans
    mark <- recode(x$taxonRank[other], subspecies = "ssp.", variety = "var.", form = "f.", .default = "")
    bare <- mark != "" & !x$scientificName[other] %in% excluded & str_detect(x$scientificName[other], "^\\S+ [a-z-]+ [a-z-]+$")
    x$scientificName[other[bare]] <- paste(word(x$scientificName[other[bare]], 1, 2), mark[bare], word(x$scientificName[other[bare]], 3))
    groups <- inaturalist_groups(taxa$id[taxa$exact])
    for (g in names(groups)) x[[g]][other] <- ifelse(x[[g]][other] == "", groups[[g]], x[[g]][other])
  }

  # A name for several genera, or a whole group, is given as the phylum it belongs to
  several <- str_detect(x$scientificName, " / |^div\\. ")
  lichens <- x$scientificName == "div. lichens"
  x$kingdom[lichens] <- "Fungi"
  x$scientificName[several] <- ifelse(x$phylum[several] != "", x$phylum[several], x$kingdom[several])
  x$taxonRank[several] <- ifelse(x$phylum[several] != "", "phylum", "kingdom")
  for (f in c("genus", "specificEpithet", "infraspecificEpithet")) x[[f]][several] <- ""
  x$taxonRank <- case_when(x$taxonRank == "infraspecific name" & x$kingdom == "Animalia" ~ "subspecies", x$taxonRank != "" ~ x$taxonRank,
    str_detect(x$scientificName, "(aceae|idae)$") ~ "family", x$scientificName == "Annelida" ~ "phylum", x$scientificName == "Collembola" ~ "class",
    x$scientificName == "Amphipoda" ~ "order", TRUE ~ "")

  # Seaweeds given without their group
  brown <- x$kingdom == "" & x$genus %in% c("Fucus", "Nereocystis", "Sargassum")
  red <- x$kingdom == "" & x$genus %in% c("Chondracanthus", "Mastocarpus", "Mazzaella")
  green <- x$kingdom == "" & x$genus == "Ulva"
  x$kingdom[brown] <- "Chromista"; x$phylum[brown] <- "Ochrophyta"
  x$kingdom[red | green] <- "Plantae"; x$phylum[red] <- "Rhodophyta"; x$phylum[green] <- "Chlorophyta"

  # Dates and places
  x$eventDate <- str_remove(x$eventDate, "(-00)+$")
  whole <- str_extract(x$eventDate, "^\\d{4}(-\\d{2})?(-\\d{2})?$")
  whole <- ifelse(is.na(whole), "", whole)
  span <- str_split_fixed(x$eventDate, "/", 2)
  x$year <- ifelse(span[, 2] == "" | substr(span[, 1], 1, 4) == substr(span[, 2], 1, 4), substr(span[, 1], 1, 4), "")
  x$month <- sub("^0", "", substr(whole, 6, 7)); x$day <- sub("^0", "", substr(whole, 9, 10))
  placed <- x$decimalLatitude != "" & x$decimalLongitude != ""
  uncertainty <- suppressWarnings(as.numeric(x$coordinateUncertaintyInMeters))
  x$coordinateUncertaintyInMeters <- ifelse(placed & !is.na(uncertainty) & uncertainty > 0, x$coordinateUncertaintyInMeters, "")
  datum <- recode(x$geodeticDatum, "NAD 27.00" = "NAD27", "Unknown" = "not recorded", "NAD 83.00" = "NAD83", "NAD 83" = "NAD83", "NAD 27" = "NAD27", "WGS 84" = "WGS84")
  x$geodeticDatum <- ifelse(!placed, "", ifelse(datum == "", "not recorded", datum))
  x$georeferenceVerificationStatus <- recode(x$georeferenceVerificationStatus, "verified by data contributor" = "verified by contributor")
  for (f in c("recordedBy", "identifiedBy", "georeferencedBy")) x[[f]] <- people(x[[f]])

  x <- x[, source_terms]
  same <- do.call(paste, c(x[, setdiff(source_terms, if (is.null(prefix)) character() else "catalogNumber")], sep = "\r"))
  repeats <- duplicated(same)
  if (any(repeats)) {
    others <- tapply(x$catalogNumber[repeats], same[repeats], paste, collapse = " | ")
    x$otherCatalogNumbers[match(names(others), same)] <- as.vector(others)
    x <- x[!repeats, ]
  }
  used <- source_terms[sapply(x, function(v) any(v != ""))]
  path <- file.path(dwc.dir, paste0(source, "_DwC.csv"))
  keeps_numbers(x, path)
  write.csv(x[, used], path, row.names = FALSE, na = "")
  index[[source]] <<- data.frame(source, file = basename(path), rowsRead = read, rowsRedundant = redundant, rowsLeftOut = read - nrow(x) - sum(repeats) - redundant, reasonLeftOut = leftOut,
    identicalRowsMerged = sum(repeats), recordsWritten = nrow(x), vascularPlants = sum(x$phylum == "Tracheophyta"),
    madeFrom = paste(from, collapse = "; "), replaces = paste(replaces, collapse = "; "))
}

write_names_to_review <- function() {
  to.review <- bind_rows(to.review) %>% count(outcome, name, writtenAs, verbatim, source, name = "records") %>% arrange(desc(outcome), name)
  taxa <- inaturalist_taxa(to.review$name, parse_names(to.review$name)$rank)
  to.review <- to.review %>% mutate(iNaturalistName = taxa$name, iNaturalistID = taxa$id, inINaturalist = unname(how[taxa$method]))
  write.csv(to.review, "../keys/names_to_review.csv", row.names = FALSE, na = "")

  # Names of the summary which iNaturalist has under another name, or whose ID is that of another taxon. A complex shares the
  # name of its species, so is no mistake
  taxa <- inaturalist_taxa(summary.$Taxon, parse_names(summary.$Taxon)$rank)
  of.ID <- lapply(summary.$ID, function(id) if (id != "") taxon_record(taxonomy, id))
  rank.of.ID <- sapply(of.ID, function(t) if (is.null(t)) "" else t$rank)
  to.check <- data.frame(Taxon = summary.$Taxon, ID = summary.$ID,
    nameOfThatID = sapply(of.ID, function(t) if (is.null(t)) "not known" else paste0(t$name, " (", t$rank, if (!t$active) ", inactive", ")")),
    iNaturalistName = taxa$name, iNaturalistID = taxa$id,
    finding = ifelse(taxa$exact, "the ID is that of another taxon", "iNaturalist has it under another name")) %>%
    filter(is.na(iNaturalistID) | iNaturalistID != ID, rank.of.ID != "complex") %>% arrange(finding, Taxon)
  write.csv(to.check, "../keys/summary_names_to_check.csv", row.names = FALSE, na = "")
}

# ---- Eliminate the records which repeat another, for all sources together, and write the file of each source ----

compared <- c("source", "datasetName", "institutionCode", "basisOfRecord", "occurrenceID", "catalogNumber", "recordNumber", "recordedBy", "eventDate", "locality", "scientificName", "verbatimIdentification",
  "identifiedBy", "decimalLatitude", "decimalLongitude", "currentName", "known")
# The current name of each record, as the source which holds it is read, by which a changed identification is told from a synonym
named <- function(into, x) {
  out <- data.frame(currentName = rep("", nrow(x)), known = rep(FALSE, nrow(x)))
  for (s in unique(into)) {
    at <- which(into == s)
    now <- current_names(s, parse_names(corrected_names(s, x$scientificName[at]))$name, x$verbatimIdentification[at])
    out$currentName[at] <- now$name; out$known[at] <- !is.na(now$row) | now$name %in% excluded
  }
  out
}

# reinterpreted has a row for each name which the key takes, throughout, to mean another: from, to, and the remark for its records
write_sources <- function(reinterpreted = data.frame(from = character(), to = character(), remark = character())) {
  key_table <- function(file) read_text_table(file.path("../keys", file))
  all.records <- bind_rows(lapply(names(taken), function(s) cbind(source = s, taken[[s]]$x, named(taken[[s]]$into, taken[[s]]$x))[, compared]))
  all.records$plant <- same_plant(all.records$currentName, rank_of_name)
  # Records whose identification a curator has decided
  all.records$settled <- record_id(all.records) %in% (key_table("record_decisions.csv") %>% filter(action %in% c("rename", "reject")))$recordID
  precedence <- key_table("source_precedence.csv")
  lists <- setdiff(names(Filter(function(t) !t$routed, taken)), precedence$source)
  if (length(lists) > 0) precedence <- bind_rows(precedence, data.frame(source = lists, dataset = "", rank = "20", matching = "list", numbers = "", asOf = ""))
  repeated <- deduplicate(all.records, precedence, key_table("duplicate_decisions.csv"))
  is.redundant <- seq_len(nrow(all.records)) %in% repeated$rows
  write.csv(repeated$redundant, file.path(dig.dir, "duplicate_records.csv"), row.names = FALSE, na = "")
  write.csv(repeated$possible, file.path(dig.dir, "possible_duplicates.csv"), row.names = FALSE, na = "")
  print(repeated$redundant %>% count(source, keptSource, rule, name = "redundant"), row.names = FALSE)
  message(nrow(repeated$redundant), " redundant records eliminated, ", nrow(repeated$possible), " possible duplicates kept, ", nrow(repeated$completed), " values taken from a repeat, ",
          nrow(repeated$identified), " records identified anew")

  # What was fetched, sorted into what was here already, what has changed and is to be reviewed, and what is new
  of.gbif <- which(all.records$source == "GBIF")
  gbif.now$currentName <- all.records$currentName[of.gbif]
  downloads <- downloads_of(source.settings$gbif$file)
  before <- NULL
  if (length(downloads) > 1) {
    before <- read_gbif(downloads[1])
    before$currentName <- named(before$source, before)$currentName
    before$plant <- same_plant(before$currentName, rank_of_name)
  }
  sorted <- sort_gbif(gbif.now, of.gbif, all.records, repeated, date_of(tail(downloads, 1)), before)
  counts <- data.frame(route = "GBIF", dataset = gbif.now$datasetName, status = sorted$status)
  changes <- sorted$changes
  if (length(inaturalist.downloads) > 1) {
    before <- read_inaturalist(inaturalist.downloads[1]) %>% filter(scientific_name != "", !duplicated(id))
    before$currentName <- named(rep("iNaturalist", nrow(before)), before %>% transmute(scientificName = scientific_name, verbatimIdentification = scientific_name))$currentName
    before$plant <- same_plant(before$currentName, rank_of_name)
    now <- all.records %>% filter(source == "iNaturalist") %>% transmute(id = catalogNumber, currentName, plant, eventDate, recordedBy)
    sorted <- sort_inaturalist(now, before, date_of(inaturalist.downloads[2]))
    counts <- bind_rows(counts, data.frame(route = "iNaturalist", dataset = "iNaturalist", status = c(sorted$status, rep("no longer there", sorted$gone))))
    changes <- bind_rows(changes, sorted$changes)
  }
  # The names were only compared until now
  to.review <<- list()
  changes <- write_sorted(counts, changes, dig.dir)
  # An observation keeps the names it had before
  former <- changes %>% filter(route == "iNaturalist") %>% group_by(record) %>% summarize(former = paste(unique(former), collapse = " | "))
  taken$iNaturalist$x$previousIdentifications <- coalesce(former$former[match(taken$iNaturalist$x$catalogNumber, former$record)], "")

  # Each record goes to the file of the source which holds it, by whatever route it came
  filed <- list()
  for (s in names(taken)) {
    t <- taken[[s]]
    own <- which(all.records$source == s)
    x <- with_former_names(from_repeats(t$x, own, all.records, repeated, joined), changes)
    again <- is.redundant[own]
    aside <- !again & t$asideFor != ""
    if (any(aside)) left.out[[s]] <<- bind_rows(left.out[[s]], data.frame(source = t$into, record = record_id(x), name = x$verbatimIdentification, eventDate = x$eventDate, recordedBy = x$recordedBy, locality = x$locality, reason = t$asideFor)[aside, ])
    for (f in unique(t$into)) {
      here <- t$into == f
      had <- filed[[f]]
      filed[[f]] <- list(x = bind_rows(had$x, x[here & !again & !aside, ]), from = c(had$from, t$from), read = sum(had$read, if (t$routed) sum(here) else t$read), prefix = c(had$prefix, t$prefix),
        redundant = sum(had$redundant, again[here]), leftOut = c(had$leftOut, if (t$leftOut != "") t$leftOut, if (is.null(left.out[[s]])) NULL else unique(left.out[[s]]$reason[left.out[[s]]$source == f])),
        replaces = c(had$replaces, setdiff(t$replaces, "")))
    }
  }
  for (f in names(filed)) {
    t <- filed[[f]]
    if (nrow(t$x) == 0) next
    t$x[] <- lapply(t$x, blank)
    write_one(f, t$x, t$from, t$read, t$prefix, paste(unique(t$leftOut), collapse = "; "), t$replaces, t$redundant, reinterpreted)
  }
  index <- bind_rows(index) %>% arrange(source)
  # The files of sources which no longer have one
  unlink(setdiff(list.files(dwc.dir, "_DwC\\.csv$", full.names = TRUE), file.path(dwc.dir, index$file)))
  write.csv(bind_rows(left.out), file.path(dig.dir, "records_left_out.csv"), row.names = FALSE, na = "")
  write.csv(index, file.path(dig.dir, "DarwinCore_sources.csv"), row.names = FALSE, na = "")
  print(index %>% select(source, rowsRead, rowsRedundant, rowsLeftOut, identicalRowsMerged, recordsWritten, vascularPlants), row.names = FALSE)
  write_names_to_review()
  close_dumps(taxonomy)
}
