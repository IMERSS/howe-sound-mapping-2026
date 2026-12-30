<script src="%imerss-bioinfo/src/client/js/i6/filters.js"></script>
<script>
"use strict";

// Filters the Atlas's records to a span of years chosen by the two handles of one slider, the earliest year on its left
// and the latest on its right, the span between them highlighted. A null state shows every record,
// including any without a date. The limits of the sliders are the first and last years of the records
fluid.def("bioreportr.timePeriodFilter", {
    $layers: "hortis.obsDrivenFilter",
    filterName: "Time period",
    filterState: null,
    // The span shown while a handle is being moved: the records, of which there are many, are filtered only once it is let go
    dragging: null,
    // The period of the records, computed once by the story
    bounds: "{storyPage}.recordPeriod",
    display: "$compute:bioreportr.timePeriodFilter.display({self}.bounds, {self}.filterState, {self}.dragging)",
    // The handles are placed from code, since the renderer writes the value of a bound input back into what it is bound to
    placeHandles: "$effect:bioreportr.timePeriodFilter.placeHandles({self}.display, {global}.document)",
    filterSummary: "$compute:bioreportr.timePeriodFilter.summarise({self}.filterState)",
    predicates: "$compute:bioreportr.timePeriodFilter.predicates({self}.filterState)",
    // The span being dragged is applied once the handles have rested, should the slider's change event not arrive
    applyRested: {
        $effect: {
            func: "bioreportr.timePeriodFilter.applyRested",
            args: ["{self}", "{self}.dragging"],
            debounce: 400
        }
    },
    reset: "$method:bioreportr.timePeriodFilter.reset({self})"
});

fluid.registerNamespace("bioreportr.timePeriodFilter");

/**
 * Compute the predicates of a filter of the records to a span of years - a record without a year is outside any.
 * @param {Object|null} state - The span, with members `min` and `max`, or null if every record is shown
 * @return {Object[]} The predicates
 */
bioreportr.timePeriodFilter.predicates = state => state ? [{field: {year: "eventDate"}, op: "between", value: [state.min, state.max]}] : [];

// The sliders run over a fixed scale of positions, since the renderer does not keep bound `min` and `max` attributes of an
// input, and each position is converted to a year within the period of the records
bioreportr.timePeriodFilter.scale = 1000;

bioreportr.timePeriodFilter.toPosition = (year, bounds) => bounds.last > bounds.first ?
    Math.round((year - bounds.first) / (bounds.last - bounds.first) * bioreportr.timePeriodFilter.scale) : 0;

bioreportr.timePeriodFilter.toYear = (position, bounds) =>
    Math.round(bounds.first + position / bioreportr.timePeriodFilter.scale * (bounds.last - bounds.first));

bioreportr.timePeriodFilter.display = function (bounds, state, dragging) {
    const span = dragging || state || {min: bounds.first, max: bounds.last};
    return {min: span.min, max: span.max,
        minPosition: bioreportr.timePeriodFilter.toPosition(span.min, bounds), maxPosition: bioreportr.timePeriodFilter.toPosition(span.max, bounds)};
};

bioreportr.timePeriodFilter.placeHandles = function (display, dokkument) {
    const min = dokkument.querySelector(".mxcw-time-min"), max = dokkument.querySelector(".mxcw-time-max");
    const fill = dokkument.querySelector(".mxcw-time-fill");
    if (min && max) {
        min.value = display.minPosition;
        max.value = display.maxPosition;
    }
    // The span chosen is highlighted on the track between the handles
    if (fill) {
        const scale = bioreportr.timePeriodFilter.scale;
        fill.style.left = `${display.minPosition / scale * 100}%`;
        fill.style.right = `${100 - display.maxPosition / scale * 100}%`;
    }
};

bioreportr.timePeriodFilter.summarise = state => ({count: state ? 1 : 0, title: state ? `Records from ${state.min} to ${state.max}` : ""});

/**
 * The span of the sliders, the one being moved pushing the other along rather than crossing it.
 * @param {Event} event - The input or change event of one of the sliders
 * @param {bioreportr.timePeriodFilter} that - The filter, whose current span is that being dragged, else its state, else the whole period
 * @return {Object} The new span, with members `min` and `max`
 */
bioreportr.timePeriodFilter.span = function (event, that) {
    const bounds = that.bounds;
    const current = that.dragging || that.filterState || {min: bounds.first, max: bounds.last};
    const value = bioreportr.timePeriodFilter.toYear(+event.target.value, bounds);
    return event.target.classList.contains("mxcw-time-min") ? {min: value, max: Math.max(current.max, value)} :
        {min: Math.min(current.min, value), max: value};
};

/**
 * Apply a span of years as the filter's state - none if it covers the whole period.
 * @param {bioreportr.timePeriodFilter} that - The filter
 * @param {Object} span - The span, with members `min` and `max`
 */
bioreportr.timePeriodFilter.apply = function (that, span) {
    that.dragging = null;
    that.filterState = span.min <= that.bounds.first && span.max >= that.bounds.last ? null : span;
};

/**
 * Apply the span being dragged, once the handles have rested - see the filter's `applyRested`.
 * @param {bioreportr.timePeriodFilter} that - The filter
 * @param {Object|null} dragging - The span being dragged, if any
 */
bioreportr.timePeriodFilter.applyRested = function (that, dragging) {
    const span = fluid.unwrapProxy(dragging);
    if (span) {
        bioreportr.timePeriodFilter.apply(that, span);
    }
};

// The years follow a handle as it moves, and the records are filtered once it is let go or has rested a moment - see
// the filter's `applyRested`
bioreportr.timePeriodFilter.input = function (event, that) {
    that.dragging = bioreportr.timePeriodFilter.span(event, that);
};

bioreportr.timePeriodFilter.change = function (event, that) {
    bioreportr.timePeriodFilter.apply(that, bioreportr.timePeriodFilter.span(event, that));
};

bioreportr.timePeriodFilter.reset = function (that) {
    that.dragging = null;
    that.filterState = null;
};
</script>

<template>
    <div class="imerss-time-filter" @oninput="bioreportr.timePeriodFilter.input({0}, {self})" @onchange="bioreportr.timePeriodFilter.change({0}, {self})">
        <div class="imerss-filter-title">@{filterName}:</div>
        <!-- One track with two handles - two range inputs laid over each other, each letting only its handle be dragged -
             the earliest year shown at its left and the latest at its right -->
        <div class="imerss-filter-body mxcw-time-range">
            <output class="mxcw-time-year">@{display.min}</output>
            <div class="mxcw-time-track">
                <div class="mxcw-time-fill"></div>
                <input type="range" class="mxcw-time-min" min="0" max="1000" step="1" value="0" aria-label="Earliest year"/>
                <input type="range" class="mxcw-time-max" min="0" max="1000" step="1" value="1000" aria-label="Latest year"/>
            </div>
            <output class="mxcw-time-year">@{display.max}</output>
        </div>
    </div>
</template>

<style>
/* The time period filter's slider: the earliest year, a single track holding both handles with the span between them
   highlighted, and the latest year, on one line */
#imerss-main-filters .mxcw-time-range {
    display: grid;
    grid-template-columns: 2.8em minmax(0, 1fr) 2.8em;
    align-items: center;
    gap: 8px;
    min-width: 0;
    font-size: var(--story-data);
}

#imerss-main-filters .mxcw-time-year {
    color: #4b778f;
    font-variant-numeric: tabular-nums;
    text-align: center;
}

.mxcw-time-track {
    position: relative;
    height: 22px;
}

/* The track itself, beneath the handles, and the span chosen upon it */
.mxcw-time-track::before,
.mxcw-time-fill {
    position: absolute;
    top: 50%;
    height: 4px;
    border-radius: 2px;
    transform: translateY(-50%);
}

.mxcw-time-track::before {
    content: "";
    left: 0;
    right: 0;
    background: #d4dde2;
}

.mxcw-time-fill {
    left: 0;
    right: 0;
    background: #4b778f;
}

/* The two inputs lie over each other across the whole track, transparent but for their handles, which alone take the
   pointer, so that either may be dragged wherever it stands */
.mxcw-time-track input[type="range"] {
    position: absolute;
    inset: 0;
    width: 100%;
    height: 100%;
    margin: 0;
    background: none;
    pointer-events: none;
    -webkit-appearance: none;
    appearance: none;
}

.mxcw-time-track input[type="range"]::-webkit-slider-runnable-track {
    background: none;
}

.mxcw-time-track input[type="range"]::-moz-range-track {
    background: none;
}

.mxcw-time-track input[type="range"]::-webkit-slider-thumb {
    width: 16px;
    height: 16px;
    background: #ffffff;
    border: 2px solid #4b778f;
    border-radius: 50%;
    cursor: pointer;
    pointer-events: auto;
    -webkit-appearance: none;
    appearance: none;
}

.mxcw-time-track input[type="range"]::-moz-range-thumb {
    width: 14px;
    height: 14px;
    background: #ffffff;
    border: 2px solid #4b778f;
    border-radius: 50%;
    cursor: pointer;
    pointer-events: auto;
}

.mxcw-time-track input[type="range"]:focus-visible::-webkit-slider-thumb {
    outline: 2px solid #4b778f;
    outline-offset: 2px;
}
</style>
