# Write one Darwin Core file for each source of the region's plant records, into the one folder from which all are pooled.
#
# Output: ../records/digitized/DarwinCore/<source>_DwC.csv   one file for each source
#         ../records/digitized/DarwinCore_sources.csv        what each was made from, and the rows read, left out and written
#         ../records/digitized/duplicate_records.csv         every record eliminated as a repeat of another, and the record it repeats
#         ../records/digitized/possible_duplicates.csv       records which may repeat another, but are kept
#         ../records/digitized/records_left_out.csv          every record left out for any other reason, and why
#         ../keys/names_to_review.csv, ../keys/summary_names_to_check.csv
# Input:  the sources digitized by digitize_*.R or by hand in ../records/digitized, and the export of iNaturalist in ../../big_data
#
# Rules, which are those of Galiano's workflow:
# - One source, one file. A record which several sources have is eliminated as redundant from all but one of them, by deduplicate_records.R
#   and the order of precedence in ../keys/source_precedence.csv. It stays in the catalogue, once. No source leaves one out for itself.
# - Every source counts in its own right. A species list is a source like the rest, and each of its entries a record.
# - Only Darwin Core terms, with valid values. Each file has only the terms which its source fills, in one order throughout.
# - scientificName is the current name, by the taxon key and the curated summary, without its authority, which is in
#   scientificNameAuthorship. The name exactly as the source has it is in verbatimIdentification, and 'sp.' and 'cf.' are in
#   identificationQualifier.
# - A name misspelled in a source is corrected by ../records/digitized/source_name_corrections.csv, before the key. Differences of
#   format alone, e.g. x for ×, var for var., are evened out in the sources and the key alike.
# - A name on the summary is current, whatever the key says of it. The key is looked to only for the names which are not.
# - taxonID is the iNaturalist ID of the name: that of the summary, or for a name not in it, that which taxonomy.assignr finds for the
#   very same name. The package comes after the key, offline, and changes no name: see inaturalist_taxonomy.R. What it makes of the
#   names which the key and summary do not have is given for them in ../keys/names_to_review.csv.
# - The curator's decisions on what one source meant by a name, in ../keys/source_name_decisions.csv, come before the key. A record
#   whose name either marks DELETE is kept under the name reported, with the reason in identificationRemarks.
# - An infrataxon known to neither is given the current name of its species, and is listed in ../keys/names_to_review.csv.
# - A species of which the summary has more than one infrataxon is held at the species where its source gives no infrataxon.
# - Dates are only as precise as the source's.
# Run from this script's directory, after the digitize_*.R scripts.

source("source_file_functions.R")
source("inaturalist_taxonomy.R")
source("deduplicate_records.R")

# The key of the 2024 review, after the names added to it since, each with what it rests on
taxon.key <- bind_rows(read_text_csv("../keys/taxon_key_additions_2026-12-28.csv") %>% select(-basis), read_text_csv("../keys/vascular_plant_taxon_key_2024.csv"))
taxon.key[] <- lapply(taxon.key, blank)

# A name in one format, however its source or the key writes it
tidy_name <- function(x) {
  str_squish(str_replace_all(x, c("_" = " ", "\\s[xX×]\\s" = " × ", "\\bspp\\. (?=[a-z])" = "ssp. ", "\\bvar (?=[a-z])" = "var. ")))
}
key.names <- tidy_name(taxon.key$Taxon)
key.row <- function(x) coalesce(match(x, taxon.key$Taxon), match(tidy_name(x), key.names))

# Names misspelled in the transcription of a source
spellings <- read_text_csv("../records/digitized/source_name_corrections.csv")
corrected_names <- function(from, name) {
  for (i in which(spellings$source == from)) {
    misspelled <- paste0("^", spellings$misspelled[i], "(?![a-zë-])")
    hit <- str_detect(tidy_name(name), misspelled)
    name[hit] <- str_replace(tidy_name(name[hit]), misspelled, spellings$corrected[i])
  }
  name
}
summary. <- read_text_csv("../summaries/Tracheophyta_summary.csv")
summary.[] <- lapply(summary., blank)
plain <- function(x) str_replace(str_replace_all(x, " (ssp|subsp|var|f)\\. ", " "), "^(\\S+) × (\\S+)$", "\\1 \\2")
infrataxa <- word(summary.$Taxon[str_detect(summary.$Taxon, " (ssp|var)\\. ")], 1, 2)
several.infrataxa <- unique(infrataxa[duplicated(infrataxa)])
to.review <- list()

# Names which the key excludes, and to which it may swap others: their records are given the name, and the reason that it is excluded
excluded <- taxon.key$Taxon[taxon.key$Matched.Taxon == "" & str_detect(taxon.key$Critical.Note, "^DELETE")]

source.decisions <- read_text_csv("../keys/source_name_decisions.csv")
source.decisions[] <- lapply(source.decisions, blank)

# The current name of each vascular plant: name is as parsed, verbatim as reported
current_names <- function(from, name, verbatim) {
  in_summary <- function(x) as.character(ifelse(x %in% summary.$Taxon, x, NA))
  by_key <- function(x) {
    to <- taxon.key$Matched.Taxon[key.row(x)]
    as.character(ifelse(to %in% c(summary.$Taxon, excluded), to, NA))
  }
  resolve <- function(x) coalesce(in_summary(x), summary.$Taxon[match(plain(x), plain(summary.$Taxon))], by_key(x))
  undivided <- function(x, found) str_count(x, " ") == 1 & x %in% several.infrataxa & (is.na(found) | word(found, 1, 2) == x)

  current <- coalesce(resolve(name), by_key(verbatim), in_summary(verbatim))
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

terms <- c('institutionCode','collectionCode','datasetName','basisOfRecord','informationWithheld','bibliographicCitation',
  'occurrenceID','catalogNumber','otherCatalogNumbers','recordNumber','recordedBy','individualCount','sex','establishmentMeans','degreeOfEstablishment',
  'occurrenceStatus','associatedReferences','occurrenceRemarks','fieldNumber','eventDate','year','month','day','verbatimEventDate',
  'habitat','samplingProtocol','eventRemarks','country','countryCode','stateProvince','locality','verbatimElevation',
  'locationRemarks','verbatimLatitude','verbatimLongitude','decimalLatitude','decimalLongitude','geodeticDatum','coordinateUncertaintyInMeters','georeferencedBy',
  'georeferencedDate','georeferenceProtocol','georeferenceSources','georeferenceVerificationStatus','georeferenceRemarks',
  'verbatimIdentification','identificationQualifier','identifiedBy','identificationVerificationStatus','identificationRemarks',
  'previousIdentifications','taxonID','scientificName','scientificNameAuthorship','kingdom','phylum','class','order','family','genus',
  'specificEpithet','infraspecificEpithet','taxonRank','vernacularName')

index <- list()

labelled <- function(label, value) ifelse(blank(value) == "", "", paste0(label, ": ", blank(value)))
joined <- function(..., sep = "; ") {
  parts <- cbind(...)
  apply(parts, 1, function(p) paste(p[!is.na(p) & p != ""], collapse = sep))
}

# Lists of people are separated by ' | ' in Darwin Core
people <- function(x) {
  x <- str_replace_all(blank(x), "\\s*;\\s*(;\\s*)*", " | ")
  str_replace_all(x, "^\\s*\\|\\s*|\\s*\\|\\s*$", "")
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

# x holds the source's records, those of vascular plants first so that they keep their numbers; prefix numbers those without
# numbers of their own; read is the count before any were left out; asideFor says of each record why it is to be left out, if it is.
# The source is only taken here. Its file is written once every source is taken, and the redundant records are out of them all
taken <- list()
take <- function(source, x, from, read = nrow(x), prefix = NULL, leftOut = "", replaces = "", asideFor = rep("", nrow(x))) {
  force(read)
  x[] <- lapply(x, blank)
  if (!is.null(prefix)) x$catalogNumber <- paste0(prefix, seq_len(nrow(x)))
  for (f in setdiff(c(terms, "verbatimScientificName"), names(x))) x[[f]] <- ""
  x$verbatimIdentification <- ifelse(x$verbatimIdentification != "", x$verbatimIdentification, ifelse(x$verbatimScientificName != "", x$verbatimScientificName, x$scientificName))
  taken[[source]] <<- list(x = x, from = from, read = read, leftOut = leftOut, replaces = replaces, asideFor = asideFor)
}

# Resolve the names of a source's records, and write its file
write_one <- function(source, x, from, read, redundant, leftOut, replaces) {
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
    groups <- inaturalist_groups(taxa$id[taxa$exact])
    for (g in names(groups)) x[[g]][other] <- ifelse(x[[g]][other] == "", groups[[g]], x[[g]][other])
  }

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

  x <- x[, terms]
  used <- terms[sapply(x, function(v) any(v != ""))]
  path <- file.path(dwc.dir, paste0(source, "_DwC.csv"))
  write.csv(x[, used], path, row.names = FALSE, na = "")
  index[[source]] <<- data.frame(source, file = basename(path), rowsRead = read, rowsRedundant = redundant, rowsLeftOut = read - nrow(x) - redundant, reasonLeftOut = leftOut,
    recordsWritten = nrow(x), vascularPlants = sum(x$phylum == "Tracheophyta"),
    madeFrom = paste(from, collapse = "; "), replaces = paste(replaces, collapse = "; "))
}

# The name in a name with its authorities, which herbaria write in every form: the genus, epithet, and any infrataxon
without_author <- function(x, rank = "") {
  x <- str_replace_all(tidy_name(x), c("^X (?=[A-Z])" = "× ", " [xX] (?=[a-z])" = " × ", "×(?=[A-Za-z])" = "× "))
  part <- str_match(x, "^((?:× )?[A-Z][a-zë-]+)(?: (× )?(?!(?:ex|de|van|von|et|in|f|sp|spp|ssp|var)\\b)([a-zë-]{2,})(?![a-z.]))?")
  part[is.na(part)] <- ""
  rest <- str_sub(x, str_length(part[, 1]) + 1)
  marked <- str_match_all(rest, "\\b(ssp|subsp|var|f)\\. (?!(?:ex|f|et|in|de)\\b)([a-zë-]{3,})")
  infra <- vapply(marked, function(m) paste(sprintf(" %s. %s", ifelse(m[, 2] == "subsp", "ssp", m[, 2]), m[, 3]), collapse = ""), "")
  third <- str_match(rest, "^ (?!(?:ex|de|van|von|et|in|f|sp|spp|ssp|subsp|var|auct|sensu)\\b)([a-zë-]{3,})(?![a-z.])")[, 2]
  marker <- c(subspecies = " ssp. ", variety = " var. ", form = " f. ")[str_to_lower(rank)]
  infra <- ifelse(infra == "" & !is.na(third) & part[, 4] != "", paste0(coalesce(marker, " "), third), infra)
  str_squish(paste0(part[, 2], ifelse(part[, 4] == "", "", paste0(" ", part[, 3], part[, 4])), ifelse(part[, 4] == "", "", infra)))
}

left.out <- list()
# Set aside the records which a digitized file marks as left out, keeping what they were and why
counted <- function(source, x, number, name, date, place) {
  gone <- x$leftOut != ""
  if (any(gone)) left.out[[source]] <<- data.frame(source, record = x[[number]], name = x[[name]], eventDate = x[[date]], locality = x[[place]], reason = x$leftOut)[gone, ]
  x[!gone, ]
}
reasons <- function(source) if (is.null(left.out[[source]])) "" else { n <- sort(table(left.out[[source]]$reason), decreasing = TRUE); paste(n, names(n), collapse = "; ") }
digitized <- function(file) { x <- read_text_csv(file.path(dig.dir, file)); x[] <- lapply(x, blank); x }

# ---- GBIF ----

datasets <- digitized("GBIF_datasets.csv")
institutions <- c("BBM" = "UBC", "ca.ubc" = "UBC", "University of British Columbia, Herbarium" = "UBC", "University of British Columbia" = "UBC",
  "University of Lethbridge" = "LEA", "University of Alberta Museums" = "ALTA", "UdeM" = "MT", "University of Guelph, OAC Herbarium" = "OAC", "CMN" = "CAN",
  "Canadian Museum of Nature, National Herbarium of Canada" = "CAN", "Moscow State University" = "MW", "Research Collection of B. A. Bennett" = "BABY", "B.A. Bennett Herbarium" = "BABY")
basis <- c(PRESERVED_SPECIMEN = "PreservedSpecimen", HUMAN_OBSERVATION = "HumanObservation", MATERIAL_SAMPLE = "MaterialSample", LIVING_SPECIMEN = "LivingSpecimen", OCCURRENCE = "Occurrence")
day_only <- function(x) str_replace_all(x, "(\\d{4}-\\d{2}-\\d{2})T[0-9:.]+Z?", "\\1")

gbif_dwc <- function(x) {
  reported <- ifelse(x$verbatimScientificName == "", x$scientificName, x$verbatimScientificName)
  crop <- x$institutionCode == "CPNWH"
  # iNaturalist publishes an obscured observation with an uncertainty of the cell, over 20 km across, in which it has moved it
  obscured <- x$institutionCode == "iNaturalist" & coalesce(suppressWarnings(as.numeric(x$coordinateUncertaintyInMeters)), 0) >= 20000
  data.frame(scientificName = without_author(reported, x$taxonRank), verbatimIdentification = reported, class = x$class, order = x$order, family = x$family,
    datasetName = datasets$datasetName[match(x$datasetKey, datasets$datasetKey)], institutionCode = coalesce(unname(institutions[x$institutionCode]), x$institutionCode),
    basisOfRecord = ifelse(crop, "PreservedSpecimen", unname(basis[x$basisOfRecord])), occurrenceID = x$occurrenceID,
    # The database of crop wild relatives gives the consortium's number of a specimen, and the herbarium's as the collector's
    catalogNumber = ifelse(crop, x$recordNumber, x$catalogNumber), recordNumber = ifelse(crop, "", x$recordNumber),
    recordedBy = str_remove_all(x$recordedBy, "<[^>]*>"), individualCount = x$individualCount, establishmentMeans = "", eventDate = day_only(x$eventDate), locality = x$locality,
    verbatimElevation = ifelse(x$elevation == "", "", paste(x$elevation, "m")), decimalLatitude = x$decimalLatitude, decimalLongitude = x$decimalLongitude,
    geodeticDatum = ifelse(x$decimalLatitude == "", "", "WGS84"), coordinateUncertaintyInMeters = ifelse(obscured, "", x$coordinateUncertaintyInMeters),
    informationWithheld = ifelse(obscured, "true position, obscured on iNaturalist", ""), georeferenceRemarks = ifelse(obscured, "position obscured by iNaturalist", ""), identifiedBy = x$identifiedBy,
    associatedReferences = ifelse(x$gbifID == "", "", paste0("https://www.gbif.org/occurrence/", x$gbifID)))
}
gbif <- digitized("GBIF_2026_vascular_plants.csv")
# Pl@ntNet's automatic identifications were confirmed by nobody (decided 2026-12-28). The observations which its users submitted stay
take("GBIF_2026", gbif_dwc(gbif), "GBIF_2026_vascular_plants.csv",
  asideFor = ifelse(gbif$datasetKey %in% datasets$datasetKey[datasets$datasetName == "Pl@ntNet automatically identified occurrences"], "identified by Pl@ntNet's image recognition alone", ""))

ubc <- digitized("GBIF_2022_UBC_specimens.csv") %>% mutate(elevation = "")
take("GBIF_2022_UBC", gbif_dwc(ubc) %>% mutate(georeferenceRemarks = case_when(
    ubc$positionNow == "withdrawn" ~ "position of GBIF's download of 2022-12-14, since withdrawn by UBC", ubc$positionNow == "no longer on GBIF" ~ "position of GBIF's download of 2022-12-14, which no longer has this specimen",
    ubc$positionNow != "" ~ paste0("position of GBIF's download of 2022-12-14, which agrees with the locality; UBC now has it at ", str_replace(ubc$positionNow, " ", ", ")), TRUE ~ "")),
  "GBIF_2022_UBC_specimens.csv", asideFor = ubc$leftOut)

# Specimens whose label places them in the region, and their herbarium outside it: counted, but not mapped until a curator has placed them
by.locality <- digitized("GBIF_2026_specimens_by_locality.csv")
take("GBIF_2026_by_locality", gbif_dwc(by.locality) %>% mutate(decimalLatitude = "", decimalLongitude = "", geodeticDatum = "", coordinateUncertaintyInMeters = "",
    georeferenceVerificationStatus = "requires georeference",
    georeferenceRemarks = paste0("curatorial note, 2026-12-28: position to be reviewed. The label places it at ", by.locality$place, ", within the region, but the herbarium's coordinates, ",
      by.locality$decimalLatitude, ", ", by.locality$decimalLongitude, ", are ", round(as.numeric(by.locality$metresOutside) / 1000, 1), " km outside it, so are left out")),
  "GBIF_2026_specimens_by_locality.csv")

# ---- Consortium of Pacific Northwest Herbaria ----

cpnwh <- digitized("CPNWH_vascular_plants.csv") %>% mutate(number = ifelse(catalogNumber == "", paste0("CPNWH:", id), catalogNumber))
at <- str_split_fixed(cpnwh$positionOfHerbarium, " ", 2)
degrees <- str_match(cpnwh$verbatimCoordinates, "^(\\d+)° ?([\\d.]+)'(?:([\\d.]+)\"+)?N, (\\d+)° ?([\\d.]+)'(?:([\\d.]+)\"+)?W")
seconds <- function(d, m, s) as.character(round(as.numeric(d) + as.numeric(m) / 60 + coalesce(as.numeric(s), 0) / 3600, 5))
stated <- at[, 1] == "" & !is.na(degrees[, 1])
take("CPNWH", cpnwh %>% transmute(scientificName = without_author(scientificName, taxonRank), verbatimIdentification = scientificName, family,
    datasetName = "Consortium of Pacific Northwest Herbaria", institutionCode = coalesce(unname(institutions[institutionOfHerbarium]), institutionOfHerbarium), basisOfRecord = "PreservedSpecimen",
    occurrenceID, catalogNumber = number, recordNumber = ifelse(recordNumber == "s.n.", "", recordNumber), recordedBy, identifiedBy, eventDate, locality, habitat,
    decimalLatitude = ifelse(stated, seconds(degrees[, 2], degrees[, 3], degrees[, 4]), at[, 1]),
    decimalLongitude = ifelse(stated, paste0("-", seconds(degrees[, 5], degrees[, 6], degrees[, 7])), at[, 2]),
    coordinateUncertaintyInMeters = uncertaintyOfHerbarium, georeferenceRemarks = case_when(at[, 1] != "" ~ "position of the herbarium's own record on GBIF, 2026-03-27",
      stated ~ "position written in the export's verbatimCoordinates", TRUE ~ "the export's coordinates are not those of the specimen, so are left out")) %>%
    mutate(institutionCode = coalesce(institutionCode, "")),
  "CPNWH_vascular_plants.csv", asideFor = cpnwh$leftOut)

# ---- iNaturalist, from its own current export. Those which only GBIF has are with the records of GBIF ----

# Every observation is kept, and marked for what it is: one which iNaturalist has as captive is cultivated, and one without a date is undated
download <- tail(sort(list.files(big.dir, "^iNaturalist_Tracheophyta_Catalogue_\\d{4}_\\d{2}_\\d{2}\\.csv$", full.names = TRUE)), 1)
inat <- as.data.frame(data.table::fread(download, colClasses = "character", na.strings = NULL, showProgress = FALSE))
inat[] <- lapply(inat, blank)
inat <- inat %>% filter(phylum == "Tracheophyta")
n <- nrow(inat)
# An obscured observation has its true position, where the export gives it. One without keeps a position which iNaturalist has moved by some
# kilometres, so its accuracy says nothing of it. The website doesn't map these
true.position <- inat$private_latitude != ""
moved <- tolower(inat$coordinates_obscured) == "true" & !true.position
inat <- inat %>% mutate(moved = moved, latitude = ifelse(true.position, private_latitude, latitude), longitude = ifelse(true.position, private_longitude, longitude),
                        positional_accuracy = ifelse(moved, "", positional_accuracy)) %>%
  filter(scientific_name != "") %>% transmute(
  scientificName = scientific_name, vernacularName = common_name, taxonRank = recode(taxon_rank, genushybrid = "hybrid"), datasetName = "iNaturalist",
  institutionCode = "iNaturalist", occurrenceID = paste0("https://www.inaturalist.org/observations/", id), catalogNumber = id,
  recordedBy = ifelse(user_name == "", user_login, user_name), eventDate = str_sub(observed_on, 1, 10), basisOfRecord = "HumanObservation",
  decimalLatitude = latitude, decimalLongitude = longitude, geodeticDatum = ifelse(latitude == "", "", "WGS84"), coordinateUncertaintyInMeters = positional_accuracy,
  identificationVerificationStatus = quality_grade, degreeOfEstablishment = ifelse(tolower(captive) == "true", "cultivated", ""),
  informationWithheld = ifelse(moved, "true position, obscured on iNaturalist", ""), georeferenceRemarks = ifelse(moved, "position obscured by iNaturalist", ""))
take("iNaturalist", inat, str_remove(download, "^(\\.\\./)+"), read = n, leftOut = if (nrow(inat) < n) "unnamed observations" else "")

# ---- Lists and surveys ----

bryophytes <- c("Dicranum", "Eurhynchium", "Isothecium", "Rhytidiadelphus")
page <- digitized("Page_2004_Squamish_Estuary_plants.csv") %>% mutate(leftOut = ifelse(word(asPrinted, 1) %in% bryophytes, "a moss", ""), date = "2004", place = "Squamish Estuary")
n <- nrow(page)
page <- counted("Page_2004", page, "asPrinted", "asPrinted", "date", "place")
take("Page_2004", page %>% transmute(scientificName = str_replace(str_remove(asPrinted, " \\(V\\. americana.*$"), " species$", " sp."), verbatimIdentification = asPrinted,
    datasetName = "Effects of Fish Habitat Restoration Activities on Plant Communities in the Squamish River Estuary", basisOfRecord = "HumanObservation", recordedBy = "Nick Page", eventDate = "2004-07-29/2004-08-12", locality = "Squamish Estuary",
    decimalLatitude = "49.70029", decimalLongitude = "-123.1669", coordinateUncertaintyInMeters = "500", georeferenceProtocol = "coordinates generalized based on locality information",
    bibliographicCitation = "Page N (2004) Effects of Fish Habitat Restoration Activities on Plant Communities in the Squamish River Estuary: Summary Report. Prepared by Raincoast Applied Ecology for the Squamish River Watershed Society. Unpublished report.",
    samplingProtocol = "58 plots of 5 m by 5 m, cover estimated visually",
    occurrenceRemarks = paste0("in ", percentOfPlots, "% of plots; mean cover where present ", meanPercentCoverWherePresent, "%")),
  "Page_2004_Squamish_Estuary_plants.csv", read = n, prefix = "PAGE2004:", leftOut = reasons("Page_2004"))

archer <- digitized("Archer_1963_plant_list.csv")
take("Archer_1963", archer %>% transmute(scientificName = name, verbatimIdentification = asPrinted, datasetName = "Some Synecological Problems in the Alpine Zone of Garibaldi Park",
    basisOfRecord = "HumanObservation", recordedBy = "Anthony Clifford Archer", eventDate = "1961/1962", locality = "Garibaldi Park, alpine zone",
    bibliographicCitation = "Archer AC (1963) Some synecological problems in the alpine zone of Garibaldi Park. MSc thesis, University of British Columbia, Vancouver. Appendix I.",
    georeferenceVerificationStatus = "unable to georeference", occurrenceRemarks = "entry of the plant list of a study of alpine vegetation"),
  "Archer_1963_plant_list.csv", prefix = "ARCHER1963:")

# One entry for each plant, with the communities in which the report has it. Its list for the coastal bluff joins what Terry Taylor saw in 2004 with
# what Schaefer did in 2021, without saying which: a plant only on that list has both, unless the report shows or says that it was seen in 2021
bluff.2021 <- c("Limnanthes macounii", "Camassia leichtlinii ssp. suksdorfii", "Aspidotis densa", "Plectritis congesta", "Cerastium arvense ssp. strictum", "Zigadenus venenosus var. venenosus",
  "Fritillaria affinis", "Mimulus guttatus", "Collinsia parviflora", "Juniperus maritimus", "Selaginella wallacei")
by.common.name <- c("small-flowered wood-rush" = "Luzula parviflora", "poverty oatgrass" = "Danthonia spicata", "fescue grass" = "Festuca sp.", "sword fern" = "Polystichum munitum",
  "cleavers" = "Galium aparine", "rattlesnake plantain" = "Goodyera oblongifolia", "slender sandwort" = "Minuartia tenella", "foxglove" = "Digitalis purpurea", "Wallace’s selaginella" = "Selaginella wallacei")
curtis <- digitized("Schaefer_2021_Cape_Roger_Curtis_plants.csv")
n <- nrow(curtis)
curtis <- curtis %>% mutate(name = ifelse(name == "", unname(by.common.name[commonNameOnly]), name)) %>% group_by(name) %>%
  summarise(communities = paste(unique(communityName), collapse = "; "), in2021 = any(community != "00") | first(name) %in% bluff.2021, .groups = "drop") %>% as.data.frame()
# The report gives a position of its own for Macoun's meadow-foam, to three decimals. The curator decided to show it (2026-12-29): no position is withheld here
meadow.foam <- curtis$name == "Limnanthes macounii"
take("Schaefer_2021_Cape_Roger_Curtis", curtis %>% transmute(scientificName = name, datasetName = "Baseline Inventory Report for the Bowen Island Conservancy Lands at Cape Roger Curtis", basisOfRecord = "HumanObservation",
    recordedBy = ifelse(in2021, "Claudia Schaefer", "Claudia Schaefer; Terry Taylor"), eventDate = ifelse(in2021, "2021-03-16/2021-05-09", "2004/2021"), locality = "Bowen Island, Cape Roger Curtis",
    decimalLatitude = ifelse(meadow.foam, "49.336", "49.3372"), decimalLongitude = ifelse(meadow.foam, "-123.422", "-123.4204"), coordinateUncertaintyInMeters = ifelse(meadow.foam, "100", "300"),
    georeferenceProtocol = ifelse(meadow.foam, "approximate position given in the report", "coordinates generalized based on locality information"),
    bibliographicCitation = "Schaefer C (2021) Baseline Inventory Report for the Bowen Island Conservancy Lands at Cape Roger Curtis. Prepared for the Bowen Island Conservancy. Unpublished report.",
    habitat = communities),
  "Schaefer_2021_Cape_Roger_Curtis_plants.csv", read = n, prefix = "CAPEROGERCURTIS2021:", leftOut = "the same plant in another of the report's tables")

brett <- digitized("Whistler_BioBlitz_2015_vascular_plants.csv")
place <- st_coordinates(st_transform(st_as_sf(brett, coords = c("Easting", "Northing"), crs = 26910), 4326))
take("Whistler_BioBlitz_2015", brett %>% transmute(scientificName = Species, datasetName = "Whistler Biodiversity Project", basisOfRecord = "HumanObservation", recordedBy = "Bob Brett",
    eventDate = format(as.Date(as.integer(Date), origin = "1899-12-30")), locality = Location, decimalLatitude = as.character(round(place[, 2], 5)), decimalLongitude = as.character(round(place[, 1], 5)),
    geodeticDatum = "WGS84", coordinateUncertaintyInMeters = Acc.),
  "Whistler_BioBlitz_2015_vascular_plants.csv", prefix = "WHISTLERBIOBLITZ:")

squamish <- digitized("Biodiversity_Squamish_checklist_2021_reports.csv")
bioblitz <- str_detect(squamish$`Collection/List`, "Bioblitz"); taylor <- squamish$`Collector/Source` == "T. Taylor"
take("Biodiversity_Squamish_2021", squamish %>% transmute(scientificName = Taxon, datasetName = "Biodiversity Squamish checklist", basisOfRecord = "HumanObservation",
    recordedBy = str_replace_all(recode(`Collector/Source`, "T. Taylor" = "Terry Taylor", "B. Brett" = "Bob Brett"), "/", "; "), eventDate = Date,
    locality = case_when(bioblitz | taylor ~ "Squamish Estuary", TRUE ~ "Baynes Island Ecological Reserve"), georeferenceVerificationStatus = "unable to georeference",
    bibliographicCitation = "Holm J (2021) Biodiversity Squamish checklist. Unpublished species list.",
    occurrenceRemarks = case_when(bioblitz ~ "BioBlitz of the Squamish Estuary, part of the Whistler BioBlitz of 2015", taylor ~ "report cited by the checklist", TRUE ~ "from the reserve's description by BC Parks, cited by the checklist")),
  "Biodiversity_Squamish_checklist_2021_reports.csv", prefix = "SQUAMISH2021:")

unesco <- digitized("UNESCO_2020_nomination_vascular_plants.csv") %>% mutate(date = "", place = "")
n <- nrow(unesco)
unesco <- counted("UNESCO_2020", unesco, "Scientific Name", "Scientific Name", "date", "place")
take("UNESCO_2020", unesco %>% transmute(scientificName = `Scientific Name`, vernacularName = `Common Name`, family = Family, datasetName = "Howe Sound Biosphere Region nomination, Appendix B",
    basisOfRecord = "MaterialCitation", georeferenceVerificationStatus = "unable to georeference",
    bibliographicCitation = "LGL Limited (2020) Vascular and Non-Vascular Plants, and Lichen/Fungi Species in the Howe Sound Biosphere Region. Appendix B of the nomination of the region as a UNESCO Biosphere Region.",
    occurrenceRemarks = paste0("entry of a species list compiled from other sources, not a sighting; period of its records: ",
      recode(`Period of Record from Area`, Present = "less than 50 years", Historic = "more than 50 years", Unknown = "unknown"))),
  "UNESCO_2020_nomination_vascular_plants.csv", read = n, prefix = "UNESCO2020:", leftOut = reasons("UNESCO_2020"))

# ---- Eliminate the records which repeat another, for all sources together, and write the file of each source ----

compared <- c("source", "datasetName", "institutionCode", "basisOfRecord", "occurrenceID", "catalogNumber", "recordNumber", "recordedBy", "eventDate", "locality", "verbatimIdentification", "decimalLatitude", "decimalLongitude")
all.records <- bind_rows(lapply(names(taken), function(s) cbind(source = s, taken[[s]]$x)[, compared]))
decision.table <- function(file) { x <- read_text_csv(file.path("../keys", file)); x[] <- lapply(x, blank); x }
repeated <- deduplicate(all.records, decision.table("source_precedence.csv"), decision.table("duplicate_decisions.csv"))
is.redundant <- seq_len(nrow(all.records)) %in% repeated$rows
write.csv(repeated$redundant, file.path(dig.dir, "duplicate_records.csv"), row.names = FALSE, na = "")
write.csv(repeated$possible, file.path(dig.dir, "possible_duplicates.csv"), row.names = FALSE, na = "")
print(repeated$redundant %>% count(source, keptSource, rule, name = "redundant"), row.names = FALSE)
message(nrow(repeated$redundant), " redundant records eliminated, ", nrow(repeated$possible), " possible duplicates kept, ", nrow(repeated$completed), " values taken from a repeat")

for (s in names(taken)) {
  t <- taken[[s]]
  own <- which(all.records$source == s)
  gain <- repeated$completed[repeated$completed$row %in% own, ]
  for (i in seq_len(nrow(gain))) {
    at <- match(gain$row[i], own)
    t$x[[gain$field[i]]][at] <- gain$value[i]
    t$x$occurrenceRemarks[at] <- joined(t$x$occurrenceRemarks[at], paste(c(eventDate = "date", recordedBy = "collector", locality = "locality")[[gain$field[i]]], "of its repeat,", gain$from[i]))
  }
  again <- is.redundant[all.records$source == s]
  aside <- !again & t$asideFor != ""
  if (any(aside)) left.out[[s]] <- bind_rows(left.out[[s]], data.frame(source = s, record = record_id(t$x), name = t$x$verbatimIdentification, eventDate = t$x$eventDate, locality = t$x$locality, reason = t$asideFor)[aside, ])
  write_one(s, t$x[!again & !aside, ], t$from, read = t$read, redundant = sum(again), leftOut = if (t$leftOut != "") t$leftOut else reasons(s), replaces = t$replaces)
}
write.csv(bind_rows(left.out), file.path(dig.dir, "records_left_out.csv"), row.names = FALSE, na = "")

# ---- Names to review ----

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
close_dumps(taxonomy)

index <- bind_rows(index) %>% arrange(source)
write.csv(index, file.path(dig.dir, "DarwinCore_sources.csv"), row.names = FALSE, na = "")
print(index %>% select(source, rowsRead, rowsRedundant, rowsLeftOut, recordsWritten), row.names = FALSE)
