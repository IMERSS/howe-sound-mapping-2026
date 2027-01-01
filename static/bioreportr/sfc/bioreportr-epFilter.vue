<script src="%imerss-bioinfo/src/client/js/i6/imerss-core.js"></script>
<script src="%imerss-bioinfo/src/client/js/i6/filters.js"></script>
<script src="../js/solow.js"></script>
<script>
"use strict";

// Filters the taxa of the extirpation risk analysis by their extirpation probability, by choosing any of four ranges of it
fluid.def("bioreportr.epFilter", {
    $layers: "hortis.taxaFilter",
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
    <div class="imerss-ep-filter-body" @onclick="bioreportr.epFilter.click({0}, {self})">
        <div class="imerss-filter-title">@{filterName}:</div>
        <div class="imerss-filter-body imerss-value-filter-rows" @id="rows"></div>
    </div>
</template>

<style>
/* The colour of each range in the map's legend */
.mxcw-ep-swatch {
    flex: none;
    width: 10px;
    height: 10px;
    margin-right: 5px;
    border: 1px solid #ffffff;
    border-radius: 50%;
}
</style>
