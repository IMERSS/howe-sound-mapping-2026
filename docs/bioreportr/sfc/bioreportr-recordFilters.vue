<fluid-import src="bioreportr-taxonAttributeFilter.vue"></fluid-import>
<fluid-import src="bioreportr-timePeriodFilter.vue"></fluid-import>
<fluid-import src="%imerss-bioinfo/src/client/sfc/filters/hortis-collectorFilter.vue"></fluid-import>
<script src="../js/story.js"></script>
<script>
"use strict";

// The filters of the records shown above every checklist of a story, a layer of bioreportr.storyPage, so that each story
// has the same filters, with the same names, values and labels, without defining any of its own. They are, in the order in
// which a search is most often narrowed: the reporting status and checklist status, which are the story page's own; the
// attributes of the taxa below; and the recorder, locality and period of the records.
// Every filter is shown on every pane showing filters, but for the panes named in paneFilters. A story with a pane needing
// fewer names it there, and one whose taxa lack an attribute overrides taxaFilterRecords
fluid.def("bioreportr.recordFilters", {
    // The filters shown, and applied, on each pane which doesn't show them all, by the pane's key - see
    // bioreportr.storyPage.filterShown. The Protected Areas pane, which assesses the native flora of the checklist by place, has
    // those of its status and concern; and Living Data, for curating records, those which find the records to be corrected,
    // and the taxa kept off the list
    paneFilters: {
        Protected: ["Status", "Introduction", "Conservation"],
        Curation: ["Status", "Checklist", "Introduction", "Evidence", "Recorder", "Locality", "Time period"]
    },
    // The filters of the records by attributes of their taxa, each as bioreportr-taxonAttributeFilter.vue describes. They
    // define the filters of the extirpation risk pane's table of taxa too, so that each has one definition
    taxaFilterRecords: [
        // The Protected Areas pane is of the native flora alone, so has no choice of it to show. The list of Find the Plants
        // opens on the native flora, from which its own filter departs, held apart from that of the records in the URL
        {filterName: "Introduction", fieldName: "introduction_status", fieldValues: ["native", "exotic", "unknown"],
            fieldLabels: ["Native", "Exotic", "Unknown"], paneValues: {Protected: ["native"]},
            listFilter: {urlKey: "introduction", urlCodec: "bioreportr.solowTaxa.nativeCodec"}},
        {filterName: "Conservation", fieldName: "provincial_concern", fieldValues: ["concern", "secure"],
            fieldLabels: ["Of concern", "Secure"]},
        {filterName: "Graminoid", fieldName: "graminoid", fieldValues: ["graminoid", "non-graminoid"], valueOf: "hortis.graminoidValue",
            fieldLabels: ["Graminoid", "Other"]},
        // Named apart from the provenance of the taxon panel, which is whether a plant is native or exotic
        {filterName: "Evidence", fieldName: "provenance_status", fieldValues: ["voucher", "no_voucher", "unknown"],
            fieldLabels: ["Vouchered", "Not vouchered", "Unknown"]},
        {filterName: "Rank", fieldName: "infrataxon_status", fieldValues: ["non-infrataxon", "infrataxon"],
            fieldLabels: ["Species", "Subspecies or variety"]}
    ],
    taxonAttributeFilterRecords: "{self}.taxaFilterRecords",
    taxonAttributeFilters: {
        $component: {
            $layers: "bioreportr.taxonAttributeFilter",
            $for: {
                source: "{storyPage}.taxonAttributeFilterRecords",
                valueAs: "record"
            }
        }
    },
    // The records come from collectors, observers and others alike, so the recorder filter does not call them volunteers
    collectorFilter: {
        $component: {
            $layers: "hortis.collectorFilter",
            filterName: "Recorder",
            placeholder: "Search recorders ...",
            isActive: "$compute:bioreportr.storyPage.filterShown({storyPage}.paneFilters, {self}.filterName, {storyPage}.activePaneKey, {storyPage}.activePane.visibleFilters)"
        }
    },
    localityFilter: {
        $component: {
            $layers: "hortis.collectorFilter",
            filterName: "Locality",
            fieldName: "locality",
            controlId: "fli-imerss-locality",
            placeholder: "Search localities ...",
            isActive: "$compute:bioreportr.storyPage.filterShown({storyPage}.paneFilters, {self}.filterName, {storyPage}.activePaneKey, {storyPage}.activePane.visibleFilters)"
        }
    },
    // The first and last years of the list's own records, the limits of the filter by period
    recordPeriod: "$compute:bioreportr.storyPage.recordPeriod({self}.pkg, {self}.listedPredicates)",
    timePeriodFilter: {
        $component: {
            $layers: "bioreportr.timePeriodFilter",
            isActive: "$compute:bioreportr.storyPage.filterShown({storyPage}.paneFilters, {self}.filterName, {storyPage}.activePaneKey, {storyPage}.activePane.visibleFilters)"
        }
    }
});
</script>
