<script src="%imerss-bioinfo/src/client/js/i6/imerss-core.js"></script>
<script src="%imerss-bioinfo/src/client/js/i6/filters.js"></script>
<script src="../js/solow.js"></script>
<script>
"use strict";

// Filters the taxa of the extirpation risk analysis by their extirpation probability, by choosing any of four ranges of it
fluid.def("bioreportr.epFilter", {
    // The ranges chosen are held in the URL
    $layers: ["hortis.taxaFilter", "hortis.urlMappedFilter"],
    urlKey: "ep",
    urlCodec: "hortis.urlCodecs.keys",
    filterName: "EP",
    // Hash of the key of each range chosen to true
    filterState: {},
    filterSummary: "$compute:bioreportr.epFilter.summarise({self}.filterState)",
    rows: {
        $component: {
            $layers: "hortis.verbatimSlot",
            markup: "$compute:bioreportr.epFilter.rowsMarkup({epFilter}.filterState)"
        }
    },
    doFilter: "$method:bioreportr.epFilter.doFilter({0}:rows, {1}:filterState)",
    reset: "$method:bioreportr.epFilter.reset({self})"
});
</script>

<template>
    <div class="imerss-filter" @onclick="bioreportr.epFilter.click({0}, {self})">
        <div class="imerss-filter-title">@{filterName}:</div>
        <div class="imerss-filter-body mxcw-ep-body">
            <div class="mxcw-ep-scale" @id="rows"></div>
            <div class="mxcw-ep-ends"><span>likely present</span><span>likely lost</span></div>
        </div>
    </div>
</template>

<style>
/* The ranges stand as the steps of one scale, each underlined in its colour in the map's legend, over the meaning of its ends */
:is(#imerss-main-filters, .imerss-taxa-filters) .mxcw-ep-body {
    display: block;
}
/* The label stands beside the scale rather than midway between it and the words beneath */
:is(#imerss-main-filters, .imerss-taxa-filters) .imerss-filter:has(.mxcw-ep-body) {
    align-items: start;
}
.mxcw-ep-scale,
.mxcw-ep-ends {
    display: flex;
    max-width: 420px;
}
:is(#imerss-main-filters, .imerss-taxa-filters) .mxcw-ep-scale .imerss-filter-row {
    flex: 1 1 0;
    justify-content: center;
    min-width: 0;
    padding: 0 2px 3px;
    border-radius: 0;
}
:is(#imerss-main-filters, .imerss-taxa-filters) .mxcw-ep-scale .imerss-filter-row + .imerss-filter-row {
    margin-left: -1px;
}
:is(#imerss-main-filters, .imerss-taxa-filters) .mxcw-ep-scale .imerss-filter-row:first-child {
    border-radius: 5px 0 0 5px;
}
:is(#imerss-main-filters, .imerss-taxa-filters) .mxcw-ep-scale .imerss-filter-row:last-child {
    border-radius: 0 5px 5px 0;
}
.mxcw-ep-swatch {
    position: absolute;
    right: 0;
    bottom: 0;
    left: 0;
    height: 4px;
}
.mxcw-ep-scale .imerss-filter-row:first-child .mxcw-ep-swatch {
    border-radius: 0 0 0 4px;
}
.mxcw-ep-scale .imerss-filter-row:last-child .mxcw-ep-swatch {
    border-radius: 0 0 4px 0;
}
.mxcw-ep-ends {
    justify-content: space-between;
    color: #4f6875;
    font-size: 12px;
    line-height: 1.3;
}
</style>
