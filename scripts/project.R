# The settings, beyond its data files named in bioreportr.yaml and bioreportr-prep.yaml, of the Átl’ḵa7tsem/Howe Sound project read by the shared scripts of the bioReportR framework, such as
# scripts/intersectShapes.R and scripts/Protected_map_mapbox.R. This file is the project's own, and is not copied by
# copyFrameworkOut.sh

# The project's data files: those its story page reads, named in bioreportr.yaml, and those which only prepare them,
# named in bioreportr-prep.yaml
config <- c(yaml::read_yaml("bioreportr.yaml")$data, yaml::read_yaml("bioreportr-prep.yaml")$data)

project <- list(
  # The settings of scripts/prepare_ultimate_list.R, which builds the ultimate checklist and catalogue from the outputs of
  # workflow/ and the synthesis of the Átl’ḵa7tsem/Howe Sound Biodiversity Review in adfsimon-bioinfo, whose files are named
  # in bioreportr-prep.yaml
  ultimate = list(
    # Where adfsimon-bioinfo is checked out, relative to this project
    sourceRoot = "../adfsimon-bioinfo",
    # The records of a dataset which is a species list rather than sightings - the appendix of the 2020 UNESCO
    # nomination, whose entries have neither date nor position. They stay in the catalogue and are shown, but count in no
    # Solow analysis - the story counts them as no sightings either, by its sightingPredicates in
    # static/local/story/howe-story.vue
    listOnlyDatasets = "Howe Sound Biosphere Region nomination"
  ),
  # The source catalogue, whose records are labelled with the regions they fall in
  obsFile = file.path("tabular_data", config$catalogue),
  # The index of the shapes the records are intersected with - see spatial_data/vectors
  shapeIndexFile = file.path("tabular_data", config$shapeIndex),
  # Records with no genus are dropped too
  filterObs = function (obs) obs %>% filter(!is.na(genus)),
  # The observations which scripts/fetch_inaturalist.R fetches from iNaturalist: those within the place Howe Sound Proposed Biosphere Reserve,
  # from which the workflow takes those of the region. taxon is the iNaturalist id of the vascular plants, and file the name of the download in big_data
  inaturalist = list(queries = list(list(place_id = 137739)), taxon = 211194, file = "Howe_Sound_iNaturalist"),
  # The records which scripts/fetch_gbif.R fetches from GBIF: those within the region's boundary, or so near it as workflow/scripts/source_file_functions.R
  # keeps, and those which name the place
  gbif = list(boundary = "spatial_data/vectors/Howe_Sound", margin = 500, place = "Howe Sound", country = "CA", taxon = 7707728, file = "Howe_Sound_GBIF"),
  # What scripts/update_records.R runs to bring the site up to date, after workflow/run_workflow.R: the steps which prepare its data, in order,
  # and the panes whose text or maps follow it
  update = list(
    steps = c(
      "scripts/prepare_ultimate_list.R",
      "scripts/prepare_excluded_taxa.R", "scripts/prepare_set_aside_taxa.R", "scripts/prepare_excluded_taxa.R",
      "scripts/prepare_summary.R", "scripts/prepare_summary_final.R", "scripts/prepare_obs.R", "scripts/prepare_set_aside.R",
      "scripts/intersectShapes.R", "scripts/assign_reporting_status.R", "scripts/assign_conservation_status.R",
      "scripts/assign_accepted_names.R", "scripts/assign_reporting_status.R", "scripts/assign_conservation_status.R",
      "scripts/prepare_curation_history.R", "scripts/prepare_excluded_taxa.R", "scripts/write_penultimate_list.R"),
    panes = c("Traces", "Status", "LostPlants", "Solow", "TopContributions", "Protected", "History", "Vascular_BEC")),
  # The summary of the catalogue's taxa
  summaryFile = file.path("tabular_data", config$summary),
  # The columns of the checklist naming each taxon and giving its provincial and national statuses, read by
  # scripts/assign_conservation_status.R for any taxon which the BC CDC's rankings don't rank
  conservation = list(name = "taxonName"),
  # The settings of the curation history and of the taxa kept off the checklist, read by
  # scripts/prepare_curation_history.R and scripts/prepare_excluded_taxa.R. The notes of this project's checklist, and
  # the reasons of its review for setting taxa aside, are the compiler's own, unsigned, in one column each - so there
  # are no reviewers' initials to spell out and no reviewers to name. The working list is prepared from the review by
  # scripts/prepare_working_list.R
  # What workflow/run_workflow.R runs for this project beside the steps which every project has: the scripts which digitize its sources, those of a list
  # within the list side by side, and those together one after the other
  workflow = list(sources = list(list(
    c("workflow/scripts/digitize_GBIF.R", "workflow/scripts/digitize_CPNWH_vascular_plants.R"), "workflow/scripts/digitize_GBIF_specimens_by_locality.R",
    "workflow/scripts/digitize_UNESCO_2020_list.R", c("workflow/scripts/digitize_Whistler_BioBlitz_2015.R", "workflow/scripts/digitize_Biodiversity_Squamish_checklist.R")))),
  # The pooling of the workflow's records, by scripts/consolidate_records.R: the name of its files, the files of its taxon key, in workflow/keys,
  # the first to have a name deciding it, and the latitudes and longitudes to which a decision may move a record
  consolidation = list(
    name = "Howe_Sound",
    taxonKeys = c("review_sheet_answered.csv", "taxon_key_additions_2026-12-28.csv", "vascular_plant_taxon_key_2024.csv"),
    position = "^(49|50)(\\.\\d+)?, ?-12[23](\\.\\d+)?$"),
  curation = list(
    # The region as the review list names it
    region = "Átl’ḵa7tsem/Howe Sound",
    # The columns of the checklist naming each taxon, and giving its iNaturalist id
    nameColumn = "taxonName",
    idColumn = "linkTaxonID",
    # The one field of the history, as curationHistorySources in howe-story.vue names it, from the checklist's notes
    history = list(notes = "notes"),
    expandInitials = character(0),
    reviewedBy = NULL,
    reviewers = c(),
    automatic = c(),
    # The flags of the working list by which the review excludes a taxon, each with the label shown for it
    flags = c(is_doubtful = "doubtful", is_persisting_or_waif = "persisting or waif", is_planted = "planted")
  ),
  # The settings of the Protected Areas pane's map and summaries, read by scripts/Protected_map_mapbox.R
  protected = list(
    # The categories of protected area, in the order of precedence of scripts/prepare_protected_areas.R, coloured from
    # the site's own: its blue, sand and purple, softened greens and teal, set on the dark satellite base - with muted
    # tones for the land-use designations and other effective conservation measures which the region has besides
    palette = data.frame(
      category = c("Ecological reserve", "Protected area", "Provincial park", "Conservancy", "Migratory bird sanctuary",
                   "Wildlife management area", "Wildlife habitat area", "Old growth management area", "Wildland zone",
                   "Other effective conservation measure", "Private conservation land"),
      color = c("#decb90", "#5a96d2", "#8cc084", "#4fae98", "#9fd0e0",
                "#7c86c9", "#b6c7e8", "#c2a878", "#9fb28a",
                "#c9c2b0", "#a593d8")
    ),
    # Each category in the plural, as it opens a sentence
    categoryPlural = c("Ecological reserve" = "Ecological reserves", "Protected area" = "The protected area",
      "Provincial park" = "Provincial parks", "Conservancy" = "The conservancy",
      "Migratory bird sanctuary" = "The migratory bird sanctuary", "Wildlife management area" = "The wildlife management area",
      "Wildlife habitat area" = "Wildlife habitat areas", "Old growth management area" = "Old growth management areas",
      "Wildland zone" = "The Sea to Sky wildland zones",
      "Other effective conservation measure" = "Other effective conservation measures",
      "Private conservation land" = "Private conservation lands"),
    # The biosphere region's boundary, framing the study area
    boundary = function () mx_read("spatial_data/vectors/Howe_Sound"),
    view = list(lon = -123.2194, lat = 49.66076, zoom = 8.5),
    # The wording of the summaries, where it is not the default - see default.text in scripts/Protected_map_mapbox.R
    text = list(
      overview = function (v) str_glue("Of the {v$stats$species} native vascular plants known from the region, ",
        "{v$stats$protected} ({v$stats$protected.percent}%) have been recorded in at least one protected or ",
        "conserved area, from provincial parks and ecological reserves to old growth management areas and private ",
        "conservation lands. The remaining {v$stats$unprotected} are so far known only from outside protected areas."),
      kbas = function (v) str_glue("Key Biodiversity Areas mark the places that matter most for the persistence of species and ",
        "ecosystems. The region holds {v$published} published Key Biodiversity Areas, identified chiefly for the birds that ",
        "gather in Howe Sound and along the Squamish River. {v$stats$kba} of the region's ",
        "{v$stats$species} native vascular plants ({v$percent(v$stats$kba)}%) have been recorded within them.")
    )
  )
)
