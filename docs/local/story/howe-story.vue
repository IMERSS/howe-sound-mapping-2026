<fluid-import src="../../bioreportr/sfc/bioreportr-storyPage.vue"></fluid-import>
<!-- The story's data files, as its bioreportr.yaml names them - written by src/js/storyBuild.js -->
<fluid-import src="../../story/bioreportr-storyData.vue"></fluid-import>
<!-- The atlas's panel, tiles and tooltips, and the panes shared with the other bioReportR stories - In Memoriam, Lost
     Plants and Protected Areas - each rendering its section from its own template, see paneComponent in the front
     matter of content/story/Traces.Rmd, LostPlants.Rmd and Protected.Rmd -->
<fluid-import src="../../bioreportr/sfc/bioreportr-atlasPanel.vue"></fluid-import>
<fluid-import src="../../bioreportr/sfc/bioreportr-storyPageTraces.vue"></fluid-import>
<fluid-import src="../../bioreportr/sfc/bioreportr-storyPageLostPlants.vue"></fluid-import>
<fluid-import src="../../bioreportr/sfc/bioreportr-storyPageProtectedAreas.vue"></fluid-import>
<!-- The Regional Diversity pane, whose biogeoclimatic units are listed as chips - see content/story/Vascular_BEC.Rmd -->
<fluid-import src="howe-becPane.vue"></fluid-import>
<script>
"use strict";

// The story page of the Átl’ḵa7tsem/Howe Sound vascular plant report. Its atlas and the panes it shares with the other
// bioReportR stories are layers of the story page defined in static/bioreportr/sfc, given this story's settings here.
// Its paths are relative to the story page, served at /story/, whose panes are written by src/js/storyBuild.js into
// static/story
// noinspection ES6ConvertVarToLetConst // otherwise this is a duplicate on minifying
var howe = fluid.registerNamespace("howe");
fluid.registerNamespace("howe.story");

// Whether the map follows the filtered records - on every pane but History, whose map is fixed on the centre of the grid
// of all its records, set in scripts/Historical_analysis_mapbox.R, so that it holds still as the years advance
howe.story.followRecords = activePaneKey => activePaneKey !== "History";

// The predicates of the query description language by which a record is a sighting of its plant - all but the species
// list of the 2020 UNESCO nomination of the biosphere region, whose entries have neither date nor position. They remain among the records shown, but are not sightings: they count neither towards extirpation
// probability nor towards the history of a plant's records - as scripts/prepare_ultimate_list.R leaves them out
// of the EP of the summary
howe.story.sightingPredicates = [{not: {field: "datasetName", op: "contains", value: "Howe Sound Biosphere Region nomination"}}];

fluid.def("howe.story", {
    $layers: ["bioreportr.storyPage", "bioreportr.storyData", "bioreportr.atlasPanel", "bioreportr.storyPageTraces", "bioreportr.storyPageLostPlants",
        "bioreportr.storyPageProtectedAreas"],
    // The 2020 UNESCO nomination's species list is not a sighting - see howe.story.sightingPredicates
    sightingPredicates: howe.story.sightingPredicates,
    // The name by which the checklist has a record's taxon, kept for the R scripts - see scripts/prepare_obs.R
    darwinCoreTerms: {taxonName: ""},
    // The species of the Community Science pane, which open on the atlas, are those of the place and taxon of its panels
    // - see paneOverrides below
    inatSpeciesQuery: {place_id: 121270, taxon_id: 211194},
    // The one field of the curation history, the notes of the compiler of the checklist, written into the history by
    // scripts/prepare_curation_history.R - see the curation section of scripts/project.R
    curationHistorySources: [
        {field: "notes", source: "Andrew Simon", label: "Compiler's notes", cite: "Simon"}
    ],
    // The Download list panel names the story's whole area so, and its files so - see bioreportr-list.vue
    list: {
        $component: {
            areaName: "the whole Átl’ḵa7tsem/Howe Sound Biosphere Region",
            // The stem of each downloaded checklist's file name, in plain letters
            fileStem: "Flora-of-the-Howe-Sound-Biosphere"
        }
    },
    paneOverrides: {
        Traces: {
            visibleMap: true,
            // The timeline plays over dimmed satellite imagery - every other pane shares one pale base map
            satellite: true
        },
        Solow: {
            layers: ["reknitr.solowPaneHandler"]
        },
        TopContributions: {
            iNatPanels: [{
                taxon: {
                    id: 211194,
                    str: "Vascular plants"
                },
                place: {
                    id: 121270,
                    str: "howesound"
                },
                features: [{ // recentObservations
                    desc: "Recent vascular plant observations in the \xc1tl\u2019\u1e35a7tsem/Howe Sound Biosphere Region"
                }, { // commonTaxa
                    desc: "Most commonly reported vascular plants in the \xc1tl\u2019\u1e35a7tsem/Howe Sound Biosphere Region"
                }, { // favourites
                    desc: "Most favourited vascular plant observations in the \xc1tl\u2019\u1e35a7tsem/Howe Sound Biosphere Region"
                }, { // stats
                    desc: "Statistics of vascular plant observations in the \xc1tl\u2019\u1e35a7tsem/Howe Sound Biosphere Region"
                }]
            }]
        },
        History: {
            maxObsCountOverride: 5248,
            sliders: [{widgetId: "speciesPlot", animate: true, delay: 1000}]
        }
    },
    map: {
        $component: {
            // The History pane's map stays on its own view while its slider plays, rather than following each year's records
            zoomToObsBounds: "$compute:howe.story.followRecords({storyPage}.activePaneKey)"
        }
    }
});
</script>
