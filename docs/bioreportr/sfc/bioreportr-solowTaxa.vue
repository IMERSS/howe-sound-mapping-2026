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

/**
 * The taxa of the analysis - those of the summary, with the values to which the filters' records fix its pane, e.g. native.
 * @param {TaxonRow[]} rows - The taxa
 * @param {Object[]} records - The records of the filters, each with any fixed values of this pane in `paneValues.Solow`
 * @return {TaxonRow[]} The taxa
 */
bioreportr.solowTaxa.input = (rows, records) => bioreportr.summaryTaxaRows(rows).filter(row =>
    records.every(({fieldName, paneValues}) => !paneValues?.Solow || paneValues.Solow.includes(row[fieldName])));

// The records of the filters with something to choose on this pane - those of paneFilters, if it names any for the pane
bioreportr.solowTaxa.choices = (records, paneFilters) => records.filter(record => !record.paneValues?.Solow &&
    (!paneFilters?.Solow || paneFilters.Solow.includes(record.filterName)));

bioreportr.solowTaxa.count = rows => fluid.makeArray(fluid.unwrapProxy(rows)).length.toLocaleString();

fluid.def("bioreportr.solowTaxa", {
    $layers: "fluid.component",
    // filterRecords: Object[]
    // columns: Object[] - the columns of the table, as for hortis.dataTable
    filterRecords: [],
    filterChoices: "$compute:bioreportr.solowTaxa.choices({self}.filterRecords, {storyPage}.paneFilters)",
    columns: [],
    filtersCollapsed: true,
    toggleFilters: "$method:bioreportr.storyPage.toggleFilters({self})",
    taxaFilters: {
        $component: {
            $layers: "hortis.taxaFilters",
            allInput: "$compute:bioreportr.solowTaxa.input({vizLoader}.taxa.allRows, {solowTaxa}.filterRecords)",
            filterComps: "{solowTaxa hortis.taxaFilter}"
        }
    },
    filters: {
        $component: {
            $layers: "hortis.valueFilter",
            $for: {
                source: "{solowTaxa}.filterChoices",
                valueAs: "record"
            },
            filterName: "{self}.record.filterName",
            fieldName: "{self}.record.fieldName",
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
                <div class="imerss-ep-filter imerss-filter" @id="epFilter"></div>
                <div @id="filters"></div>
            </div>
        </div>
        <div class="imerss-reporter imerss-record-reporter mxcw-solow-reporter"><p>Displaying <b>@{shownCount}</b> of <span>@{allCount}</span> taxa</p></div>
        <div class="mxcw-solow-search-holder" @id="search"></div>
        <div @id="taxaTable"></div>
    </div>
</template>

<style>
/* The count and the search above the species list, inset as those above the other panes' checklists are */
.mxcw-solow-taxa .mxcw-solow-reporter {
    flex: none;
    padding: 2px 8px 0;
}

.mxcw-solow-taxa .mxcw-solow-search-holder {
    flex: none;
    padding: 0 6px;
}

/* Spaced from its label as the atlas checklist's search is, past its download button */
.mxcw-solow-search .imerss-search-checklist {
    margin-left: 12px;
}

.mxcw-solow-taxa .mxcw-taxa-filters-holder {
    flex: none;
}
/* The filters are styled with those of the records, in imerss-story.css, but flow along the lines of the panel, as many to
   each as fit, and collapse as theirs do */
.mxcw-solow-taxa :is(#imerss-main-filters, .imerss-taxa-filters) {
    display: flex;
    flex-flow: row wrap;
    flex: none;
    align-content: flex-start;
    gap: 4px 14px;
    height: auto;
}
.mxcw-solow-taxa :is(#imerss-main-filters, .imerss-taxa-filters) .imerss-filter,
.mxcw-solow-taxa :is(#imerss-main-filters, .imerss-taxa-filters) .imerss-ep-filter-body {
    display: flex;
    flex-direction: row;
    align-items: center;
    gap: 6px;
    width: auto;
    margin: 0;
    padding: 0;
}
.mxcw-solow-taxa :is(#imerss-main-filters, .imerss-taxa-filters) .imerss-filter-body {
    width: auto;
}
.mxcw-solow-taxa :is(#imerss-main-filters, .imerss-taxa-filters) :is(.imerss-filter-title, .imerss-filter-row) {
    font-size: 13px;
}
.mxcw-solow-taxa :is(#imerss-main-filters, .imerss-taxa-filters) .imerss-filter-row {
    padding: 0 7px;
    line-height: 1.35;
}
.mxcw-solow-taxa .imerss-filters-collapsed :is(#imerss-main-filters, .imerss-taxa-filters) {
    display: none;
}
</style>
