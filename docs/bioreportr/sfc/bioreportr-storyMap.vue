<script src="%maplibre-gl/dist/maplibre-gl.js" fluid-client data-fl-scope="global"></script>
<script src="%@mapbox/mapbox-gl-draw/dist/mapbox-gl-draw.js" fluid-client data-fl-scope="global"></script>
<script src="%@popperjs/core/dist/umd/popper-lite.min.js" fluid-client data-fl-scope="global"></script>
<script src="%imerss-bioinfo/src/lib/point-in-polygon.js" data-fl-scope="global"></script>
<script src="%imerss-bioinfo/src/geom/geoJSON.js" data-fl-scope="global"></script>
<script src="%imerss-bioinfo/src/client/js/colour.js" data-fl-scope="global"></script>
<script src="%imerss-bioinfo/src/client/js/i6/imerss-core.js"></script>
<script src="%imerss-bioinfo/src/client/js/i6/filters.js"></script>
<script src="%imerss-bioinfo/src/client/js/i6/tooltip.js"></script>
<script src="%imerss-bioinfo/src/client/js/i6/libreMap.js"></script>
<script src="%imerss-bioinfo/src/client/js/i6/polygonDraw.js"></script>
<script src="../js/story.js"></script>
<style src="%imerss-bioinfo/src/client/css/maplibre-gl.css"></style>
<style src="%imerss-bioinfo/src/client/css/mapbox-gl-draw.css"></style>
<script>
"use strict";

// The map of the story page, whose style holds the layers of every pane's map, as gathered by storyBuild.js. The
// layers of the active pane are shown, and the camera moved to it. The grid of observations is shown for panes which
// ask for it. A pane's selectable regions are selected by clicking on them or on the rows of its legend, which for a
// pane coloured by reporting status selects a status instead
fluid.def("bioreportr.storyMap", {
    $layers: ["hortis.libreMap.withTiles", "hortis.libreMap.esriTiles", "hortis.libreMap.withPolygonDraw", "hortis.libreMap.withObsGridLegend",
        "hortis.libreObsMap"],
    legendPosition: "bottom-left",
    // Flights between panes whose zoom differs greatly take slowZoomDuration, others the map's zoomDuration
    slowZoomDuration: 3000,
    // Clearing the filters returns the map to the active pane's camera, or else the first pane's which has one
    homeCamera: "$compute:bioreportr.storyMap.homeCamera({storyPage}.mapData, {storyPage}.activePaneKey)",
    cartoKeys: {
        localhost: "cb1_4hrx_2_3dcc491b6c32aa8e72a242f0",
        imerss: "cb1_4hrx_1_114bebb1982ec5829bdf5497"
    },
    style: "$compute:bioreportr.storyMap.initialStyle({storyPage}.mapData.style, {self}.cartoKeys, {global}.location)",
    fillPatterns: "{storyPage}.mapData.fillPatterns",
    gridResolution: "{storyPage}.gridResolution",
    gridVisible: "{storyPage}.activePane.visibleGrid",
    maxObsCountOverride: "{storyPage}.activePane.maxObsCountOverride",
    // The proportion of the maximum count which each cell of the grid shows - see bioreportr.storyMap.weibullCount
    countTransform: "bioreportr.storyMap.weibullCount",
    inverseCountTransform: "bioreportr.storyMap.inverseWeibullCount",
    // A selected record hides the grid only while few enough records are in view - see bioreportr.storyMap.showMarkers
    showMarkers: "$compute:bioreportr.storyMap.showMarkers({self}.gridVisible, {self}.viewportObs.inView, {self}.markerThreshold, {self}.selectedRecord)",
    // The grid counts records of every type of evidence, not only observations
    legendMarkup: `$compute:bioreportr.storyMap.obsGridLegendMarkup({self}.obsQuantiser.grid, {self}.fillStops, {self}.legendStops,
        {self}.maxObsCountOverride, {self}.inverseCountTransform, {self}.obsQuantiser.longResolution, {self}.obsQuantiser.baseLatitude)`,
    // A summary of a map cell, by the reporting status of its species - see bioreportr.cellTooltip
    gridSelector: {
        $component: {
            renderTooltip: "$method:bioreportr.cellTooltip.render({libreMap}.obsQuantiser.grid, {vizLoader}.taxa.rowById, {0}:cellId)"
        }
    },
    // The card of a record shows its date without its time
    obsTooltipValues: "bioreportr.obsTooltipValues",
    recordSelector: {
        $component: {
            // The records are read again once their dates are held in full - see bioreportr.storyPage.loadDates
            recordIndex: "$compute:hortis.libreMap.recordIndex({vizLoader}.pkg, {self}.idField, {storyPage}.datesInFull)"
        }
    },
    // The map's own test for having loaded may miss it - see bioreportr.storyMap.whenLoaded
    readyMap: {
        $effect: [{
            namespace: "load",
            func: "bioreportr.storyMap.whenLoaded",
            args: "{self}.map"
        }]
    },
    showPane: "$effect:bioreportr.storyMap.showPane({self}, {self}.readyMap, {storyPage}.mapData, {storyPage}.activePaneKey, {storyPage}.activePane.satellite)",
    // The satellite tiles are neither drawn nor fetched for a pane shown over the pale base map
    showSatellite: "$effect:bioreportr.storyMap.showSatellite({self}.readyMap, {storyPage}.activePane.satellite)",
    // The map whose camera has been placed, which subsequently flies rather than jumps to each pane
    placedMap: {$transient: null},
    regionSelector: {
        $component: {
            $layers: "hortis.libreMap.clickHandler",
            handle: "$method:bioreportr.storyMap.handleRegionClick({storyPage}, {libreMap}.map, {0}:event, {storyPage}.activePane.selectableRegions)",
            resetSelection: "$method:bioreportr.storyPage.selectRegion({storyPage}, {self}.noRegion)",
            noRegion: null
        }
    },
    highlightRegion: "$effect:bioreportr.storyMap.highlightRegion({self}.readyMap, {storyPage}.selectedRegion, {storyPage}.mapData)",
    // A pane opened from one without a map is placed on its camera once the map has its size - see
    // bioreportr.storyMap.recentre
    recentreState: "$compute:bioreportr.storyMap.recentreState({$oldValue}, {self}.readyMap, {storyPage}.mapData, {storyPage}.activePane)",
    recentre: "$effect:bioreportr.storyMap.recentre({self}.recentreState)",
    // On a phone one finger scrolls the page past the map, and two move the map - see bioreportr.storyMap.phoneGestures
    phoneGestures: "$effect:bioreportr.storyMap.phoneGestures({self}.readyMap, {global})",
    legendRows: "$compute:bioreportr.storyMap.legendRows({storyPage}.activePane, {storyPage}.regionIndirectionRows, {storyPage}.mapData.style.layers)",
    legendRowsMarkup: "$compute:bioreportr.storyMap.legendMarkup({self}.legendRows, {storyPage}.selectedStatus, {storyPage}.selectedRegion)",
    regionLegend: {
        $bindable: {
            bind: "bioreportr.storyMap.addRegionLegend({self}.readyMap, {storyPage}, {global}.document)",
            onceOnly: true
        }
    },
    renderRegionLegend: "$effect:bioreportr.storyMap.renderRegionLegend({self}.regionLegend, {self}.legendRowsMarkup)",
    sizeTracker: {
        $bindable: {
            bind: "bioreportr.storyMap.trackSize({self}.map, {self}.mapContainer, {global})",
            unbind: "bioreportr.storyMap.untrackSize({boundValue})",
            onceOnly: true
        }
    }
});

// The proportion of the maximum count shown by each cell of the map's grid is scaled by a Weibull distribution, so
// that the few cells with very many records do not wash out the rest - see the legend
bioreportr.storyMap.weibullCount = (x, maxCount) => maxCount < 200 ? x : 1 - Math.exp(-Math.pow(x / 0.012, 0.5));

bioreportr.storyMap.inverseWeibullCount = (x, maxCount) => maxCount < 200 ? x : 0.012 * Math.pow(-Math.log(1 - x), 1 / 0.5);

/**
 * Determine whether markers are shown in place of the grid - whilst few enough records fall within the viewport. A
 * selected record keeps its marker at any zoom (see hortis.libreMap.markerRows), but zooming out until more records are
 * in view brings the grid back beneath it, rather than leaving the map empty but for that marker until it is deselected.
 * @param {Boolean} gridVisible - Whether the grid is visible
 * @param {Number} inView - The number of filtered records within the viewport
 * @param {Number} threshold - The number of records within the viewport at most which markers are shown
 * @param {Object|null} selectedRecord - The selected record, if any
 * @return {Boolean} `true` if markers are shown in place of the grid
 */
bioreportr.storyMap.showMarkers = function (gridVisible, inView, threshold, selectedRecord) {
    return inView <= threshold && (!!selectedRecord || gridVisible && inView > 0);
};

/**
 * Render the legend of the map's grid, which counts records of every type of evidence, not only observations.
 * @param {...any} args - The arguments of hortis.libreMap.obsGridLegendMarkup
 * @return {String} The legend's markup
 */
bioreportr.storyMap.obsGridLegendMarkup = function (...args) {
    return hortis.libreMap.obsGridLegendMarkup(...args)
        .replace("title=\"Number of observations falling within each grid cell\">Observation count", "title=\"Number of records falling within each grid cell\">Record count")
        .replace(/ observations"/g, " records\"");
};

/**
 * Wait for a map to load, as hortis.libreMap.whenLoaded does, but also when its "load" has already been fired.
 * MapLibre fires "load" only once, and `map.loaded()` is false again whenever the map has something to redraw, e.g. after
 * a resize. Should the map's data arrive at such a moment after the "load", a listener for "load" alone would wait
 * for ever, leaving the map blank. "idle" is fired whenever the map finishes drawing, so either will do.
 * TODO: offer upstream to imerss-bioinfo's libreMap.js, and remove once its release holds it
 * @param {maplibregl.Map} map - The map
 * @return {maplibregl.Map|Promise<maplibregl.Map>} The map if it has loaded, or else a promise for it once it has
 */
bioreportr.storyMap.whenLoaded = function (map) {
    return map.loaded() ? map : new Promise(resolve => {
        const loaded = () => {
            map.off("load", loaded);
            map.off("idle", loaded);
            resolve(map);
        };
        map.on("load", loaded);
        map.on("idle", loaded);
    });
};
</script>
