<fluid-import src="%imerss-bioinfo/src/client/sfc/filters/hortis-valueFilter.vue"></fluid-import>
<fluid-import src="bioreportr-epFilter.vue"></fluid-import>
<fluid-import src="bioreportr-solowSearch.vue"></fluid-import>
<fluid-import src="%imerss-bioinfo/src/client/sfc/components/hortis-dataTable.vue"></fluid-import>
<fluid-import src="%imerss-bioinfo/src/client/sfc/filters/hortis-standardFilterControls.vue"></fluid-import>
<script src="%imerss-bioinfo/src/client/js/i6/imerss-core.js"></script>
<script src="%imerss-bioinfo/src/client/js/i6/filters.js"></script>
<script src="../js/solow.js"></script>
<script>
"use strict";

// The taxa of the extirpation risk analysis - a table of the taxa of the project's summary which survive its filters,
// from which a taxon is chosen. The filters are configured by the project as `filterRecords`, each the members of a
// hortis.valueFilter
/**
 * The global name of the function computing the values of a filter of the species list, if its record names one. Every
 * object inherits a `valueOf` method, so only one the record itself holds is taken - otherwise the filter would apply the
 * inherited method as the name of a function, which fails and leaves every filter of the list without effect.
 * @param {Object} record - The record of the filter, from the project's `taxaFilterRecords`
 * @return {String|null} The global name of the function, or null if the filter reads its field directly
 */
fluid.registerNamespace("bioreportr.solowTaxa");
bioreportr.solowTaxa.valueOf = record => Object.prototype.hasOwnProperty.call(record, "valueOf") ? record.valueOf : null;

// The choice of the native flora, with which the list opens, is left out of the URL, and that of every taxon held as "all"
bioreportr.solowTaxa.nativeCodec = {
    encode: function (state) {
        const text = hortis.urlCodecs.keys.encode(state);
        return text === "native" ? undefined : text || "all";
    },
    decode: text => text === "all" ? {} : hortis.urlCodecs.keys.decode(text || "native")
};

// Return a filter to the state in which the list opens
bioreportr.solowTaxa.resetFilter = function (that) {
    that.filterState = fluid.getGlobalValue(that.urlCodec).decode();
};

bioreportr.solowTaxa.urlKey = record => record.listFilter?.urlKey || record.fieldName;

bioreportr.solowTaxa.urlCodec = record => record.listFilter?.urlCodec || "hortis.urlCodecs.keys";

bioreportr.solowTaxa.count = rows => fluid.makeArray(fluid.unwrapProxy(rows)).length.toLocaleString();

fluid.def("bioreportr.solowTaxa", {
    $layers: "fluid.component",
    // filterRecords: Object[]
    // columns: Object[] - the columns of the table, as for hortis.dataTable
    filterRecords: [],
    columns: [],
    filtersCollapsed: true,
    toggleFilters: "$method:bioreportr.storyPage.toggleFilters({self})",
    taxaFilters: {
        $component: {
            $layers: "hortis.taxaFilters",
            allInput: "$compute:bioreportr.summaryTaxaRows({vizLoader}.taxa.allRows)",
            filterComps: "{solowTaxa hortis.taxaFilter}"
        }
    },
    filters: {
        $component: {
            $layers: "hortis.valueFilter",
            $for: {
                source: "{solowTaxa}.filterRecords",
                valueAs: "record"
            },
            filterName: "{self}.record.filterName",
            fieldName: "{self}.record.fieldName",
            urlKey: "$compute:bioreportr.solowTaxa.urlKey({self}.record)",
            urlCodec: "$compute:bioreportr.solowTaxa.urlCodec({self}.record)",
            reset: "$method:bioreportr.solowTaxa.resetFilter({self})",
            fieldValues: "{self}.record.fieldValues",
            // The labels shown for the values, if the project gives them - otherwise the values themselves
            fieldLabels: "{self}.record.fieldLabels",
            // Named apart from valueOf, which every object and component inherits from Object.prototype, so that a reference
            // to it finds that method in place of the filter's own setting and makes the filter fail - leaving every filter of
            // the list without effect
            valueFunction: "$compute:bioreportr.solowTaxa.valueOf({self}.record)",
            doFilter: "$method:hortis.valueFilter.doFilter({0}:rows, {1}:filterState, {self}.fieldName, {self}.valueFunction)"
        }
    },
    epFilter: {
        $component: {
            $layers: "bioreportr.epFilter"
        }
    },
    filterControls: {
        $component: {
            $layers: "hortis.standardFilterControls",
            filters: "{solowTaxa hortis.taxaFilter}",
            checklists: [],
            label: ""
        }
    },
    // The search of the list, the same as the atlas checklist's - a species picked from it is selected in the list
    search: {
        $component: {
            $layers: "bioreportr.solowSearch"
        }
    },
    taxaTable: {
        $component: {
            $layers: "hortis.dataTable",
            rows: "{solowTaxa}.taxaFilters.allOutput",
            columns: "{solowTaxa}.columns",
            sortable: true,
            rowSelectable: true,
            sortColumn: "solow_EP",
            sortDirection: -1
        }
    },
    selectedTaxon: "{self}.taxaTable.selectedRow",
    // The count of the taxa shown, as the other panes' checklists report their records - see the template
    shownCount: "$compute:bioreportr.solowTaxa.count({self}.taxaFilters.allOutput)",
    allCount: "$compute:bioreportr.solowTaxa.count({self}.taxaFilters.allInput)"
});

</script>

<template>
    <div class="mxcw-solow-taxa-holder">
        <div class="mxcw-taxa-filters-holder" @class="imerss-filters-collapsed:@{filtersCollapsed}">
            <div class="imerss-panel-label imerss-filters-header">
                <button type="button" class="imerss-filters-toggle" aria-expanded="@{filtersCollapsed}" @onclick="{self}.toggleFilters()">Filters:</button>
                <div @id="filterControls"></div>
            </div>
            <div class="imerss-filters imerss-taxa-filters">
                <div @id="epFilter"></div>
                <div @id="filters"></div>
            </div>
        </div>
        <div class="imerss-reporter imerss-record-reporter mxcw-solow-reporter"><p>Displaying <b>@{shownCount}</b> of <span>@{allCount}</span> taxa</p></div>
        <div @id="search"></div>
        <div @id="taxaTable"></div>
    </div>
</template>

<style>
/* The filters, the count and the search above the species list share two edges - their labels begin at one, and their choices
   and the search box at the other, in the columns of the filters of the other panes, as imerss-story.css styles them */
.mxcw-solow-taxa .mxcw-taxa-filters-holder {
    display: flex;
    flex: 0 1 auto;
    flex-direction: column;
    min-height: 0;
    padding: 2px 12px 2px 14px;
}

/* Opened, the filters scroll if the panel has less than the height they need, as those of the other panes do, so that the
   first plants of the list stay in view to show each choice take effect */
.mxcw-solow-taxa .imerss-taxa-filters {
    flex: 0 1 auto;
    height: auto;
    min-height: 0;
    overflow-y: auto;
    overscroll-behavior: contain;
}

.mxcw-solow-taxa .imerss-filters-header {
    flex: none;
}

.mxcw-solow-taxa .hortis-dataTable-wrap {
    min-height: 96px;
}

.mxcw-solow-taxa :is(#imerss-main-filters, .imerss-taxa-filters) {
    padding: 0;
}

.mxcw-solow-taxa .mxcw-solow-reporter {
    flex: none;
    padding: 2px 8px 0 14px;
}

.mxcw-solow-taxa .imerss-filters-toggle {
    margin-left: 0;
    padding-left: 0;
}

.mxcw-solow-taxa .imerss-filters-collapsed .imerss-taxa-filters {
    display: none;
}
</style>
