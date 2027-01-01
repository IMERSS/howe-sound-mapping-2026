# Write one Darwin Core file for each source of the region's plant records, by the rules of ../../scripts/take_sources.R, which is shared between the projects.
# Here are only this region's sources. Input: those digitized by digitize_*.R or by hand in ../records/digitized, and what is fetched from iNaturalist
# and GBIF into ../../big_data. Run from this script's directory, after the digitize_*.R scripts.

source("source_file_functions.R")
source("../../scripts/take_sources.R")

digitized <- function(file) read_text_table(file.path(dig.dir, file))

# ---- GBIF ----

datasets <- digitized("GBIF_datasets.csv")
# The code of each institution, which GBIF and the consortium write in several ways
institutions <- with(filter(read_text_table(sources.file), by == "institution"), setNames(institutionCode, name))
basis <- c(PRESERVED_SPECIMEN = "PreservedSpecimen", HUMAN_OBSERVATION = "HumanObservation", MATERIAL_SAMPLE = "MaterialSample", LIVING_SPECIMEN = "LivingSpecimen", OCCURRENCE = "Occurrence")
held_by <- function(x) source_of(datasets$datasetName[match(x$datasetKey, datasets$datasetKey)], x$institutionCode, sources.file)
day_only <- function(x) str_replace_all(x, "(\\d{4}-\\d{2}-\\d{2})T[0-9:.]+Z?", "\\1")

gbif_dwc <- function(x) {
  reported <- ifelse(x$verbatimScientificName == "", x$scientificName, x$verbatimScientificName)
  crop <- x$institutionCode == "CPNWH"
  # iNaturalist publishes an obscured observation with an uncertainty of the cell, over 20 km across, in which it has moved it
  obscured <- x$institutionCode == "iNaturalist" & coalesce(suppressWarnings(as.numeric(x$coordinateUncertaintyInMeters)), 0) >= 20000
  data.frame(scientificName = without_author(reported, x$taxonRank), verbatimIdentification = reported, class = x$class, order = x$order, family = x$family,
    datasetName = datasets$datasetName[match(x$datasetKey, datasets$datasetKey)], institutionCode = held_by(x)$institutionCode,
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
  asideFor = ifelse(gbif$datasetKey %in% datasets$datasetKey[datasets$datasetName == "Pl@ntNet automatically identified occurrences"], "identified by Pl@ntNet's image recognition alone", ""), into = held_by(gbif)$source)

ubc <- digitized("GBIF_2022_UBC_specimens.csv") %>% mutate(elevation = "")
take("GBIF_2022_UBC", gbif_dwc(ubc) %>% mutate(georeferenceRemarks = case_when(
    ubc$positionNow == "withdrawn" ~ "position of GBIF's download of 2022-12-14, since withdrawn by UBC", ubc$positionNow == "no longer on GBIF" ~ "position of GBIF's download of 2022-12-14, which no longer has this specimen",
    ubc$positionNow != "" ~ paste0("position of GBIF's download of 2022-12-14, which agrees with the locality; UBC now has it at ", str_replace(ubc$positionNow, " ", ", ")), TRUE ~ "")),
  "GBIF_2022_UBC_specimens.csv", asideFor = ubc$leftOut, into = held_by(ubc)$source)

# Specimens whose label places them in the region, and their herbarium outside it: counted, but not mapped until a curator has placed them
by.locality <- digitized("GBIF_2026_specimens_by_locality.csv")
take("GBIF_2026_by_locality", gbif_dwc(by.locality) %>% mutate(decimalLatitude = "", decimalLongitude = "", geodeticDatum = "", coordinateUncertaintyInMeters = "",
    georeferenceVerificationStatus = "requires georeference",
    georeferenceRemarks = paste0("curatorial note, 2026-12-28: position to be reviewed. The label places it at ", by.locality$place, ", within the region, but the herbarium's coordinates, ",
      by.locality$decimalLatitude, ", ", by.locality$decimalLongitude, ", are ", round(as.numeric(by.locality$metresOutside) / 1000, 1), " km outside it, so are left out")),
  "GBIF_2026_specimens_by_locality.csv", into = held_by(by.locality)$source)

# GBIF as it is now, by scripts/fetch_gbif.R: compared with the downloads above, for what is new and what has been identified anew
take_gbif()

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

take_inaturalist(formerly = "iNaturalist_Tracheophyta_Catalogue")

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

write_sources()
