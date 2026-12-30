# Script to consolidate records of the vascular plants of the Átl'ḵa7tsem/Howe Sound Biosphere Region
#
# Input:  ../records/digitized/DarwinCore/<source>_DwC.csv   one file for each source, with names already resolved by the
#                                                               taxon key: see write_one_DwC_file_per_source.R
#         the curated summary
#         ../keys/record_decisions.csv                             the curators' decisions on single records, with those which the
#                                                               reviewers make in ../keys/review_sheet_answered.csv
# Output: ../synthesized/Howe_Sound_vascular_plant_records_consolidated.csv   the records of taxa on the summary, and those
#                                                               identified to a species of which it has only infrataxa
#         ../synthesized/Howe_Sound_vascular_plant_records_not_on_summary.csv every other record, so that none is lost
#         ../keys/review_key.csv                                   the taxon key, and the names it and the summary do not have
#         ../keys/record_decisions_applied.csv                     what each decision on a record changed, or why it was not applied
#
#         ../keys/georeferences_to_review.csv                      the records flagged as requiring a georeference. To place one, add a decision
#                                                               'move' on its recordID to ../keys/record_decisions.csv: it then leaves this list
#
# Every source counts in its own right, even where its records may repeat those of another. Sources are listed, with what each
# file was made from, in ../records/digitized/DarwinCore_sources.csv. A new source is pooled once it is listed there.
#
# Decisions on single records are applied here, and nowhere else, so that the sources keep their records as they were. Each names
# its record by recordID: the occurrenceID, or else the catalogNumber, or else the recordNumber, which is unique among all of
# the records. What was changed is written in the remarks of the record. The actions are:
#   rename       identified as newValue, by identifiedBy, or else by who decided it; the former name is kept in
#                previousIdentifications
#   reject       set aside: kept among the records not on the summary, but counted for no taxon
#   planted      from a planting: a native taxon is nativeReintroduced there, and the website leaves the record out of the taxon's
#                extirpation probability
#   not planted  known to be wild, whatever is planted near it, or though its source has it as cultivated
#   move         at newValue, 'latitude, longitude'
#   redate       of newValue, a date as yyyy, yyyy-mm or yyyy-mm-dd
#   questionable its identification is in doubt: it still counts for its taxon, and the doubt is written in its identificationRemarks
#   note         nothing is changed
# A decision gives the name of its record too. It is not applied, and reported as open, if there is no such record
# or it has another name, e.g. if a source is refreshed and its records numbered anew.
#
# A record which its source has as cultivated, as iNaturalist does a captive observation, says so in degreeOfEstablishment. It needs no
# decision, and is treated as one from a planting is, unless it is decided here that it is not planted.
#
# Set relative paths (https://stackoverflow.com/questions/13672720/r-command-for-setting-working-directory-to-source-file-location-in-rstudio)
# With Rscript, run from this script's directory

if (requireNamespace("rstudioapi", quietly = TRUE) && rstudioapi::isAvailable()) setwd(dirname(rstudioapi::getActiveDocumentContext()$path))

library(dplyr)
library(stringr)

read_text <- function(file) {
  x <- read.csv(file, colClasses = "character", na.strings = character(), check.names = FALSE, encoding = "UTF-8")
  x[] <- lapply(x, function(v) ifelse(is.na(v), "", v))
  x
}

# The catalogue's columns are all Darwin Core terms, and its values those of Darwin Core's vocabularies. The website's scripts pass them on
# under the same names. A term is here only if some record has it, and nothing else here says the same: a taxon's conservation status is on the
# summary, and associatedReferences, in the files of the sources, repeats bibliographicCitation
fields <- c('scientificName','scientificNameAuthorship','taxonID','kingdom','phylum','class','order','family','genus','specificEpithet','infraspecificEpithet','taxonRank','institutionCode',
            'catalogNumber','datasetName','occurrenceID','recordedBy','recordNumber','fieldNumber','eventDate',
            'year','month','day','basisOfRecord','locality','locationRemarks','stateProvince','country','countryCode',
            'verbatimLatitude','verbatimLongitude','decimalLatitude','decimalLongitude','geodeticDatum','coordinateUncertaintyInMeters','georeferencedBy',
            'georeferencedDate','georeferenceVerificationStatus','georeferenceProtocol','georeferenceSources','georeferenceRemarks','habitat','verbatimElevation','occurrenceStatus',
            'samplingProtocol','occurrenceRemarks','individualCount','establishmentMeans','degreeOfEstablishment',
            'identifiedBy','identificationQualifier','identificationRemarks','informationWithheld','previousIdentifications','bibliographicCitation','verbatimIdentification')

# Pool the sources

summary <- read_text("../summaries/Tracheophyta_summary.csv")
sources <- read_text("../records/digitized/DarwinCore_sources.csv")

records <- bind_rows(lapply(seq_len(nrow(sources)), function(i)
  read_text(file.path("../records/digitized/DarwinCore", sources$file[i])) %>% mutate(source = sources$source[i]))) %>%
  filter(phylum == "Tracheophyta")
for (field in fields) records[[field]] <- if (field %in% names(records)) coalesce(records[[field]], "") else ""
taxon.key <- bind_rows(read_text("../keys/taxon_key_additions_2026-12-28.csv") %>% select(-basis) %>% mutate(Critical.Note = ""), read_text("../keys/vascular_plant_taxon_key_2024.csv")) %>%
  distinct(Taxon, .keep_all = TRUE)

# Read the decisions on records. They are made in this file alone, apart from the review of the names

# An iNaturalist observation, whose occurrenceID is its address, is named in the decisions by its number
records$recordID <- with(records, case_when(occurrenceID != "" ~ str_remove(occurrenceID, "^https?://www\\.inaturalist\\.org/observations/"), catalogNumber != "" ~ catalogNumber, TRUE ~ recordNumber))
stopifnot(records$recordID != "", !duplicated(records$recordID))

decisions <- read_text("../keys/record_decisions.csv")
kinds <- c(rename = "name", reject = "name", planted = "planting", `not planted` = "planting", move = "place", redate = "date", questionable = "doubt", note = "note")
decisions <- decisions %>% mutate(across(everything(), str_squish), kind = unname(kinds[action]),
                                  recordID = str_remove(recordID, "^https?://www\\.inaturalist\\.org/observations/"))
invalid <- decisions %>% filter(is.na(kind) | recordID == "" | name == "" | reason == "" | decidedBy == "" | !str_detect(date, "^\\d{4}-\\d{2}-\\d{2}$") |
  (action == "rename" & newValue == "") | (action == "redate" & !str_detect(newValue, "^\\d{4}(-(0[1-9]|1[0-2])(-(0[1-9]|[12]\\d|3[01]))?)?$")) |
  (action == "move" & !str_detect(newValue, "^(49|50)(\\.\\d+)?, ?-12[23](\\.\\d+)?$")))
if (nrow(invalid) > 0) stop("decisions on records which are incomplete or not valid: ", paste(invalid$recordID, invalid$action, collapse = "; "))
repeated <- decisions %>% filter(kind != "note") %>% count(recordID, kind) %>% filter(n > 1)
if (nrow(repeated) > 0) stop("more than one decision on the ", paste(repeated$kind, "of", repeated$recordID, collapse = "; "))

current <- function(name) { at <- match(name, taxon.key$Taxon); ifelse(!is.na(at) & taxon.key$Matched.Taxon[at] != "", taxon.key$Matched.Taxon[at], name) }
binomial <- function(name) str_extract(str_remove(name, " cf\\.?(?= )| sp\\.$"), "^\\S+( ×)?( \\S+)?")
# A decision on a record which was since eliminated as a repeat is one on the record which was kept
repeats <- read_text("../records/digitized/duplicate_records.csv")
kept.instead <- repeats$keptRecordID[match(decisions$recordID, repeats$recordID)]
of <- coalesce(match(decisions$recordID, records$recordID), match(kept.instead, records$recordID))
twice <- decisions$kind != "note" & !is.na(of)
if (any(duplicated(paste(of, decisions$kind)[twice]))) stop("more than one decision on one record, by way of its repeats")
same.name <- binomial(decisions$name) == binomial(records$scientificName[of]) | binomial(decisions$name) == binomial(records$verbatimIdentification[of]) |
  binomial(current(decisions$name)) == binomial(records$scientificName[of])
decisions <- decisions %>% mutate(
  source = coalesce(records$source[of], ""), was = "",
  problem = case_when(kind == "note" ~ "", is.na(of) ~ "no such record", !coalesce(same.name, FALSE) ~ paste0("the record is of ", records$scientificName[of]), TRUE ~ ""),
  applied = case_when(problem != "" ~ "no", kind == "note" ~ "note", TRUE ~ "yes"))

# Apply them, but for the plantings, which wait for the origin of the taxon. A doubt comes last, to stand beside any new name

add <- function(old, new, sep = "; ") ifelse(old == "", new, paste(old, new, sep = sep))
name.fields <- c("scientificName", "scientificNameAuthorship", "taxonID", "kingdom", "phylum", "class", "order", "family", "genus", "specificEpithet",
                 "infraspecificEpithet", "taxonRank")
set.aside <- rep(FALSE, nrow(records))
planting <- rep("", nrow(records))
for (i in which(decisions$applied == "yes")[order(decisions$kind[decisions$applied == "yes"] == "doubt")]) {
  r <- of[i]
  d <- decisions[i, ]
  says <- paste0("curator's decision for this record: ", ifelse(d$action == "reject", "DELETE", d$action), ": ", d$reason, " (", d$decidedBy, ", ", d$date, ")")
  if (d$action == "rename") {
    name <- current(d$newValue)
    decisions$was[i] <- records$scientificName[r]
    records$previousIdentifications[r] <- add(records$previousIdentifications[r], paste0(records$scientificName[r], ifelse(records$identifiedBy[r] == "", "", paste(" by", records$identifiedBy[r]))), " | ")
    # The rest of the name is that of another record of it, or else of its genus, for a name not reported before
    like <- match(name, records$scientificName)
    parts <- str_split_1(str_remove_all(name, "\\b(ssp|var)\\. "), " ")
    if (!is.na(like)) records[r, name.fields] <- records[like, name.fields] else {
      genus <- match(parts[1], records$genus)
      records[r, name.fields] <- list(name, "", coalesce(summary$ID[match(name, summary$Taxon)], ""), "Plantae", "Tracheophyta",
        coalesce(records$class[genus], ""), coalesce(records$order[genus], ""), coalesce(records$family[genus], ""), parts[1], coalesce(parts[2], ""), coalesce(parts[3], ""),
        case_when(str_detect(name, " ssp\\. ") ~ "subspecies", str_detect(name, " var\\. ") ~ "variety", length(parts) > 1 ~ "species", TRUE ~ "genus"))
    }
    records$identifiedBy[r] <- ifelse(d$identifiedBy == "", d$decidedBy, d$identifiedBy)
    records$identificationQualifier[r] <- ""
    records$identificationRemarks[r] <- add(records$identificationRemarks[r], says)
  } else if (d$action == "questionable") {
    records$identificationRemarks[r] <- add(records$identificationRemarks[r], says)
  } else if (d$action == "reject") {
    set.aside[r] <- TRUE
    records$identificationRemarks[r] <- add(records$identificationRemarks[r], says)
  } else if (d$action == "move") {
    decisions$was[i] <- str_remove(paste(records$decimalLatitude[r], records$decimalLongitude[r], sep = ", "), "^, $")
    # The position the source gave is kept as the verbatim one, unless it gave another as such
    if (records$verbatimLatitude[r] == "") records[r, c("verbatimLatitude", "verbatimLongitude")] <- records[r, c("decimalLatitude", "decimalLongitude")]
    records[r, c("decimalLatitude", "decimalLongitude")] <- as.list(str_split_1(d$newValue, ", ?"))
    records[r, c("coordinateUncertaintyInMeters", "georeferenceSources")] <- ""
    records$geodeticDatum[r] <- "not recorded"
    records$georeferencedBy[r] <- d$decidedBy
    records$georeferencedDate[r] <- d$date
    records$georeferenceProtocol[r] <- "placed by a curator"
    records$georeferenceVerificationStatus[r] <- "verified by data custodian"
    records$georeferenceRemarks[r] <- paste0(says, ifelse(decisions$was[i] == "", "", paste0("; formerly at ", decisions$was[i])))
  } else if (d$action == "redate") {
    decisions$was[i] <- records$eventDate[r]
    records$eventDate[r] <- d$newValue
    date <- c(as.integer(str_split_1(d$newValue, "-")), "", "")
    records[r, c("year", "month", "day")] <- as.list(date[1:3])
    records$occurrenceRemarks[r] <- add(records$occurrenceRemarks[r], paste0(says, ifelse(decisions$was[i] == "", "", paste0("; formerly dated ", decisions$was[i]))))
  } else {
    planting[r] <- d$action
    records$occurrenceRemarks[r] <- add(records$occurrenceRemarks[r], says)
  }
}

# Match them with the summary. Its own names with 'sp.' or 'cf.' are plain names in the records, with the rest in
# identificationQualifier: they are given here as the summary has them

plain <- str_squish(str_remove(summary$Taxon, " sp\\.$| cf\\.?(?= )"))
row <- match(records$scientificName, summary$Taxon)
row <- coalesce(row, ifelse(records$taxonID == summary$ID[match(records$scientificName, plain)], match(records$scientificName, plain), NA))

# A record identified to a species of which the summary has only infrataxa is kept at the species, rather than given one

species <- word(summary$Taxon, 1, 2)
rejected <- str_detect(records$identificationRemarks, "taxon key: |curator's decision for this source: ") & is.na(row)
of.species <- ifelse(is.na(row) & !rejected & records$taxonRank == "species", match(records$scientificName, ifelse(str_detect(summary$Taxon, " (ssp|var)\\. "), species, NA)), NA)

row[set.aside] <- NA
of.species[set.aside] <- NA
on.summary <- !is.na(row)
at.species <- !is.na(of.species)

records$scientificName[on.summary] <- summary$Taxon[row[on.summary]]
known <- on.summary | at.species

# The origin of a taxon is the summary's. A species has the origin of its infrataxa if they all share it

origin <- summary$Origin[row]
shared <- tapply(summary$Origin, species, function(o) if (n_distinct(o) == 1) o[1] else "")
origin[at.species] <- as.vector(shared[records$scientificName[at.species]])
before <- records$establishmentMeans
reintroduced <- planting != "not planted" & (before == "nativeReintroduced" | (planting == "planted" & coalesce(origin, "") == "native"))
records$establishmentMeans[reintroduced] <- "nativeReintroduced"
records$establishmentMeans <- ifelse(reintroduced | !known, records$establishmentMeans, origin)
# The summary's words for the origin of a taxon, as Darwin Core's vocabulary has them
records$establishmentMeans <- recode(records$establishmentMeans, exotic = "introduced", unlisted = "uncertain")

at <- which(decisions$applied == "yes" & decisions$kind == "planting")
cultivated <- records$degreeOfEstablishment == "cultivated"
decisions$was[at] <- ifelse(cultivated[of[at]], "cultivated", before[of[at]])
records$degreeOfEstablishment[cultivated & planting == "not planted"] <- ""

# Every record has an occurrenceID: that of its source, or else its number
records$occurrenceID <- ifelse(records$occurrenceID == "", records$recordID, records$occurrenceID)

# The records whose position is to be found by a curator
to.place <- records %>% filter(georeferenceVerificationStatus == "requires georeference", !set.aside) %>%
  select(recordID, source, institutionCode, catalogNumber, scientificName, recordedBy, recordNumber, eventDate, locality, verbatimElevation, georeferenceRemarks) %>% arrange(locality, recordID)
write.csv(to.place, "../keys/georeferences_to_review.csv", row.names = FALSE)

records <- records[, fields]

# Write the catalogue, ordered by taxon, and the records not in it

catalogue <- records[known, ]
others <- records[!known, ]
stopifnot(nrow(catalogue) + nrow(others) == sum(as.numeric(sources$vascularPlants)))

write.csv(catalogue[order(catalogue$scientificName), ], "../synthesized/Howe_Sound_vascular_plant_records_consolidated.csv", row.names = FALSE)
write.csv(others[order(others$scientificName), ], "../synthesized/Howe_Sound_vascular_plant_records_not_on_summary.csv", row.names = FALSE)

# Write the review key: names already in the key, including those with 'DELETE: <reason>' in Critical.Note, are not offered again

new.names <- setdiff(sort(unique(others$scientificName[!set.aside[!known]])), c(taxon.key$Taxon, str_remove(taxon.key$Taxon, " sp\\.$")))
write.csv(rbind(taxon.key, data.frame(Taxon = new.names, Matched.Taxon = rep("", length(new.names)), Critical.Note = rep("", length(new.names)))),
          "../keys/review_key.csv", row.names = FALSE)

# Write what became of each decision on a record

write.csv(decisions %>% select(recordID, source, name, action, newValue, was, reason, decidedBy, date, applied, problem),
          "../keys/record_decisions_applied.csv", row.names = FALSE)
if (any(decisions$applied == "no")) warning("decisions on records not applied: ", paste0(decisions$recordID, " (", decisions$problem, ")")[decisions$applied == "no"] %>% paste(collapse = "; "))

message(nrow(decisions), " decisions on records: ", sum(decisions$applied == "yes"), " applied, ", sum(set.aside), " records set aside")
message(nrow(to.place), " records require a georeference")
message(nrow(records), " records of ", nrow(sources), " sources, ", sum(records$degreeOfEstablishment == "cultivated"), " of them cultivated: ", sum(on.summary), " of taxa on the summary, ", sum(at.species),
        " at a species it has only infrataxa of, ", nrow(others), " not on it (", length(new.names), " names to review)")
