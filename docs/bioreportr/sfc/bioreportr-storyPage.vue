<fluid-import src="bioreportr-pageFragment.vue"></fluid-import>
<fluid-import src="bioreportr-sectionTab.vue"></fluid-import>
<fluid-import src="bioreportr-storyPane.vue"></fluid-import>
<fluid-import src="bioreportr-dataPane.vue"></fluid-import>
<fluid-import src="bioreportr-storyMap.vue"></fluid-import>
<fluid-import src="bioreportr-statusFilter.vue"></fluid-import>
<fluid-import src="bioreportr-checklistStatusFilter.vue"></fluid-import>
<fluid-import src="bioreportr-recordFilters.vue"></fluid-import>
<fluid-import src="bioreportr-recordAndTaxaReporter.vue"></fluid-import>
<fluid-import src="bioreportr-storyPageCuration.vue"></fluid-import>
<fluid-import src="%imerss-bioinfo/src/client/sfc/filters/hortis-standardFilterControls.vue"></fluid-import>
<fluid-import src="%imerss-bioinfo/src/client/sfc/core/hortis-standardChecklist.vue"></fluid-import>
<fluid-import src="%imerss-bioinfo/src/client/sfc/components/hortis-dataTable.vue"></fluid-import>
<fluid-import src="%imerss-bioinfo/src/client/sfc/components/hortis-resizeBar.vue"></fluid-import>
<fluid-import src="bioreportr-solowRadius.vue"></fluid-import>
<fluid-import src="bioreportr-solowTaxonInfo.vue"></fluid-import>
<fluid-import src="bioreportr-solowTaxa.vue"></fluid-import>
<fluid-import src="bioreportr-curationPane.vue"></fluid-import>
<!-- The iNaturalist panels of the Community Science pane -->
<script src="%@imerss/inat-components/dist/standalone.min.js" fluid-client data-fl-scope="global"></script>
<script src="%papaparse/papaparse.min.js" data-fl-scope="global"></script>
<script src="%pako/dist/pako_inflate.min.js" data-fl-scope="global"></script>
<script src="%imerss-bioinfo/src/client/js/i6/vizPackage.js"></script>
<script src="%imerss-bioinfo/src/client/js/i6/qdl.js"></script>
<script src="%imerss-bioinfo/src/client/js/i6/imerss-core.js"></script>
<script src="%imerss-bioinfo/src/client/js/i6/filters.js"></script>
<script src="%imerss-bioinfo/src/client/js/i6/imerss-plants.js"></script>
<script src="%imerss-bioinfo/src/client/js/i6/blitz.js"></script>
<script src="%imerss-bioinfo/src/client/js/i6/hashManager.js"></script>
<script src="../js/story.js"></script>
<script src="../js/solow.js"></script>
<style src="https://cdn.jsdelivr.net/npm/@mdi/font@2.0.46/css/materialdesignicons.min.css"></style>
<style src="%imerss-bioinfo/src/client/css/imerss-core.css"></style>
<style src="%imerss-bioinfo/src/client/css/imerss-i6.css"></style>
<script>
"use strict";

// The story page of a bioReportR project - its panes, knitted from R Markdown, each shown beside a map of the
// observations and the filters and checklist of the visualisation. A project hosts it on an element bearing
// fluid-layers, together with a layer of its own configuring its data and panes. The pane shown and the region selected
// are held in the URL's hash, by referring to the global {hashManager} - see hashManager.js in imerss-bioinfo. The hash
// is decoded before anything is rendered, so that the pane the URL names is the first and only one shown. When the page
// is rendered statically there is no URL, and nothing depending on the pane is rendered until the page boots
fluid.def("bioreportr.storyPage", {
    // Community curation of the taxa and records - see bioreportr.storyPageCuration - and the filters of the records which
    // every story shares - see bioreportr.recordFilters
    $layers: ["hortis.vizLoader", "bioreportr.storyPageCuration", "bioreportr.recordFilters"],
    // vizFile: String - the story's columnar data package, holding its observations, taxa and region indirection, named
    // in its bioreportr.yaml and supplied by the layer bioreportr.storyData, which src/js/storyBuild.js writes from it
    // The page is rendered statically from its real data, so that its static rendering shows that data, and holds the
    // results of the queries of its startup - see hortis.queryCache in imerss-bioinfo
    // The directory holding the material written by storyBuild.js, relative to the page and ending in /
    storyBase: "",
    // Map of pane key to settings overriding those of its front matter - see bioreportr.storyPage.paneSettings
    paneOverrides: {},
    gridResolution: 1000,
    // The id of a <template> element of the page holding the site's navigation, rendered above the story
    siteNavTemplateId: "site-subnav",
    paneRecords: "$compute:fluid.fetchJSON({self}.panesUrl)",
    panesFile: "panes.json",
    panesUrl: "$compute:bioreportr.storyPane.url({self}.storyBase, {self}.panesFile)",
    mapData: "$compute:fluid.fetchJSON({self}.mapDataUrl)",
    mapDataFile: "mapData.json",
    mapDataUrl: "$compute:bioreportr.storyPane.url({self}.storyBase, {self}.mapDataFile)",
    panes: "$compute:bioreportr.storyPage.paneSettings({self}.paneRecords, {self}.paneOverrides)",
    // The key of the pane chosen, held in the URL - undefined if none is chosen, when the first is shown
    selectedPaneKey: "{hashManager}.hash.pane",
    activePaneKey: "$compute:bioreportr.storyPage.activePaneKey({self}.selectedPaneKey, {self}.panes)",
    activePane: "$compute:bioreportr.storyPage.activePane({self}.panes, {self}.activePaneKey)",
    // Each pane which has been shown, by key - a pane whose derivations are costly, e.g. the Traces' timeline, derives
    // them only once it is first shown, so that the page is revealed without waiting for those of panes not yet seen
    activatedPanes: "$compute:bioreportr.storyPage.activatedPanes({$oldValue}, {self}.activePaneKey)",
    // The move from the pane last shown to the active one
    paneTransition: "$compute:bioreportr.storyPage.paneTransition({$oldValue}, {self}.activePaneKey)",
    // A record, taxon, drawn area, map cell, region or group of species selected in one pane is cleared on moving to another
    clearRecordOnPaneChange: "$effect:bioreportr.storyPage.clearRecordOnPaneChange({self}, {self}.paneTransition)",
    // The id of a record selected together with a move to another pane, which is kept as the pane changes, e.g. on
    // opening the curation of a record - see bioreportr.curation.openRecord
    keepRecord: {$transient: null},
    // true whilst a move to another pane is made together with the choice of a taxon, e.g. by the speech bubble of the
    // curation pane, which is kept - see bioreportr.curation.open. Any other move to the curation pane, e.g. by its
    // tab, opens it on its landing page, with the checklist from which to choose, rather than on a taxon chosen in
    // another pane
    keepTaxon: {$transient: false},
    classes: "$compute:bioreportr.storyPage.classes({self}.activePane, {self}.checklist.search.filterState, {self}.map.recordSelector.filterState)",
    // The classes as the template renders them - each empty while it can't yet be known, e.g. while the page is rendered
    // statically, where there is no URL to name the pane - so that the fixed classes beside them, which lay out the
    // page's columns, are rendered from the first, and the main resize bar stands where it will stay
    renderedClasses: "$compute:bioreportr.storyPage.renderedClasses({self})",
    selectPane: "$method:bioreportr.storyPage.selectPane({self}, {0}:paneKey)",
    // The reporting status chosen in the status filter, or in the legend of a map coloured by status, held in the URL
    selectedStatus: "{hashManager}.hash.status",
    // The year to which the user moved the timeline of a pane, held in the URL
    timelineYear: "{hashManager}.hash.year",
    // The region selected on the map or its legend, held in the URL - undefined if none is selected
    selectedRegion: "{hashManager}.hash.region",
    selectRegion: "$method:bioreportr.storyPage.selectRegion({self}, {0}:region)",
    // The columns of the region indirection table whose regions may be selected on the map, to filter the records - a category
    // of protected area, or all the KBAs, is matched through rows of that table giving each area or KBA the label of its
    // group, see GroupField in scripts/intersectShapes.R
    regionFilterFieldNames: ["BEC", "ProtectedArea", "KBA"],
    regionFilter: {
        $component: {
            $layers: "hortis.obsFilter",
            filterState: "{storyPage}.selectedRegion",
            filterSummary: "$compute:hortis.collectorFilter.summarise({self}.filterState, {self}.filterName)",
            filterName: "Region",
            predicates: `$compute:bioreportr.regionSelectionPredicates({self}.filterState, {storyPage}.regionIndirectionRows,
                {storyPage}.regionFilterFieldNames)`,
            reset: "$method:bioreportr.storyPage.selectRegion({storyPage}, {self}.noRegion)",
            noRegion: null
        }
    },
    siteNav: {
        $component: {
            $layers: "bioreportr.pageFragment",
            templateId: "{storyPage}.siteNavTemplateId"
        }
    },
    sectionTabs: {
        $component: {
            $layers: "bioreportr.sectionTab",
            $for: {
                source: "{storyPage}.panes",
                valueAs: "pane"
            }
        }
    },
    storyPanes: {
        $component: {
            $layers: "bioreportr.storyPane",
            $for: {
                source: "{storyPage}.panes",
                valueAs: "pane"
            }
        }
    },
    dataPanes: {
        $component: {
            $layers: "bioreportr.dataPane",
            $for: {
                source: "{storyPage}.panes",
                valueAs: "pane"
            }
        }
    },
    obsFilters: {
        $component: {
            $layers: "hortis.obsFilters"
        }
    },
    filteredObs: "{self}.obsFilters.allOutput",
    // Whether the story's records include those of the taxa kept off its checklist - see scripts/prepare_set_aside.R. Told
    // from the records themselves, rather than from excludedTaxaFile, which a story may name for its Lost Plants gallery alone
    hasSetAside: "$compute:bioreportr.storyPage.hasSetAside({self}.pkg)",
    // The checklist statuses of the records shown, beside the list's own, held in the URL - see
    // bioreportr.checklistStatusFilter
    checklistStatuses: "{hashManager}.hash.listing",
    checklistStatusFilter: {
        $component: {
            $layers: "bioreportr.checklistStatusFilter"
        }
    },
    // The records of the list's own taxa, from which everything counted of the flora is counted, e.g. the totals of
    // records - those of the taxa kept off the list are shown only when they are chosen through the filter above
    listedPredicates: "$compute:bioreportr.storyPage.listedPredicates({self}.hasSetAside)",
    allObs: "$compute:bioreportr.storyPage.listedObs({self}.pkg, {self}.listedPredicates)",
    // Every record, of the taxa kept off the list too - from which the panel of a taxon chosen draws its records, so
    // that one kept off the list shows its own
    everyObs: "$compute:hortis.selectAllObs({self}.pkg)",
    // The records of the checklist statuses the pane shown honours - the list's own alone, unless another status is
    // chosen on a pane which honours it - the total of which the records shown are counted
    shownStatusObs: "$compute:bioreportr.storyPage.listedObs({self}.pkg, {self}.checklistStatusFilter.predicates)",
    taxaFromObs: "$compute:hortis.taxaFromObs({self}.pkg, {self}.filteredObs, {self}.taxa.rowById)",
    // The classes of the filter panel hiding the filters not shown on the pane shown, whose own templates replace the
    // panel's slots for them - see bioreportr.storyPage.hiddenFilterClasses
    hiddenFilterClasses: "$compute:bioreportr.storyPage.hiddenFilterClasses({self}.paneFilters, {self}.activePaneKey)",
    statusFilter: {
        $component: {
            $layers: "bioreportr.statusFilter",
            isActive: "$compute:bioreportr.storyPage.filterShown({storyPage}.paneFilters, {self}.filterName, {storyPage}.activePaneKey, {storyPage}.activePane.visibleFilters)"
        }
    },
    map: {
        $component: {
            $layers: "bioreportr.storyMap"
        }
    },
    checklist: {
        $component: {
            $layers: "hortis.standardChecklist",
            label: "Plants",
            rootId: "47126", // Plantae
            decorate: "bioreportr.checklistDecoration",
            acceptRow: "bioreportr.acceptChecklistRow",
            // In Living Data the search offers the taxa kept off the list too, marked by their status - see
            // bioreportr.checklistStatusFilter.searchRows
            search: {
                $component: {
                    rows: `$compute:bioreportr.checklistStatusFilter.searchRows({checklist}.idToEntry, {storyPage}.taxa.allRows,
                        {storyPage}.activePaneKey, {storyPage}.checklistStatusFilter.curationPane)`,
                    queryAutocomplete: "$method:bioreportr.searchTaxa({self}.rows, {0}:query, {1}:callback, {self}.maxSuggestions)",
                    renderSuggestion: "bioreportr.checklistStatusFilter.suggestion"
                }
            }
        }
    },
    recordReporter: {
        $component: {
            $layers: "bioreportr.recordAndTaxaReporter",
            filtered: "{vizLoader}.finalFilteredObs",
            // Of the checklist statuses shown, so that a choice of the taxa kept off the list counts them in the total
            all: "{storyPage}.shownStatusObs",
            taxa: "{vizLoader}.taxaFromObs",
            rowById: "{vizLoader}.taxa.rowById"
        }
    },
    filterControls: {
        $component: {
            $layers: "hortis.standardFilterControls",
            label: ""
        }
    },
    // The columns of the tables of records, as for hortis.dataTable, ordered to bring forward what helps in finding the plant
    // again and in assessing the record - the rest of each record's fields are in the download of the records. Each is the
    // Darwin Core term for it, as in every project's records, and is shown if the project's records have it
    recordColumns: [
        {key: "eventDate", label: "Date", formatter: "bioreportr.formatDate"},
        {key: "scientificName", label: "Taxon"},
        // Where to look: the place named, its position and how far from it the plant may be, and the elevation
        {key: "locality", label: "Locality"},
        {key: "decimalLatitude", label: "Latitude"},
        {key: "decimalLongitude", label: "Longitude"},
        {key: "coordinateUncertaintyInMeters", label: "Uncertainty (m)"},
        {key: "verbatimElevation", label: "Elevation"},
        // Who found it, and the evidence for it - a specimen, an observation or a list - by which it may be checked
        {key: "recordedBy", label: "Recorder"},
        {key: "basisOfRecord", label: "Record type"},
        {key: "datasetName", label: "Source"},
        {key: "institutionCode", label: "Institution"},
        {key: "catalogNumber", label: "Catalogue no."},
        // Whether it was planted or escaped, by which a find may be weighed
        {key: "establishmentMeans", label: "Establishment"},
        {key: "degreeOfEstablishment", label: "Cultivated"},
        {key: "occurrenceID", label: "Occurrence ID"}
    ],
    // The Darwin Core terms under which a download of records gives the fields which the data holds under other names, since
    // imerss-bioinfo and the R scripts read them by those - or "" for a field of use to a project's scripts alone
    darwinCoreTerms: {iNaturalistTaxonId: "taxonID"},
    heldRecordColumns: "$compute:bioreportr.storyPage.heldColumns({self}.recordColumns, {self}.pkg)",
    obsTable: {
        $component: {
            $layers: "hortis.dataTable",
            // The rows are read from the data package only as they are shown, and again once their dates are held in full
            rows: "$compute:hortis.selectionRowSource({vizLoader}.pkg, {vizLoader}.finalFilteredObs, {storyPage}.datesInFull)",
            columns: "{storyPage}.heldRecordColumns",
            // Clicking a record shows its marker alone on the map - see hortis.libreMap.recordSelector
            rowSelectable: true,
            selectedRow: "{storyPage}.map.recordSelector.selectedRow",
            selectRow: "$method:hortis.libreMap.recordSelector.select({storyPage}.map.recordSelector, {0}:row)"
        }
    },
    // The buttons beside the tables of records clearing the record selected in them, disabled whilst there is none
    noRecordSelected: "$compute:bioreportr.storyPage.noRecordSelected({self}.map.recordSelector.filterState)",
    resetRecord: "$method:hortis.libreMap.recordSelector.reset({self}.map.recordSelector)",
    // Shows the title of any element of the page in a styled tooltip of its own, in place of the browser's
    titleTooltips: {
        $component: {
            $layers: "hortis.titleTooltips"
        }
    },
    // The panel of records beneath the map opens and closes as an accordion, its header naming the filters narrowing it
    recordsCollapsed: true,
    toggleRecords: "$method:bioreportr.storyPage.toggle({self}, recordsCollapsed)",
    // Each filter which may narrow the records, with a function describing its state - see bioreportr.recordsFilterDescribers
    recordsLabel: `$compute:bioreportr.storyPage.recordsLabel({self}.taxa.rowById, {self}.checklist.search.filterState, {self}.selectedStatus,
        {self}.selectedRegion, {self}.collectorFilter.filterState, {self}.map.gridSelector.filterState, {self}.map.polygonDraw.filterState)`,
    // A panel showing the taxon chosen in a pane, above the records - empty unless a project supplies its markup
    taxonPanel: {
        $component: {
            $layers: "hortis.verbatimSlot",
            markup: ""
        }
    },
    taxonPanelVisible: false,
    // Handles a click within the taxon panel, e.g. on an action it offers - see bioreportr.atlas.panelClick
    taxonPanelClick: "$method:fluid.identity({0}:event)",
    // Further classes of the left pane, holding the map and data panes, e.g. to give a pane's map the whole column
    leftPaneClass: "",
    // Map of pane key to markup shown in the pane's data pane in place of the map, e.g. a gallery
    paneMarkup: {},
    // Map of the class of an empty element of a pane's section to the markup to be placed within it
    sectionInserts: {},
    // Handles a click within a pane's section or data pane, e.g. on markup supplied in paneMarkup or sectionInserts
    paneClick: "$method:fluid.identity({0}:event)",
    // The extirpation risk analysis, shown by a pane whose settings have visibleSolow - see solow.js
    // It always runs over the period of the records - see bioreportr.recordFilters
    solowParams: "$compute:bioreportr.storyPage.solowParams({self}.recordPeriod)",
    // The columns of the analysis's table of taxa, as for hortis.dataTable - what a searcher needs to choose a plant to look
    // for: what it is, its extirpation probability, whether it has been seen recently, and how many of its records there are and
    // can't be mapped. Its rank, introduction status and evidence are chosen by the filters instead. The probability, the
    // point of the pane, follows the name, so that it is seen in the narrow column without scrolling; the common name,
    // which the plant's panel gives too, comes last
    taxonColumns: [
        {key: "scientificName", label: "Taxon name"},
        {key: "solow_EP", label: "EP"},
        {key: "reportingStatus", label: "Status", formatter: "bioreportr.atlas.formatStatus"},
        {key: "n_obs", label: "Records"},
        {key: "n_unmapped", label: "Unmapped", formatter: "bioreportr.formatUnmapped"},
        {key: "commonName", label: "Common name"}
    ],
    // The taxa of the summary with their counts of records with and without coordinates
    summaryTaxa: "$compute:bioreportr.summaryTaxaRows({self}.taxa.allRows)",
    annotatedTaxa: "$compute:bioreportr.annotateGeoref({self}.summaryTaxa, {self}.pkg)",
    // The pane opens on whichever species is at the top of its list, with the map fitted to its records
    solowShown: "$compute:bioreportr.storyPage.isActive({self}.activePaneKey, Solow)",
    selectTopSpecies: "$effect:bioreportr.storyPage.selectTopSpecies({self}, {self}.solowShown, {self}.loaded, {self}.solowTaxa.taxaTable.displayRows)",
    // true once it has been opened on its top species - see bioreportr.storyPage.selectTopSpecies
    topSpeciesSelected: {$transient: false},
    // That species, unless the URL named another
    openingPlant: {$transient: null},
    // The id of the plant chosen in the pane, held in the URL - undefined whilst it is the one the pane opened on
    selectedPlant: "{hashManager}.hash.plant",
    holdPlant: "$effect:bioreportr.storyPage.holdPlant({self}, {self}.solowShown, {self}.solowTaxa.selectedTaxon)",
    restorePlant: "$effect:bioreportr.storyPage.restorePlant({self}, {self}.selectedPlant)",
    // What is shown has an address of its own, so that it is shared with its own title and picture - see bioreportr.share
    // The records shown and the plants of the lists are named so that the address follows them as they settle
    showShareAddress: {
        $effect: {
            func: "bioreportr.share.showAddress",
            args: ["{self}", "{hashManager}.window", "{hashManager}.hash", "{self}.loaded", "{self}.finalFilteredObs",
                "{self}.solowTaxa.taxaTable.displayRows", "{self}.map.recordSelector.selectedRow"],
            debounce: 250
        }
    },
    solowTaxa: {
        $component: {
            $layers: "bioreportr.solowTaxa",
            filterRecords: "{storyPage}.taxaFilterRecords",
            columns: "{storyPage}.taxonColumns",
            taxaFilters: {
                $component: {
                    allInput: "{storyPage}.annotatedTaxa"
                }
            }
        }
    },
    solowRadius: {
        $component: {
            $layers: "bioreportr.solowRadius"
        }
    },
    solowTaxonObs: "$compute:bioreportr.solowObsForTaxon({self}.pkg, {self}.solowTaxa.selectedTaxon)",
    // The same records as they are listed, with their dates in full
    solowListedObs: "$compute:bioreportr.recordsInFull({self}.pkg, {self}.solowTaxonObs, {self}.datesInFull)",
    // The annotations of records the project keeps, e.g. of planted populations, as a CSV file relative to the story page,
    // if it has any - records they suspend from the calculation of extirpation probability are left out of the populations
    recordAnnotationsFile: null,
    // The taxa kept off the list by the curation workflow, shown by the Lost Plants gallery - see bioreportr-lostPlantsPane.vue
    excludedTaxaFile: null,
    // The lost plants found again since the search for them began, marked so in the Lost Plants gallery - see
    // scripts/prepare_rediscovered.R and bioreportr.lostPlants.select
    rediscoveredFile: null,
    // The settings of the settings section of the project's bioreportr.yaml, which its R scripts read too, with their
    // defaults - see bioreportr.storyBuild.writeStoryData. Whether the Protected Areas pane keeps only the records
    // which can be mapped - see bioreportr.protectedAreas
    protectedMappedOnly: false,
    // The year from which a record counts as recent - the baseline of sightings, from which a plant counts as confirmed.
    // A project may give its own as recentYear in the settings of its bioreportr.yaml, read by its R scripts too
    recentYear: 2000,
    recordAnnotations: "$compute:bioreportr.loadRecordAnnotations({self}.recordAnnotationsFile)",
    solowEPObs: "$compute:bioreportr.solowObsForEP({self}.solowTaxonObs, {self}.recordAnnotations)",
    solowTaxonInfo: {
        $component: {
            $layers: "bioreportr.solowTaxonInfo",
            taxon: "{storyPage}.solowTaxa.selectedTaxon",
            taxonObsRows: "{storyPage}.solowListedObs"
        }
    },
    solowHasTaxon: "$compute:hortis.isValue({self}.solowTaxa.selectedTaxon)",
    // A panel of the taxon chosen for the extirpation risk analysis, which a project may supply in place of the standard
    // solowTaxonInfo, e.g. the same panel as its atlas shows - empty unless it does
    solowTaxonPanel: {
        $component: {
            $layers: "hortis.verbatimSlot",
            markup: ""
        }
    },
    solowHasPanel: "$compute:bioreportr.storyPage.hasMarkup({self}.solowTaxonPanel.markup)",
    // The records of the chosen taxon, most recent first, since the last known sightings are the best guide to where to look
    solowRecordsTable: {
        $component: {
            $layers: "hortis.dataTable",
            rows: "{storyPage}.solowListedObs",
            columns: "$compute:bioreportr.withoutColumn({storyPage}.heldRecordColumns, scientificName)",
            sortable: true,
            sortColumn: "eventDate",
            sortDirection: -1,
            rowSelectable: true,
            selectedRow: "{storyPage}.map.recordSelector.selectedRow",
            selectRow: "$method:hortis.libreMap.recordSelector.select({storyPage}.map.recordSelector, {0}:row)"
        }
    },
    solowRecordsCollapsed: true,
    toggleSolowRecords: "$method:bioreportr.storyPage.toggle({self}, solowRecordsCollapsed)",
    downloadSolowRecords: "$method:bioreportr.storyPage.downloadTaxonObs({self}.solowTaxa.selectedTaxon, {self}.solowListedObs, {self}.regionIndirectionRows, {self}.darwinCoreTerms)",
    solowClusters: "$compute:bioreportr.solow.clusters({self}.solowEPObs, {self}.solowRadius.radius, {self}.solowParams)",
    solowMapLayer: {
        $component: {
            $layers: "bioreportr.solowMapLayer",
            clusters: "{storyPage}.solowClusters",
            solowRadius: "{storyPage}.solowRadius.radius",
            visible: "{storyPage}.activePane.visibleSolow"
        }
    },
    // The bars between a taxon panel and the records beneath it, shown by CSS only while both are visible
    solowRecordsResizeBar: {
        $component: {
            $layers: "hortis.resizeBar",
            axis: "vertical",
            minBefore: 120,
            minAfter: 96
        }
    },
    taxonPanelResizeBar: {
        $component: {
            $layers: "hortis.resizeBar",
            axis: "vertical",
            minBefore: 120,
            minAfter: 96
        }
    },
    // The bars dividing the map from the data pane beneath it, the map and data from the story, and the panes of the
    // story from the filters beneath them
    mapResizeBar: {
        $component: {
            $layers: "hortis.resizeBar",
            axis: "vertical"
        }
    },
    mainResizeBar: {
        $component: {
            $layers: "hortis.resizeBar",
            axis: "horizontal"
        }
    },
    contentResizeBar: {
        $component: {
            $layers: "hortis.resizeBar",
            axis: "vertical"
        }
    },
    // true once the observations shown are the real ones - a rendering from placeholder data, e.g. by a static build
    // of the page, marks the page as loading until the real data has loaded
    loaded: "$compute:bioreportr.storyPage.loaded({self}.finalFilteredObs, {self}.isPlaceholder)",
    // Becomes true once the page is loaded and has rendered what it derives from its genuine data, which it does over
    // several tasks - the page's material is hidden until then, see layouts/story/baseof.html
    revealed: false,
    reveal: "$effect:bioreportr.storyPage.reveal({self}, {self}.loaded, {self}.map.map, {global})",
    revealLater: "$effect:bioreportr.storyPage.revealLater({self}, {self}.loaded, {global})",
    // Becomes true once the dates of the records are held in full - whatever shows a date refers to it, so as to read it again
    datesInFull: false,
    detailedPkg: "$compute:bioreportr.storyPage.loadDates({self}, {self}.revealed)",
    markDatesInFull: "$effect:bioreportr.storyPage.markDatesInFull({self}, {self}.detailedPkg)",
    filtersCollapsed: true,
    // Closes the menu of any search box which opens while the box hasn't the focus - as each does when a taxon is
    // chosen otherwise than through it, e.g. in the checklist, whose name is then written into the box - see
    // bioreportr.storyPage.bindAutocompleteMenus
    autocompleteMenus: {
        $bindable: {
            bind: "bioreportr.storyPage.bindAutocompleteMenus({global})",
            unbind: "bioreportr.unbind({boundValue})"
        }
    },
    toggleFilters: "$method:bioreportr.storyPage.toggleFilters({self})",
    downloadObs: "$method:bioreportr.storyPage.downloadObs({self}.pkg, {self}.finalFilteredObs, {self}.regionIndirectionRows, {self}.darwinCoreTerms)",
    recordsExpanded: "$compute:hortis.negate({self}.recordsCollapsed)",
    solowRecordsExpanded: "$compute:hortis.negate({self}.solowRecordsCollapsed)",
    solowRecordsSpecies: "$compute:bioreportr.storyPage.taxonLabel({self}.solowTaxa.selectedTaxon)"
});

/**
 * Compute the classes of the parts of the story page which are shown or hidden according to the active pane. A pane
 * whose settings have foldVizControlsOnTaxon, e.g. the curation pane, folds away its filters and checklist once a taxon,
 * or a record, is chosen, to a bar at the foot of the column whose button resets the filters, and so unfolds them.
 * @param {PaneSettings} pane - The active pane
 * @param {TaxonRow|null} chosenTaxon - The taxon chosen in the checklist's search, if any
 * @param {String|null} recordId - The id of the record selected, if any
 * @return {Object<String, String>} The classes of each part
 */
bioreportr.storyPage.classes = function (pane, chosenTaxon, recordId) {
    const hidden = visible => visible ? "" : "fl-hidden";
    const folded = !!(pane.foldVizControlsOnTaxon && (chosenTaxon || hortis.isValue(recordId)));
    return {
        map: pane.visibleMap ? "" : "mxcw-hideMap",
        vizControls: hidden(pane.visibleVizControls),
        checklist: hidden(!folded),
        // Folded, the filters and checklist give way to a bar at the foot of the column, holding the button which resets
        // the filters - which clears the taxon chosen too, so unfolding them again
        folded: folded ? "mxcw-viz-folded" : "",
        obsFilters: hidden(pane.visibleObsFilters),
        list: hidden(pane.visibleObsFilters && pane.visibleListDownload),
        filters: hidden(pane.visibleFilters),
        obsTable: hidden(pane.visibleObsTable),
        solow: hidden(pane.visibleSolow)
    };
};

/**
 * The classes of the parts of the story page as its template renders them - those of bioreportr.storyPage.classes,
 * and the left pane's, each empty while it is unavailable, e.g. while the page is rendered statically, where there is
 * no URL to name the pane shown. An attribute interpolating an unavailable value is not rendered at all, which would
 * lose the fixed classes beside it - those of the left pane give it its width, without which the main resize bar
 * would stand far to the left until the page boots. The members are read within, so that each is read as it is.
 * @param {bioreportr.storyPage} that - The story page
 * @return {Object<String, String>} The classes of each part, as for bioreportr.storyPage.classes, and `leftPane`
 */
bioreportr.storyPage.renderedClasses = function (that) {
    const read = value => {
        const bare = fluid.unwrapProxy(value);
        return fluid.isUnavailable(bare) || bare === undefined ? undefined : bare;
    };
    const classes = read(that.classes) || {};
    const leftPane = read(that.leftPaneClass);
    const parts = ["map", "vizControls", "checklist", "folded", "obsFilters", "list", "filters", "obsTable", "solow"];
    return {
        ...Object.fromEntries(parts.map(part => [part, typeof(classes[part]) === "string" ? classes[part] : ""])),
        leftPane: typeof(leftPane) === "string" ? leftPane : ""
    };
};

bioreportr.storyPage.toggleFilters = function (that) {
    that.filtersCollapsed = !that.filtersCollapsed;
};

/**
 * Flip a boolean member of a component, e.g. whether a panel is collapsed.
 * @param {fluid.component} that - The component
 * @param {String} member - The name of the member
 */
bioreportr.storyPage.toggle = function (that, member) {
    that[member] = !that[member];
};

/**
 * Determine whether a slot has been given markup by the project.
 * @param {String} markup - The slot's markup
 * @return {Boolean} `true` if it has any
 */
bioreportr.storyPage.hasMarkup = markup => !!markup;
</script>

<template>
    <div class="imerss-main" @class="imerss-loading:!@{revealed}">
        <div class="mxcw-leftPane @{renderedClasses.leftPane}" data-mxcw-startup-hidden="map">
            <!-- The invitation to make a list, over the map, filled by a story bearing bioreportr.atlasPanel. It precedes
                 the map, since mapResizeBar resizes the elements immediately either side of it -->
            <div @id="listInvite"></div>
            <div class="mxcw-map fld-imerss-nodismiss-map @{renderedClasses.map}" @id="map"></div>
            <div @id="mapResizeBar"></div>
            <div class="mxcw-data fld-imerss-nodismiss-map">
                <div class="mxcw-data-pane-widget mxcw-atlas-taxon-holder" @class="mxcw-atlas-has-taxon:@{taxonPanelVisible}" @onclick="{self}.taxonPanelClick({0})"><div @id="taxonPanel"></div></div>
                <div @id="taxonPanelResizeBar"></div>
                <div class="mxcw-data-pane-widget mxcw-obs-table-holder @{renderedClasses.obsTable}" @class="mxcw-records-collapsed:@{recordsCollapsed}"
                    @onclick="{self}.recordTableClick({0})">
                    <div class="mxcw-obs-table-controls">
                        <button type="button" class="mxcw-records-toggle mxcw-data-widget-text" aria-expanded="@{recordsExpanded}"
                            aria-controls="mxcw-records-table" @onclick="{self}.toggleRecords()">Records<span class="mxcw-records-filter-label" title="@{recordsLabel.title}">@{recordsLabel.text}</span></button>
                        <button type="button" class="imerss-download-button mxcw-record-reset" title="Clear the selected record"
                            aria-label="Clear the selected record" disabled="@{noRecordSelected}" @onclick="{self}.resetRecord()">
                            <svg width="24" height="24" aria-hidden="true"><use href="#imerss-i-reset"/></svg>
                        </button>
                        <span class="imerss-download-button imerss-basic-tooltip" title="Download records as CSV" @onclick="{self}.downloadObs()">
                            <svg width="24" height="24"><use href="#imerss-i-download"/></svg>
                        </span>
                    </div>
                    <div id="mxcw-records-table" class="mxcw-obs-table hortis-datatable" @id="obsTable"></div>
                </div>
                <!-- The slider of the population radius, in a slim strip beneath the map, above the panel of the taxon -->
                <div class="mxcw-data-pane-widget mxcw-solow-widgets-holder @{renderedClasses.solow}" @class="mxcw-solow-has-taxon:@{solowHasTaxon}">
                    <div class="mxcw-solow-radius-holder"><div @id="solowRadius"></div></div>
                    <div class="mxcw-solow-taxon-holder">
                        <div @id="solowTaxonPanel"></div>
                        <div class="mxcw-solow-standard-panel" @class="fl-hidden:@{solowHasPanel}"><div @id="solowTaxonInfo"></div></div>
                    </div>
                </div>
                <div @id="solowRecordsResizeBar"></div>
                <div class="mxcw-data-pane-widget mxcw-solow-records-holder @{renderedClasses.solow}" @class="mxcw-solow-records-collapsed:@{solowRecordsCollapsed}">
                    <div class="mxcw-obs-table-controls">
                        <button type="button" class="mxcw-records-toggle mxcw-data-widget-text" aria-expanded="@{solowRecordsExpanded}"
                            aria-controls="mxcw-solow-records-table" @onclick="{self}.toggleSolowRecords()">Records<span class="mxcw-solow-records-species">@{solowRecordsSpecies}</span></button>
                        <button type="button" class="imerss-download-button mxcw-record-reset" title="Clear the selected record"
                            aria-label="Clear the selected record" disabled="@{noRecordSelected}" @onclick="{self}.resetRecord()">
                            <svg width="24" height="24" aria-hidden="true"><use href="#imerss-i-reset"/></svg>
                        </button>
                        <span class="imerss-download-button imerss-basic-tooltip" title="Download this species' records as CSV" @onclick="{self}.downloadSolowRecords()">
                            <svg width="24" height="24"><use href="#imerss-i-download"/></svg>
                        </span>
                    </div>
                    <div id="mxcw-solow-records-table" class="mxcw-solow-records-table hortis-datatable" @id="solowRecordsTable"></div>
                </div>
                <div class="mxcw-dataPanes" @id="dataPanes"></div>
            </div>
        </div>
        <div @id="mainResizeBar"></div>
        <div class="imerss-page">
            <div @id="siteNav"></div>
            <div class="mxcw-story-holder">
                <div class="max-xl:hx-hidden hx-h-0 hx-w-64 hx-shrink-0"></div>
                <div class="mxcw-container">
                    <div class="mxcw-content-holder">
                        <div class="mxcw-section-nav">
                            <nav class="chevron-nav" role="tablist" aria-label="Section navigation" @id="sectionTabs"></nav>
                        </div>
                        <div class="mxcw-content imerss-nodismiss-map" data-mxcw-startup-hidden @id="storyPanes"></div>
                    </div>
                    <div @id="contentResizeBar"></div>
                    <div class="imerss-container @{renderedClasses.vizControls} @{renderedClasses.folded}" data-mxcw-startup-hidden>
                        <div class="imerss-filter-panel @{renderedClasses.obsFilters}" @class="imerss-filters-collapsed:@{filtersCollapsed}">
                            <div class="imerss-panel-label imerss-filters-header">
                                <button type="button" class="imerss-filters-toggle" aria-expanded="@{filtersCollapsed}"
                                    aria-controls="imerss-main-filters" @onclick="{self}.toggleFilters()">Filters:</button>
                                <span class="mxcw-folded-label" title="Reset the filters to return to the checklist">Checklist</span>
                                <div @id="filterControls"></div>
                            </div>
                            <div id="imerss-main-filters" class="imerss-filters imerss-main-filters @{renderedClasses.filters} @{hiddenFilterClasses}">
                                <div class="imerss-filter"></div>
                                <div class="imerss-status-filter imerss-filter" @id="statusFilter"></div>
                                <div class="imerss-checklist-status-filter imerss-filter" @id="checklistStatusFilter"></div>
                                <div class="imerss-taxon-attribute-filters" @id="taxonAttributeFilters"></div>
                                <div class="imerss-collector-filter imerss-filter" @id="collectorFilter"></div>
                                <!-- Filled only by a story defining these filters, as the Saanich story does -->
                                <div class="imerss-locality-filter imerss-filter" @id="localityFilter"></div>
                                <div class="imerss-time-filter imerss-filter" @id="timePeriodFilter"></div>
                            </div>
                            <div @id="recordReporter"></div>
                            <div class="mxcw-checklist-holder @{renderedClasses.checklist}"><div @id="checklist"></div></div>
                        </div>
                        <!-- The Download list panel, filled by a story bearing bioreportr.atlasPanel - see bioreportr-list.vue -->
                        <div class="mxcw-list-download-holder @{renderedClasses.list}" @id="list"></div>
                        <div class="mxcw-solow-taxa @{renderedClasses.solow}" @id="solowTaxa"></div>
                    </div>
                </div>
            </div>
        </div>
    </div>
</template>

<symbols>
    <symbol id="imerss-i-exclamation" viewBox="0 0 24 24" stroke="#ffac1c">
        <path stroke-linecap="round" stroke-linejoin="round" stroke-width="3" d="M13.253 5.98 12 13.5l-1.253-7.52a1.27 1.27 0 1 1 2.506 0Z"></path>
        <circle cx="12" cy="19" r="1" stroke-width="2"></circle>
    </symbol>
    <symbol id="imerss-i-question" viewBox="0 0 512 512" fill="#55b">
        <g transform="translate(256,256) scale(0.8) translate(-256,-256)">
            <path d="M396,85c-13-25-34-46-59-61C311,9,280,0,247,0c-41-0-76,11-101,26c-26,15-37,32-37,32c-4,4-7,9-7,15 c0,6,3,11,7,15l36,29c7,6,18,6,25-1c0,0,4-8,18-16c14-8,32-14,59-14c24,0,44,9,58,21c7,6,12,13,15,19c3,6,4,11,4,16 c0,14-3,23-7,30c-3,6-7,11-12,16c-7,7-17,14-29,20c-11,6-23,12-36,19c-14,8-29,19-40,36c-5,8-10,18-12,28 c-3,10-4,20-4,31c0,11,0,21,0,21c0,11,9,19,19,19h47c11,0,19-9,19-19c0,0,0-9,0-21c0-4,0-7,1-8c1-3,1-3,2-5 c1-1,4-4,9-6c7-4,18-9,31-16c19-10,42-25,62-48c10-12,18-26,24-42c6-16,9-34,9-54C410,121,405,102,396,85z"></path>
            <path d="M229,406c-29,0-53,24-53,53c0,29,24,53,53,53c29,0,53-24,53-53C282,430,258,406,229,406z"></path>
        </g>
    </symbol>
    <symbol id="imerss-i-tick" viewBox="0 0 70 70" fill="#5b5">
        <g transform="translate(35,35) scale(0.75) translate(-35,-35)">
            <path d="M26.474,70c-2.176,0-4.234-1.018-5.557-2.764L3.049,43.639C0.725,40.57,1.33,36.2,4.399,33.875 c3.074-2.326,7.441-1.717,9.766,1.35l11.752,15.518L55.474,3.285c2.035-3.265,6.332-4.264,9.604-2.232 c3.268,2.034,4.266,6.334,2.23,9.602l-34.916,56.06c-1.213,1.949-3.307,3.175-5.6,3.279C26.685,69.998,26.58,70,26.474,70z"></path>
        </g>
    </symbol>
</symbols>
