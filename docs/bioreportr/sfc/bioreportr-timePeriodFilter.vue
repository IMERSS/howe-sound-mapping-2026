<script src="%imerss-bioinfo/src/client/js/i6/filters.js"></script>
<script>
"use strict";

// Filters the Atlas's records to a span of years chosen by the two handles of one slider, the earliest year on its left
// and the latest on its right, the span between them highlighted. A null state shows every record,
// including any without a date. The limits of the sliders are the first and last years of the records
fluid.def("bioreportr.timePeriodFilter", {
    // The span is held in the URL, as its first and last years
    $layers: ["hortis.obsDrivenFilter", "hortis.urlMappedFilter"],
    urlKey: "years",
    urlCodec: "bioreportr.timePeriodFilter.urlCodec",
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

// Translates the span to and from the text held in the URL, e.g. "1950-1980" - see hortis.urlMappedFilter
bioreportr.timePeriodFilter.urlCodec = {
    encode: state => state ? `${state.min}-${state.max}` : undefined,
    decode: function (text) {
        const [, min, max] = /^(\d+)-(\d+)$/.exec(text || "") || [];
        return min ? {min: +min, max: +max} : null;
    }
};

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
    const fill = min?.parentElement.querySelector(".mxcw-range-fill");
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
        <div class="imerss-filter-body mxcw-range">
            <output>@{display.min}</output>
            <div class="mxcw-range-track">
                <div class="mxcw-range-fill"></div>
                <input type="range" class="mxcw-time-min" min="0" max="1000" step="1" value="0" aria-label="Earliest year"/>
                <input type="range" class="mxcw-time-max" min="0" max="1000" step="1" value="1000" aria-label="Latest year"/>
            </div>
            <output>@{display.max}</output>
        </div>
    </div>
</template>
