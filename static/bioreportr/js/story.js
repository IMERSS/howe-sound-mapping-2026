/*
Copyright 2025-2026 Antranig Basman
Licensed under the Educational Community License (ECL), Version 2.0 or the New
BSD license. You may not use this file except in compliance with one these
Licenses.
You may obtain a copy of the ECL 2.0 License and BSD License at
https://github.com/fluid-project/infusion/raw/master/Infusion-LICENSE.txt
*/

"use strict";

/* global Papa */

// The story map of a bioReportR project. Its panes are written by the project's src/js/storyBuild.js from the HTML knitted from its
// R Markdown. The pane shown is held in the URL's hash, from which the story page computes it before anything is
// rendered - see bioreportr-storyPage.vue - so that everything which depends on the pane - its tab, its section, the
// map's layers and camera, the filters - is first rendered for the pane the URL names.

// noinspection ES6ConvertVarToLetConst // otherwise this is a duplicate on minifying
var bioreportr = fluid.registerNamespace("bioreportr");
// noinspection ES6ConvertVarToLetConst // otherwise this is a duplicate on minifying
var hortis = fluid.registerNamespace("hortis");

// Namespaces of components defined in Single File Components, whose functions are defined here
fluid.registerNamespace("bioreportr.storyPage");
fluid.registerNamespace("bioreportr.storyPane");
fluid.registerNamespace("bioreportr.storyMap");
fluid.registerNamespace("bioreportr.pageFragment");

/**
 * @typedef {Object} Binding
 * @property {Function} listen - `(target, type, handler, options)`: add a DOM listener, removed on disposal
 * @property {Function} onMap - `(map, type, ...args)`: add a MapLibre listener, as `map.on(type, ...args)`, removed on
 * disposal by `map.off` with the same arguments
 * @property {Function} element - `(element)`: hold an element added to the page, removed on disposal, and return it
 * @property {Function} onDispose - `(fn)`: run a function on disposal
 * @property {Function} dispose - Remove everything added, in reverse order
 */

/**
 * Begin a record of the listeners and elements which bind some behaviour to a map or a document, so that they can be
 * removed together - the value bound by a `$bindable`, whose `unbind` is bioreportr.unbind. The bindable binds afresh
 * should its map or document change, and unbinds as its component is destroyed, so that each is bound once only.
 * @return {Binding} The binding
 */
bioreportr.binding = function () {
    const disposers = [];
    return {
        listen(target, type, handler, options) {
            target.addEventListener(type, handler, options);
            disposers.push(() => target.removeEventListener(type, handler, options));
        },
        onMap(map, type, ...args) {
            map.on(type, ...args);
            disposers.push(() => map.off(type, ...args));
        },
        element(element) {
            disposers.push(() => element.remove());
            return element;
        },
        onDispose(fn) {
            disposers.push(fn);
        },
        dispose() {
            disposers.splice(0).reverse().forEach(fn => fn());
        }
    };
};

/**
 * Remove what a binding added - the `unbind` of a `$bindable` whose binder returns a binding - see bioreportr.binding.
 * @param {Binding|undefined} binding - The binding, if one was made
 */
bioreportr.unbind = function (binding) {
    fluid.unwrapProxy(binding)?.dispose?.();
};

/**
 * The settings of a pane, which govern what the story page shows alongside it.
 * @typedef {Object} PaneSettings
 * @property {String} paneKey - The pane's key, the name of the R Markdown file it was knitted from
 * @property {String} title - The pane's title
 * @property {String} shortTitle - The pane's title as shown in its tab
 * @property {String|null} file - The file holding the pane's section, relative to the story's material - null if the
 *     section is written into the template of the pane's component
 * @property {String} [paneComponent] - The name of the component rendering the pane's section, defined in a Single
 *     File Component into whose template storyBuild.js writes the section
 * @property {String[]} layers - The names of the pane handler layers its front matter names, e.g. "reknitr.obsMapPaneHandler"
 * @property {Boolean} [visibleMap] - Whether the map is shown
 * @property {Boolean} [visibleGrid] - Whether the map's grid of observations is shown
 * @property {Boolean} [satellite] - Whether the map is shown over satellite imagery in place of the pale base map
 * @property {Boolean} [visibleFilters] - Whether the filters of observations are applied and shown
 * @property {Boolean} [visibleObsFilters] - Whether the panel of filters is shown
 * @property {Boolean} [visibleObsTable] - Whether the table of observations is shown
 * @property {Boolean} [visibleListDownload] - Whether the Download list panel is shown beneath the filters' panel
 * @property {Boolean} [visibleVizControls] - Whether the filters and checklist are shown
 * @property {Boolean} [visibleSolow] - Whether the controls of the extirpation risk analysis are shown
 * @property {String} [regionField] - The field of the region indirection table whose regions the pane's map shows
 * @property {String[]} [selectableRegions] - The ids of the layers of the pane's map which may be selected
 */

// The settings implied by each pane handler layer a pane's front matter may name, as its paneHandlerLayers - the names
// are those of the R Markdown already written, e.g. "reknitr.solowPaneHandler"
bioreportr.paneLayerDefaults = {
    "reknitr.obsMapPaneHandler": {
        visibleMap: true,
        visibleGrid: true,
        visibleFilters: true,
        visibleObsFilters: true,
        visibleObsTable: true,
        visibleListDownload: true,
        visibleVizControls: true
    },
    "reknitr.solowPaneHandler": {
        visibleMap: true,
        visibleVizControls: true,
        visibleSolow: true
    }
};

// The settings of a pane which names no layer - every setting has a value, so that one a pane lacks is not unavailable
bioreportr.paneBaseSettings = {
    visibleMap: false,
    visibleGrid: false,
    // Whether the map is shown over satellite imagery, whose tiles are heavier, in place of the pale base map
    satellite: false,
    visibleFilters: false,
    visibleObsFilters: false,
    visibleObsTable: false,
    visibleListDownload: false,
    visibleVizControls: false,
    visibleSolow: false,
    // Whether the filters and checklist fold away once a taxon is chosen, as on the curation pane
    foldVizControlsOnTaxon: false,
    regionField: null,
    selectableRegions: [],
    maxObsCountOverride: null,
    dataFile: null,
    // Sliders of the pane's data widgets which filter observations by year, each with members `widgetId`, and
    // optionally `animate` and `delay`
    sliders: [],
    // Whether the pane's data widgets are resized to the height of the data area as well as its width
    resizeHeight: false,
    // iNaturalist panels shown in the pane's data pane, each the options of bioreportr.iNatPanel.options
    iNatPanels: []
};

bioreportr.paneLayerDefaults["bioreportr.statusPaneHandler"] = bioreportr.paneLayerDefaults["reknitr.obsMapPaneHandler"];

/**
 * Compute the settings of each pane of a story, from the defaults of the layers named by its front matter, the front
 * matter itself, and any overrides supplied for it by the project.
 * @param {Object[]} paneRecords - The records of panes.json, as written by storyBuild.js
 * @param {Object<String, Object>} paneOverrides - Map of pane key to settings overriding those of the pane's record,
 * which may also name further layers
 * @return {PaneSettings[]} The settings of each pane, in order
 */
bioreportr.storyPage.paneSettings = function (paneRecords, paneOverrides) {
    return paneRecords.map(record => {
        const override = paneOverrides[record.paneKey] || {};
        const layers = [...record.layers, ...(override.layers || [])];
        const defaults = Object.assign({}, bioreportr.paneBaseSettings, ...layers.map(layer => bioreportr.paneLayerDefaults[layer] || {}));
        return {...defaults, ...record, ...override, layers};
    });
};

/**
 * Determine the pane to be shown - the one chosen, or else the first.
 * @param {String} [selectedPaneKey] - The key of the pane chosen, e.g. as held in the URL, if any is
 * @param {PaneSettings[]} panes - The settings of each pane
 * @return {String} The key of the pane to be shown
 */
bioreportr.storyPage.activePaneKey = function (selectedPaneKey, panes) {
    return panes.some(pane => pane.paneKey === selectedPaneKey) ? selectedPaneKey : panes[0].paneKey;
};

bioreportr.storyPage.activePane = (panes, activePaneKey) => panes.find(pane => pane.paneKey === activePaneKey);

/**
 * Show a pane. Since the story page's `selectedPaneKey` refers to the URL's hash, the write is applied to the hash.
 * @param {bioreportr.storyPage} that - The story page
 * @param {String} paneKey - The key of the pane to be shown
 */
bioreportr.storyPage.selectPane = function (that, paneKey) {
    that.selectedPaneKey = paneKey;
};

bioreportr.storyPane.url = (storyBase, file) => storyBase + file;

/**
 * The layers of the component rendering a pane's section - that named by the `paneComponent` of its front matter, if
 * any, or else bioreportr.verbatimSection, rendering the section fetched from the pane's file verbatim.
 * @param {PaneSettings} pane - The pane's settings
 * @return {String[]} The names of the layers
 */
bioreportr.storyPane.sectionLayers = pane => [pane.paneComponent || "bioreportr.verbatimSection"];

// Loaded once the observations are filtered, from genuine data rather than placeholders
bioreportr.storyPage.loaded = (finalFilteredObs, ...isPlaceholders) => !fluid.withPlaceholder.any(...isPlaceholders);

// The longest in milliseconds that the page waits for the browser to fall idle before revealing it regardless
bioreportr.storyPage.revealTimeout = 4000;

// The longest in milliseconds that the page waits for its map to draw its first tiles before revealing it regardless
bioreportr.storyPage.mapRevealTimeout = 3000;

/**
 * Reveal the story page once it has loaded, its map has drawn its first tiles, and the browser has fallen idle - by
 * which time it has rendered everything derived from its genuine data, which happens over several tasks after it is
 * loaded, during which what was derived from its placeholders would otherwise show. Until its map has drawn, the map is
 * transparent, and whatever lies beneath it, e.g. the invitation to make a list, would show through. Nothing is
 * revealed where there is no browser, e.g. under hydrate.js, whose map never becomes ready, so that this never runs.
 * @param {bioreportr.storyPage} that - The story page, whose `revealed` is written
 * @param {Boolean} loaded - Whether the page's data is genuine
 * @param {maplibregl.Map} map - The page's map, as soon as it is made - not its readyMap, which awaits the style of
 *     mapData.json, which is fetched only once a pane needing it is shown
 * @param {Object} global - The global object, which supplies `requestIdleCallback` in a browser
 */
bioreportr.storyPage.reveal = function (that, loaded, map, global) {
    if (!loaded || that.revealed || !global.setTimeout || !global.document) {
        return;
    }
    let done = false;
    const revealWhenIdle = () => {
        if (!done) {
            done = true;
            if (global.requestIdleCallback) {
                global.requestIdleCallback(() => {
                    that.revealed = true;
                }, {timeout: bioreportr.storyPage.revealTimeout});
            } else {
                // e.g. Safari, which lacks requestIdleCallback
                global.setTimeout(() => {
                    that.revealed = true;
                }, 0);
            }
        }
    };
    const bare = fluid.unwrapProxy(map);
    // Revealed as soon as the map has loaded and drawn the tiles it has asked for - its "idle" - or straight away if it
    // already has
    if (bare?.once && !(bare.loaded?.() && bare.areTilesLoaded?.())) {
        bare.once("idle", revealWhenIdle);
        global.setTimeout(revealWhenIdle, bioreportr.storyPage.mapRevealTimeout);
    } else {
        revealWhenIdle();
    }
};

// The longest in milliseconds that the page, once loaded, stays hidden should its map never become ready, e.g. in a
// browser without WebGL - see bioreportr.storyPage.revealLater
bioreportr.storyPage.fallbackRevealTimeout = 8000;

/**
 * Reveal the story page some while after it has loaded, whether or not its map has become ready - see
 * bioreportr.storyPage.reveal, which reveals it sooner as its map is drawn.
 * @param {bioreportr.storyPage} that - The story page, whose `revealed` is written
 * @param {Boolean} loaded - Whether the page's data is genuine
 * @param {Object} global - The global object
 */
bioreportr.storyPage.revealLater = function (that, loaded, global) {
    if (loaded && global.setTimeout && global.document) {
        global.setTimeout(() => {
            that.revealed = true;
        }, bioreportr.storyPage.fallbackRevealTimeout);
    }
};

/**
 * Decide whether a checklist row is displayed, as hortis.acceptChecklistRowAS does - a species with subspecies or
 * varieties gives way to them - save that only the children which may themselves be displayed, those of rowFocus, count.
 * The story's data holds the taxa kept off the list beside its own, so that a listed species may have a child which the
 * checklist doesn't show unless the Checklist status filter chooses it - see bioreportr.checklistStatusFilter - and
 * would otherwise vanish with it.
 * TODO: offer upstream to imerss-bioinfo's checklist.js, and remove once its release holds it
 * @param {TaxonRow} row - The row
 * @param {String[]|false} filterRanks - The ranks displayed, or false for every rank
 * @param {Object<String, Boolean>} rowFocus - The rows which may be displayed
 * @return {Boolean} `true` if the row is displayed
 */
bioreportr.acceptChecklistRow = function (row, filterRanks, rowFocus) {
    const displayedChildren = (row.children || []).filter(child => rowFocus[child.id]);
    return hortis.acceptChecklistRowAS({...row, children: displayedChildren}, filterRanks, rowFocus);
};

/**
 * Decorate a checklist row with the icon of its taxon's reporting status, as hortis.blitzChecklistDecoration does, its
 * description borne as the icon's title attribute rather than an SVG <title> child - the page's tooltips, of
 * hortis.titleTooltips, show only titles borne as attributes, and the browser would otherwise show its own besides.
 * The description is kept for assistive technology as the icon's aria-label.
 * TODO: offer upstream to imerss-bioinfo's blitz.js, and remove once its release holds it
 * @param {TaxonRow} row - The checklist's taxon row
 * @return {VNode|null} The icon, or null if the taxon has no reporting status
 */
bioreportr.checklistDecoration = function (row) {
    const icon = hortis.blitzChecklistDecoration(row);
    if (!icon) {
        return null;
    }
    const titleNode = icon.children.find(child => child.tag === "title");
    const title = titleNode?.children?.[0]?.text || "";
    return {...icon,
        attrs: {...icon.attrs, title, role: "img", "aria-label": title},
        children: icon.children.filter(child => child !== titleNode)
    };
};

bioreportr.storyPage.isActive = (activePaneKey, paneKey) => activePaneKey === paneKey;

/**
 * Accumulate the panes which have been shown, from the panes previously accumulated - see `{$oldValue}`. The record is
 * the identical object until a pane is first shown, so that whatever depends on it recomputes only then.
 * @param {Object<String, Boolean>|undefined} previous - The panes accumulated so far, if any
 * @param {String} activePaneKey - The key of the pane shown
 * @return {Object<String, Boolean>} The key of each pane which has been shown, mapped to `true`
 */
bioreportr.storyPage.activatedPanes = function (previous, activePaneKey) {
    const last = fluid.unwrapProxy(previous) || {};
    return last[activePaneKey] ? last : {...last, [activePaneKey]: true};
};

/**
 * Compute the move from the pane last shown to the pane shown, from the previous move - see `{$oldValue}`.
 * @param {Object|undefined} previous - The previous move, if any
 * @param {String} activePaneKey - The key of the pane shown
 * @return {Object} Members `from`, the key of the pane last shown, or `undefined` as the page first shows a pane, and
 * `to`, the key of the pane shown
 */
bioreportr.storyPage.paneTransition = (previous, activePaneKey) => ({from: fluid.unwrapProxy(previous)?.to, to: activePaneKey});

/**
 * Read the markup of a `<template>` element of the document holding a component, e.g. site navigation rendered into
 * the page by Hugo, which is to be rendered within the component's own template.
 * @param {Element} container - An element of the document
 * @param {String} templateId - The id of the `<template>` element
 * @return {String} The markup of its content, or the empty string if there is no such element
 */
bioreportr.pageFragment.markup = function (container, templateId) {
    const template = container.ownerDocument.getElementById(templateId);
    return template ? template.innerHTML : "";
};

/**
 * Fetch the text of a file.
 * @param {String} url - The URL of the file
 * @return {Promise<String>} A promise for the file's text
 */
bioreportr.fetchText = function (url) {
    return fetch(url).then(response => response.ok ? response.text() : Promise.reject(response.status + " " + response.statusText + " fetching " + url));
};

/**
 * Load the libraries which draw R's HTML widgets - plotly, by far the largest script of the page, and htmlwidgets - only
 * once a pane which has widgets is first shown.
 * @param {Element} container - The pane's rendered container
 * @param {Boolean} active - Whether the pane is shown
 * @return {Object|Promise<Object>|Unavailable} The libraries, as `HTMLWidgets` and `Plotly`, or a promise for them, or an
 *     unavailable value until the pane is first shown. Both are null for a pane without widgets
 */
bioreportr.loadWidgetLibraries = function (container, active) {
    let togo = bioreportr.loadWidgetLibraries.none;
    if (container.querySelector?.(".html-widget")) {
        if (active) {
            bioreportr.loadWidgetLibraries.loading ||= bioreportr.loadWidgetLibraries.urls.reduce((loaded, url) =>
                loaded.then(() => bioreportr.loadScript(url)), Promise.resolve()).then(() => {
                bioreportr.loadWidgetLibraries.loaded = {HTMLWidgets: window.HTMLWidgets, Plotly: window.Plotly};
                return bioreportr.loadWidgetLibraries.loaded;
            });
        }
        togo = bioreportr.loadWidgetLibraries.loaded || bioreportr.loadWidgetLibraries.loading ||
            fluid.unavailable({message: "The pane has not been shown", variety: "I/O"});
    }
    return togo;
};

bioreportr.loadWidgetLibraries.none = {HTMLWidgets: null, Plotly: null};

// In the order in which they are loaded, relative to the story page, served at /story/
bioreportr.loadWidgetLibraries.urls = ["plotly-2.1.1.js", "htmlwidgets.js", "htmlwidgets-plotly.js"].map(file => "../bioreportr/vendor/" + file);

/**
 * Load a script into the page.
 * @param {String} url - The URL of the script
 * @return {Promise} A promise resolved once it has run
 */
bioreportr.loadScript = function (url) {
    return new Promise((resolve, reject) => {
        const script = document.createElement("script");
        script.src = url;
        script.onload = resolve;
        script.onerror = () => reject(new Error("Failed to load " + url));
        document.head.appendChild(script);
    });
};

/**
 * Render any HTML widgets, e.g. plotly charts, within a pane which has been rendered, using the htmlwidgets library
 * which R's knitted output relies on. Each widget is rendered once - rendering every widget of the document, which
 * htmlwidgets does, skips those already rendered.
 * @param {Element} container - The pane's rendered container
 * @param {Object|null} HTMLWidgets - The htmlwidgets library, or null if the pane has no widgets
 * @return {Element[]} The widgets rendered
 */
bioreportr.storyPane.renderWidgets = function (container, HTMLWidgets) {
    HTMLWidgets?.staticRender();
    return [...container.querySelectorAll(".html-widget")];
};

/**
 * Show the layers of a story's map which belong to its active pane, by setting their opacity, and move the map's camera
 * to the pane's - jumping on the first occasion, and flying thereafter, slowly for a large change of zoom.
 * @param {bioreportr.storyMap} that - The map
 * @param {maplibregl.Map} map - The map, once its style has applied
 * @param {Object} mapData - The story's map data, as written by storyBuild.js
 * @param {String} activePaneKey - The key of the active pane
 * @param {Boolean} satellite - Whether the active pane is shown over satellite imagery, in place of the pale base map
 */
bioreportr.storyMap.showPane = function (that, map, mapData, activePaneKey, satellite) {
    const paneMap = mapData.panes[activePaneKey];
    const visible = paneMap?.layers || {};
    mapData.style.layers.forEach(layer => {
        const opacityProp = bioreportr.storyMap.opacityProperty(layer);
        if (opacityProp && map.getLayer(layer.id)) {
            // The pale base map lies beneath every pane but those shown over satellite imagery
            const isBase = layer.type === "raster" && mapData.style.sources[layer.source].type === "raster";
            const shown = isBase ? !satellite : visible[layer.id];
            // A raster layer fetches its images even while transparent, unless it is hidden
            if (layer.type === "raster") {
                map.setLayoutProperty(layer.id, "visibility", shown ? "visible" : "none");
            }
            map.setPaintProperty(layer.id, opacityProp, shown ? layer.paint?.[opacityProp] ?? 1 : 0);
        }
    });
    // The map whose camera has been placed flies, rather than jumps, to each pane
    const placed = that.placedMap === map;
    if (paneMap?.center) {
        if (placed) {
            const zoomRatio = Math.abs(Math.log(map.getZoom() / paneMap.zoom));
            map.flyTo({center: paneMap.center, zoom: paneMap.zoom, essential: true,
                duration: zoomRatio > 0.3 ? that.slowZoomDuration : that.zoomDuration});
        } else {
            map.jumpTo({center: paneMap.center, zoom: paneMap.zoom});
            that.placedMap = map;
        }
    } else if (!placed) {
        const camera = bioreportr.storyMap.firstCamera(mapData);
        if (camera) {
            map.jumpTo({center: camera.center, zoom: camera.zoom});
            that.placedMap = map;
        }
    }
};

/**
 * Show the satellite tiles for a pane which asks for them, and otherwise hide them, so that they are not fetched.
 * @param {maplibregl.Map} map - The map, once its style has applied
 * @param {Boolean} satellite - Whether the active pane is shown over satellite imagery
 */
bioreportr.storyMap.showSatellite = function (map, satellite) {
    const apply = () => map.getLayer("baseMap") && map.setLayoutProperty("baseMap", "visibility", satellite ? "visible" : "none");
    if (map.getLayer("baseMap")) {
        apply();
    } else {
        // The tiles are added by an effect of their own, which may yet be to run
        setTimeout(apply, 0);
    }
};

bioreportr.storyMap.opacityProperty = function (layer) {
    return {line: "line-opacity", fill: "fill-opacity", raster: "raster-opacity"}[layer.type] || null;
};

/**
 * Give the regions of records by name, in place of the ids which the data holds, for a download.
 * @param {Object[]} rows - The records
 * @param {Object[]} indirectionRows - The rows of the region indirection table. A region which belongs to a group, e.g. its
 *     category of protected area, has a further row for it, after that of its own name - see scripts/intersectShapes.R
 * @return {Object[]} Copies of the records, each region field holding the region's name, or as it was if it has none
 */
bioreportr.storyPage.withRegionNames = function (rows, indirectionRows) {
    const namesByField = {};
    indirectionRows.forEach(({regionField, id, label}) => {
        const names = namesByField[regionField] ??= new Map();
        if (!names.has(String(id))) {
            names.set(String(id), label);
        }
    });
    const fields = Object.entries(namesByField);
    return rows.map(row => {
        const togo = {...row};
        fields.forEach(([field, names]) => {
            if (field in togo) {
                togo[field] = names.get(String(togo[field])) ?? togo[field];
            }
        });
        return togo;
    });
};

/**
 * Prepare records for a download - their regions by name, and their fields under Darwin Core terms.
 * @param {Object[]} rows - The records
 * @param {Object[]} indirectionRows - The rows of the region indirection table
 * @param {Object<String, String>} terms - The story's darwinCoreTerms
 * @return {Object[]} The records to be downloaded
 */
bioreportr.storyPage.exportRows = (rows, indirectionRows, terms) => bioreportr.storyPage.withRegionNames(rows, indirectionRows)
    .map(row => Object.fromEntries(Object.entries(row)
        .map(([field, value]) => [terms[field] ?? field, value])
        .filter(([field]) => field)));

/**
 * Download the observations shown, as CSV.
 * @param {VizPackage} pkg - The data package
 * @param {Selection} selection - The observations shown
 * @param {Object[]} indirectionRows - The rows of the region indirection table
 * @param {Object<String, String>} terms - The story's darwinCoreTerms
 */
bioreportr.storyPage.downloadObs = function (pkg, selection, indirectionRows, terms) {
    const rows = bioreportr.storyPage.exportRows(hortis.selectionRows(pkg, selection), indirectionRows, terms);
    hortis.triggerDownload(Papa.unparse(rows), "text/csv;charset=utf-8;", "observations.csv");
};

/** Regions **/

/**
 * Select a region. Since the story page's `selectedRegion` refers to the URL's hash, the write is applied to the hash.
 * @param {bioreportr.storyPage} that - The story page
 * @param {String|null} region - The id of the region's layer, or null to clear the selection
 */
bioreportr.storyPage.selectRegion = function (that, region) {
    that.selectedRegion = region;
};

/**
 * Compute the predicates of the selection of a region - the observations in any region of the given fields bearing
 * its label.
 * @param {String|null} selectedRegion - The label of the selected region, if any
 * @param {Object[]} indirectionRows - The rows of the region indirection table
 * @param {String[]} fieldNames - The fields of regions which may be selected
 * @return {Object[]} The predicates
 */
bioreportr.regionSelectionPredicates = function (selectedRegion, indirectionRows, fieldNames) {
    const byField = {};
    if (selectedRegion) {
        indirectionRows.filter(row => row.label === selectedRegion && fieldNames.includes(row.regionField))
            .forEach(row => fluid.pushArray(byField, row.regionField, row.id));
    }
    const any = Object.entries(byField).map(([regionField, ids]) => ({field: regionField, op: "in", value: ids}));
    // A region with no row of the indirection selects nothing
    return selectedRegion ? [{any}] : [];
};

/**
 * Find the selectable region under a map event, if any.
 * @param {maplibregl.Map} map - The map
 * @param {Object} event - A MapLibre mouse event
 * @param {String[]} selectableRegions - The ids of the layers of the active pane which may be selected
 * @return {String|null} The region - the id of its layer, or, for a layer holding many regions, the property `region`
 * of the shape under the event - or null if there is none
 */
bioreportr.storyMap.eventToRegion = function (map, event, selectableRegions) {
    const features = map.queryRenderedFeatures(event.point);
    const match = features.find(feature => feature.layer.paint?.["fill-opacity"] > 0 && selectableRegions.includes(feature.layer.id));
    return match ? match.properties?.region || match.layer.id : null;
};

bioreportr.storyMap.handleRegionClick = function (storyPage, map, event, selectableRegions) {
    const region = bioreportr.storyMap.eventToRegion(map, event, selectableRegions);
    if (region) {
        storyPage.selectRegion(region);
    }
    return !!region;
};

/**
 * Outline the selected region on the map.
 * @param {maplibregl.Map} map - The map, once its style has applied
 * @param {String|null} selectedRegion - The selected region - the id of its layer, whose source is of the same name, or,
 * in a source holding many regions, the property `region` of its shape, or `group` of the shapes of a group of regions
 * @param {Object} [mapData] - The story's map data, as written by storyBuild.js, whose sources are searched for such
 * shapes - rather than the map's style, which would copy every source to be read
 */
bioreportr.storyMap.highlightRegion = function (map, selectedRegion, mapData) {
    if (map.getLayer("region-highlight")) {
        map.removeLayer("region-highlight");
    }
    const paint = {"line-color": "yellow", "line-width": 3};
    if (selectedRegion && map.getSource(selectedRegion)) {
        map.addLayer({id: "region-highlight", type: "line", source: selectedRegion, paint});
    } else if (selectedRegion && mapData) {
        const sources = mapData.style.sources;
        const holds = feature => feature.properties?.region === selectedRegion || feature.properties?.group === selectedRegion;
        const holding = Object.keys(sources).find(id => sources[id].data?.features?.some(holds));
        if (holding && map.getSource(holding)) {
            map.addLayer({id: "region-highlight", type: "line", source: holding, paint,
                filter: ["any", ["==", ["get", "region"], selectedRegion], ["==", ["get", "group"], selectedRegion]]});
        }
    }
};

/**
 * Compute whether the map was shown by the previous pane, from the previous value - see `{$oldValue}`. It takes every
 * argument of bioreportr.storyMap.recentre, so that it is recomputed whenever that runs.
 * @param {Object|undefined} previous - The previous value, if any
 * @param {maplibregl.Map} map - The story's map, once ready
 * @param {Object} mapData - The story's map data, with each pane's camera
 * @param {Object} activePane - The active pane's settings
 * @return {Object} Members `map`, `mapData` and `activePane`, as supplied, and `wasShown`, whether the same map was shown
 * by the previous pane, or `undefined` if there was none
 */
bioreportr.storyMap.recentreState = function (previous, map, mapData, activePane) {
    const last = fluid.unwrapProxy(previous);
    return {map, mapData, activePane, wasShown: last?.map === map && last.activePane ? !!last.activePane.visibleMap : undefined};
};

/**
 * Place the map on the active pane's camera again once it has its full size, when the previous pane hid it - e.g. on
 * moving from Lost Plants to the atlas. The story page moves the camera as the pane opens, when the map is still without
 * size, which leaves it centred in the wrong place once the map has grown. A pane whose settings have `framesItself`,
 * which places the map by a camera of its own, is left alone.
 * @param {Object} state - As computed by bioreportr.storyMap.recentreState - the story's map, once ready, its map data,
 * with each pane's camera, the active pane's settings, with its `paneKey`, `visibleMap` and any `framesItself`, and
 * whether the previous pane showed the map
 */
bioreportr.storyMap.recentre = function (state) {
    const {map, mapData, activePane, wasShown} = fluid.unwrapProxy(state);
    if (map && activePane) {
        const camera = mapData?.panes?.[activePane.paneKey];
        if (wasShown === false && activePane.visibleMap && camera?.center && !activePane.framesItself) {
            hortis.libreMap.afterLayout(map, () => {
                map.resize();
                map.jumpTo({center: camera.center, zoom: camera.zoom});
            });
        }
    }
};

/**
 * On a phone, where the map spans the screen and the page scrolls past it, let one finger scroll the page and two move
 * the map, as MapLibre's cooperative gestures do, so that the map can't trap the reader. Larger screens are unchanged.
 * @param {maplibregl.Map} map - The story's map, once ready
 * @param {Window} window - The window holding the story page
 */
bioreportr.storyMap.phoneGestures = function (map, window) {
    if (map && map.cooperativeGestures) {
        const phone = window.matchMedia("(max-width: 767.98px)");
        const apply = () => phone.matches ? map.cooperativeGestures.enable() : map.cooperativeGestures.disable();
        apply();
        phone.addEventListener("change", apply);
    }
};

/** Legend of regions or statuses **/

/**
 * Compute the rows of the legend of the active pane's map - one per status, for a pane whose map is coloured by
 * reporting status, or else one per region of the pane's region field.
 * @param {PaneSettings} pane - The active pane
 * @param {Object[]} indirectionRows - The rows of the region indirection table
 * @param {Object[]} styleLayers - The layers of the map's style
 * @return {Object[]} The rows, each with members `key`, `label`, `colour` and `selects`, the selection it makes -
 * "status" or "region"
 */
bioreportr.storyMap.legendRows = function (pane, indirectionRows, styleLayers) {
    let togo = [];
    if (pane.regionField === "!statusAsRegion") {
        togo = Object.entries(pane.statusColors || {}).map(([label, colour]) => ({
            key: label === "historical" ? "unconfirmed" : label, label, colour, selects: "status"
        }));
    } else if (pane.regionField) {
        const layerById = Object.fromEntries(styleLayers.map(layer => [layer.id, layer]));
        togo = indirectionRows.filter(row => row.regionField === pane.regionField).map(row => ({
            key: row.label, label: row.label, colour: layerById[row.label]?.paint?.["fill-color"] || "transparent", selects: "region"
        }));
    }
    return togo;
};

/**
 * Render the markup of a legend.
 * @param {Object[]} rows - The legend's rows, as computed by `bioreportr.storyMap.legendRows`
 * @param {String|null} selectedStatus - The selected reporting status, if any
 * @param {String|null} selectedRegion - The selected region, if any
 * @return {String} The legend's markup
 */
bioreportr.storyMap.legendMarkup = function (rows, selectedStatus, selectedRegion) {
    return rows.map(row => {
        const selected = row.key === (row.selects === "status" ? selectedStatus : selectedRegion);
        return `<div class="imerss-legend-row${selected ? " imerss-selected" : ""}" data-key="${row.key}" data-selects="${row.selects}">` +
            "<span class=\"imerss-legend-icon\"></span>" +
            `<span class="imerss-legend-preview" style="background-color: ${row.colour}"></span>` +
            `<span class="imerss-legend-label">${row.label}</span></div>`;
    }).join("\n");
};

/**
 * Add an empty legend to a map as a control, whose rows select a status or region when clicked.
 * @param {maplibregl.Map} map - The map
 * @param {bioreportr.storyPage} storyPage - The story page, whose selection the rows make
 * @param {Document} dokkument - The document holding the map
 * @return {Object} The control, whose `container` is the legend's element
 */
bioreportr.storyMap.addRegionLegend = function (map, storyPage, dokkument) {
    const container = dokkument.createElement("div");
    container.classList.add("mxcw-legend", "mxcw-region-legend", "maplibregl-ctrl");
    container.addEventListener("click", event => {
        const row = event.target.closest("[data-key]");
        if (row && row.dataset.selects === "status") {
            storyPage.selectedStatus = row.dataset.key === storyPage.selectedStatus ? null : row.dataset.key;
        } else if (row) {
            storyPage.selectRegion(row.dataset.key);
        }
    });
    const control = {container, onAdd: () => container, onRemove: () => container.remove()};
    map.addControl(control, "bottom-right");
    return control;
};

bioreportr.storyMap.renderRegionLegend = function (control, markup) {
    control.container.innerHTML = markup;
    hortis.toggleClass(control.container, "mxcw-hidden", !markup);
};

/** Carto keys **/

/**
 * Substitute the Carto API key, written ${CARTO_API_KEY}, into the tile URLs of any source of a style whose key includes "carto-" - the key for
 * localhost when the page is served from there, and otherwise the project's.
 * @param {Object} style - The map's style
 * @param {Object<String, String>} cartoKeys - Map of "localhost" and "imerss" to Carto API keys
 * @param {Location} location - The location of the page
 * @return {Object} The style, with the keys substituted
 */
bioreportr.storyMap.styleWithCartoKeys = function (style, cartoKeys, location) {
    const key = cartoKeys[String(location?.href).includes("//localhost") ? "localhost" : "imerss"];
    const sources = fluid.transform(style.sources, (source, sourceKey) => sourceKey.includes("carto-") && source.tiles ?
        {...source, tiles: source.tiles.map(tile => tile.split("${CARTO_API_KEY}").join(key))} : source);
    return {...style, sources};
};

/**
 * The style first given to the map, whose layers are transparent until bioreportr.storyMap.showPane shows those of the
 * active pane - otherwise the layers of every pane would be drawn over the grid while the map loads.
 * @param {Object} style - The style of the story's map data
 * @param {Object<String, String>} cartoKeys - The Carto API keys
 * @param {Location} [location] - The page's location
 * @return {Object} The style
 */
bioreportr.storyMap.initialStyle = function (style, cartoKeys, location) {
    const togo = bioreportr.storyMap.styleWithCartoKeys(style, cartoKeys, location);
    const layers = togo.layers.map(layer => {
        const opacityProp = bioreportr.storyMap.opacityProperty(layer);
        const layout = layer.type === "raster" ? {layout: {...layer.layout, visibility: "none"}} : {};
        return opacityProp ? {...layer, ...layout, paint: {...layer.paint, [opacityProp]: 0}} : layer;
    });
    return {...togo, layers};
};

/** Data panes and their widgets **/

fluid.registerNamespace("bioreportr.dataPane");
fluid.registerNamespace("bioreportr.choroplethSlider");

/**
 * Fetch the markup of a pane's data widgets, if it has any.
 * @param {String} storyBase - The directory of the story's material
 * @param {String|null} dataFile - The file holding the widgets, or null if the pane has none
 * @return {String|Promise<String>} The markup, or the empty string if the pane has no widgets
 */
bioreportr.dataPane.fetch = function (storyBase, dataFile) {
    return dataFile ? bioreportr.fetchText(storyBase + dataFile) : "";
};

/**
 * Resize the plotly widgets of a data pane to the width of the data area whenever the pane is shown - a widget
 * rendered whilst hidden has no width.
 * @param {Element[]} widgets - The rendered widgets
 * @param {Boolean} active - Whether the pane is shown
 * @param {Boolean} resizeHeight - Whether the widgets are also resized to the height of the data area
 * @param {Object|null} Plotly - The plotly library, or null if the pane has no widgets
 */
bioreportr.dataPane.resize = function (widgets, active, resizeHeight, Plotly) {
    if (active && Plotly) {
        // A pane shown as the page loads is shown before htmlwidgets has drawn its plots, so wait a little for each
        const fit = (widget, tries) => {
            const holder = widget.closest(".mxcw-data");
            if (holder && holder.clientWidth > 0 && widget.layout) {
                Plotly.relayout(widget, resizeHeight ? {width: holder.clientWidth, height: holder.clientHeight} : {width: holder.clientWidth});
            } else if (tries > 0) {
                setTimeout(() => fit(widget, tries - 1), 100);
            }
        };
        setTimeout(() => widgets.forEach(widget => fit(widget, 50)), 0);
    }
};

/**
 * Find the widget driving a slider among a data pane's rendered widgets.
 * @param {Element[]} widgets - The rendered widgets
 * @param {String} widgetId - The `mx_widgetId` of the widget
 * @return {Element|Unavailable} The widget, or an unavailable value if it has not been rendered
 */
bioreportr.choroplethSlider.element = function (widgets, widgetId) {
    const widget = widgets.find(element => element.dataset.widgetId === widgetId);
    return widget && widget.layout ? widget : fluid.unavailable({message: "Widget " + widgetId + " has not been rendered", variety: "I/O"});
};

/**
 * Bind to the slider of a plotly widget, writing the index of its step into the slider component. If `animate` is
 * set, the slider steps on a timer whilst its pane is shown, until the user moves it.
 * @param {bioreportr.choroplethSlider} that - The slider component
 * @param {Element} element - The widget
 * @param {Object} Plotly - The plotly library
 * @return {Object} A record of the binding, to be supplied to `bioreportr.choroplethSlider.unbind`
 */
bioreportr.choroplethSlider.bind = function (that, element, Plotly) {
    const record = {element, timer: null};
    that.labels = element.layout.sliders[0].steps.map(step => step.label);
    const show = index => {
        Plotly.relayout(element, {"sliders.0.active": index});
        Plotly.restyle(element, {visible: element.layout.sliders[0].steps[index].args[1]});
        that.sliderIndex = index;
    };
    // The slider opens, and rests, on a year held in the URL
    const opening = that.isActive ? that.labels.findIndex(label => String(label) === that.chosenYear) : -1;
    if (opening === -1) {
        that.sliderIndex = element.layout.sliders[0].active || 0;
    } else {
        show(opening);
    }
    record.listener = e => {
        that.sliderIndex = e.slider.active;
        that.chosenYear = String(that.labels[e.slider.active]);
        bioreportr.choroplethSlider.stop(record);
    };
    element.on("plotly_sliderchange", record.listener);
    if (that.slider.animate && opening === -1) {
        record.timer = setInterval(() => {
            if (that.isActive) {
                const sliders = element.layout.sliders[0];
                show((sliders.active + 1) % sliders.steps.length);
            }
        }, that.slider.delay || 1000);
    }
    return record;
};

bioreportr.choroplethSlider.stop = function (record) {
    if (record.timer) {
        clearInterval(record.timer);
        record.timer = null;
    }
};

bioreportr.choroplethSlider.unbind = function (record) {
    record.element.removeListener?.("plotly_sliderchange", record.listener);
    bioreportr.choroplethSlider.stop(record);
};

bioreportr.choroplethSlider.filterState = function (labels, sliderIndex) {
    return labels.length > 0 ? +labels[sliderIndex] : null;
};


/**
 * Compute the predicates of a filter of the observations to those made up to the year of the slider's step. An
 * observation without a year is read as of year 0, as it was before observations were queried, and so passes.
 * @param {Number|null} filterState - The year, or null if the slider is not bound
 * @return {Object[]} The predicates
 */
bioreportr.choroplethSlider.predicates = filterState => filterState === null ? [] :
    [{any: [{field: {year: "eventDate"}, op: "isNull"}, {field: {year: "eventDate"}, op: "<=", value: filterState}]}];

/** Summaries shown in tooltips, e.g. of a cell of the map's grid **/

fluid.registerNamespace("bioreportr.tip");
fluid.registerNamespace("bioreportr.cellTooltip");

// The colour of each reporting status, as given in the statusColors of each story's Atlas pane
bioreportr.statusColours = {confirmed: "#5a96d2", unconfirmed: "#decb90", new: "#7562b4"};

// Counts are shown plainly, without separators of thousands
bioreportr.formatCount = count => String(count);

bioreportr.year = eventDate => String(eventDate ?? "").substring(0, 4);

/**
 * Write out the date of a record as fully as it was given, e.g. "July 18, 1967", "August 1914" or "1915" - of a period,
 * its first and last years if they differ, or else the date on which it began.
 * @param {String} eventDate - The date, in the ISO 8601 form of Darwin Core
 * @return {String} The date, empty if there is none
 */
bioreportr.dateText = function (eventDate) {
    const [first, last] = String(eventDate ?? "").split("/");
    const [, year, month, day] = /^(\d{4})(?:-(\d\d))?(?:-(\d\d))?/.exec(first) || [];
    const lastYear = /^\d{4}(?!\d)/.exec(last || "")?.[0];
    return !year ? "" : lastYear && lastYear !== year ? `${year}\u2013${lastYear}` : !month ? year :
        new Date(Date.UTC(year, month - 1, day || 1)).toLocaleDateString("en-CA",
            {year: "numeric", month: "long", day: day && "numeric", timeZone: "UTC"});
};

/**
 * Load the dates of the records in full once the page is shown, so that its first display doesn't wait for them. Until
 * then, a date known only to its year or month reads as the first day of it - see `detailed` of hortis.dataLoader.
 * @param {bioreportr.storyPage} storyPage - The story page, whose package is read within, so that nothing is loaded early
 * @param {Boolean} revealed - Whether the page is shown
 * @return {VizPackage|null} The package with its details, or `null` until the page is shown
 */
bioreportr.storyPage.loadDates = (storyPage, revealed) => revealed ? storyPage.dataLoader.detailed : null;

bioreportr.storyPage.markDatesInFull = function (storyPage, detailed) {
    if (detailed) {
        storyPage.datesInFull = true;
    }
};

/**
 * Read a taxon's records again once their dates are held in full, leaving those drawn on the map as they are.
 * @param {VizPackage} pkg - The data package
 * @param {Object[]} rows - The records
 * @param {Boolean} datesInFull - Whether their dates are held in full
 * @return {Object[]} The records
 */
bioreportr.recordsInFull = (pkg, rows, datesInFull) => datesInFull ?
    hortis.qdl.rowObjects(fluid.unwrapProxy(pkg).tables.obs, rows.map(row => row[hortis.qdl.rowIndexSymbol])) : rows;

// The values of the card of a record on the map - as hortis.libreMap.obsTooltipValues, but with its date alone, without its time
bioreportr.obsTooltipValues = (row, rowById) => ({
    ...hortis.libreMap.obsTooltipValues(row, rowById),
    eventDate: bioreportr.eventDay(row.eventDate) || "Unknown"
});

bioreportr.obsDateComparator = (a, b) => a.eventDate < b.eventDate ? -1 : a.eventDate > b.eventDate ? 1 : 0;

bioreportr.tip.heading = text => `<div class="mxcw-tip-heading">${text}</div>`;

/**
 * Render a list of labelled values as bars, each in proportion to the largest.
 * @param {Array[]} entries - Each entry's label, its value and optionally the text shown for its value
 * @return {String} The markup of the bars
 */
bioreportr.tip.bars = function (entries) {
    const encode = hortis.dataTable.encode;
    const max = Math.max(1, ...entries.map(([, value]) => value));
    return `<div class="mxcw-tip-bars">${entries.map(([label, value, text]) => `
        <span class="mxcw-tip-label" title="${encode(label)}">${encode(label)}</span>
        <span class="mxcw-tip-track"><span class="mxcw-tip-bar" style="width:${value / max * 100}%"></span></span>
        <span class="mxcw-tip-value">${text || bioreportr.formatCount(value)}</span>`).join("")}</div>`;
};

// The reporting statuses, in the order in which a cell's summary shows them, with the labels of its key
bioreportr.cellTooltip.statuses = [["unconfirmed", "Historical"], ["new", "Newly reported"], ["confirmed", "Confirmed"]];

bioreportr.cellTooltip.plural = (count, noun) => `${bioreportr.formatCount(count)} ${noun}${count === 1 ? "" : "s"}`;

/**
 * Render the summary of a cell of the map's grid: how many of its species, and of its records, are of each reporting
 * status - historical, newly reported and confirmed - with a bar of its species by status. What is known of any one
 * species is left to the panes, where it is chosen.
 * @param {Object} grid - The grid of records, whose buckets index the records gridded
 * @param {Object<String, TaxonRow>} rowById - Taxon rows indexed by id
 * @param {String} cellId - The id of the cell
 * @return {String|null} The markup for the summary, or null if the cell holds no records
 */
bioreportr.cellTooltip.render = function (grid, rowById, cellId) {
    const bucket = grid.buckets[cellId];
    let togo = null;
    if (bucket) {
        const taxa = Object.entries(grid.taxaOf(cellId)).filter(([taxonId]) => rowById[taxonId])
            .map(([taxonId, records]) => ({status: rowById[taxonId].reportingStatus, records}));
        const segments = bioreportr.cellTooltip.statuses.map(([status, label]) => {
            const inStatus = taxa.filter(taxon => taxon.status === status);
            return {status, label, species: inStatus.length, records: inStatus.reduce((sum, taxon) => sum + taxon.records, 0)};
        }).filter(segment => segment.species > 0);
        const colour = segment => bioreportr.statusColours[segment.status];
        const bars = segments.map(segment => `<span style="flex:${segment.species};background:${colour(segment)}"></span>`).join("");
        const rows = segments.map(segment => `<span class="mxcw-cell-status"><i style="background:${colour(segment)}"></i>${segment.label}</span>` +
            `<span>${bioreportr.formatCount(segment.species)}</span><span>${bioreportr.formatCount(segment.records)}</span>`).join("");
        togo = `<div class="mxcw-cell-tip">
            <div class="mxcw-tip-title">${bioreportr.formatCount(taxa.length)} species <span>${bioreportr.cellTooltip.plural(bucket.obsCount, "record")}</span></div>
            <div class="mxcw-cell-stack">${bars}</div>
            <div class="mxcw-cell-counts"><span></span><span>Species</span><span>Records</span>${rows}</div>
        </div>`;
    }
    return togo;
};

/** iNaturalist panels **/

fluid.registerNamespace("bioreportr.iNatPanel");

// The options of an iNaturalist panel, as rendered by @imerss/inat-components, which a pane's settings refine
bioreportr.iNatPanel.defaults = {
    dataSource: "autoLoad",
    // The least width of each photo's card, matching the gallery of lost plants
    itemWidth: 190,
    features: [
        {feature: "recentObservations", numResults: 40},
        {feature: "commonTaxa", numResults: 40, numYears: 10},
        {feature: "favourites", numResults: 40, numYears: 10},
        {feature: "stats", numTopObservers: 10, observersListClass: "inat-observers-list", statsCountSummaryClass: "inat-stats-count-summary"}
    ],
    generalClasses: {
        tabsElement: "inat-tabs",
        yearsDropdown: "inat-years-dropdown",
        pageHeadings: "inat-page-headings",
        observationLabelTitle: "inat-observation-label-title",
        observationLabelDate: "inat-observation-label-data",
        observationLabelName: "inat-observation-label-name",
        tabDesc: "inat-tab-desc"
    }
};

/**
 * Compute the options of an iNaturalist panel, merging those of a pane onto the defaults - each of its features onto
 * the default feature at the same position.
 * @param {Object} options - The pane's options, e.g. with members `taxon`, `place` and `features`
 * @return {Object} The options of the panel
 */
bioreportr.iNatPanel.options = function (options) {
    const defaults = bioreportr.iNatPanel.defaults;
    const features = defaults.features.map((feature, i) => ({...feature, ...(options.features || [])[i]}));
    return {...defaults, ...options, features};
};

/**
 * Render an iNaturalist panel into its container, which the library thereafter owns until the panel is destroyed.
 * @param {fluid.component} that - The panel's component
 * @param {Element} container - The panel's rendered container
 * @param {Object} options - The panel's options
 * @param {Object} [inatComponents] - The @imerss/inat-components library
 * @return {Object|Unavailable} The panel, with methods `update` and `destroy`, or an unavailable value if the library
 *     is not loaded
 */
bioreportr.iNatPanel.bind = function (that, container, options, inatComponents) {
    let togo;
    if (inatComponents) {
        fluid.disableRendering(that);
        togo = inatComponents.initTaxonPanel(container, fluid.copy(options)) ||
            fluid.unavailable({message: "The iNaturalist panel could not be rendered", variety: "config"});
    } else {
        togo = fluid.unavailable({message: "The inat-components library is not loaded", variety: "config"});
    }
    return togo;
};

/**
 * Remove an iNaturalist panel, leaving its container empty.
 * @param {Object} panel - The panel, as returned by `bioreportr.iNatPanel.bind`
 */
bioreportr.iNatPanel.unbind = function (panel) {
    panel.destroy();
};

/** Records panels **/

/**
 * Omit a column from a table's columns, e.g. the taxon's name from a table listing the records of one taxon.
 * @param {Object[]} columns - The columns, as for hortis.dataTable
 * @param {String} key - The key of the column to be omitted
 * @return {Object[]} The remaining columns
 */
bioreportr.withoutColumn = function (columns, key) {
    return columns.filter(column => column.key !== key);
};

/**
 * Describe the taxon whose records a panel lists, for its header.
 * @param {TaxonRow|null} taxon - The taxon, or null if none is chosen
 * @return {String} The description, or the empty string if no taxon is chosen
 */
bioreportr.storyPage.taxonLabel = function (taxon) {
    return taxon ? "— " + (taxon.scientificName || hortis.rowToScientific(taxon)) : "";
};

/**
 * Offer the taxa matching a search - those found by the name shown for them, then those found by the name their project's
 * checklist gives them, where that differs, see checklistName in scripts/assign_accepted_names.R.
 * @param {TaxonRow[]} rows - The taxa searched
 * @param {String} query - The text typed
 * @param {Function} callback - Called with the taxa found
 * @param {Number} maxSuggestions - The most taxa to offer
 */
bioreportr.searchTaxa = function (rows, query, callback, maxSuggestions) {
    const lowerQuery = query.toLowerCase();
    const matches = text => (text || "").toLowerCase().includes(lowerQuery);
    const found = rows.filter(row => matches(hortis.autocompleteInputForTaxonRow(row)));
    const listed = rows.filter(row => matches(row.checklistName) && !found.includes(row));
    callback([...found, ...listed].slice(0, maxSuggestions));
};

/**
 * A suggestion of a search, giving the name of the project's checklist too where it differs from that shown.
 * @param {TaxonRow} row - The taxon
 * @return {String} The suggestion
 */
bioreportr.taxonSuggestion = function (row) {
    return hortis.autocompleteSuggestionForTaxonRow(row) + (row?.checklistName ? ` – listed as ${row.checklistName}` : "");
};

// Status belongs to a species rather than to any one of its records, whatever its date
bioreportr.statusRecordLabels = {confirmed: "confirmed species", unconfirmed: "historical species", new: "newly reported species"};

/**
 * Describe the filters narrowing the panel of records, in the order in which they are named in its header. Long
 * combinations are cut short by CSS, with the full text in the title.
 * @param {Object<String, TaxonRow>} rowById - Taxon rows indexed by id
 * @param {Object|null} search - The taxon chosen in the checklist's search, a taxon row or a record holding its `id`
 * @param {String|null} status - The reporting status chosen
 * @param {String|null} region - The region chosen
 * @param {String|null} recorder - The recorder chosen
 * @param {String|null} cell - The id of the map cell chosen
 * @param {Object[]} polygons - The features drawn on the map
 * @return {Object} Members `text`, the description following the word "Records", and `title`, the plain description
 */
bioreportr.storyPage.recordsLabel = function (rowById, search, status, region, recorder, cell, polygons) {
    const taxon = search && rowById[search.id];
    const parts = [
        taxon && (taxon.scientificName || hortis.rowToScientific(taxon)),
        status && bioreportr.statusRecordLabels[status],
        region,
        recorder && "recorded by " + recorder,
        cell && "selected map cell",
        polygons?.length > 0 && "drawn area"
    ].filter(part => part);
    const text = parts.join(" · ");
    const statusAlone = parts.length === 1 && !!status;
    return {text: text && (statusAlone ? "of " : "— ") + text, title: text};
};

/**
 * Download the records of the taxon chosen for the extirpation risk analysis as CSV.
 * @param {TaxonRow|null} taxon - The taxon, or null if none is chosen
 * @param {Object[]} rows - Its records
 * @param {Object[]} indirectionRows - The rows of the region indirection table
 * @param {Object<String, String>} terms - The story's darwinCoreTerms
 */
bioreportr.storyPage.downloadTaxonObs = function (taxon, rows, indirectionRows, terms) {
    if (taxon) {
        hortis.triggerDownload(Papa.unparse(bioreportr.storyPage.exportRows(rows, indirectionRows, terms)), "text/csv;charset=utf-8;", "records-" + taxon.scientificName.replace(/\W+/g, "-") + ".csv");
    }
};

/** Markup supplied by a project for its panes **/

bioreportr.dataPane.paneMarkup = (paneMarkup, paneKey) => paneMarkup[paneKey] || "";

/**
 * Place markup supplied by a project within the empty element of a pane's section which bear a given class, e.g. a
 * set of tiles computed from the project's data - the first such element of the section is filled.
 * @param {String} section - The markup of the section
 * @param {Object<String, String>} inserts - Map of class to the markup to be placed in an element bearing it
 * @return {String} The section with the markup placed
 */
bioreportr.storyPane.insert = function (section, inserts) {
    return Object.entries(inserts).reduce((markup, [clazz, insert]) =>
        markup.replace(new RegExp("(<(\\w+) class=\"" + clazz + "\">)\\s*(</\\2>)"), (match, open, tag, close) => open + insert + close), section);
};

/** The map's size and first view **/

/**
 * Have the map follow any change in the size of its element, e.g. from a records panel opening or closing.
 * @param {maplibregl.Map} map - The map
 * @param {Element} mapElement - The element holding the map
 * @param {Window} window - The window holding the map
 * @return {ResizeObserver} The observer, to be disconnected on unbinding
 */
bioreportr.storyMap.trackSize = function (map, mapElement, window) {
    const observer = new window.ResizeObserver(() => map.resize());
    observer.observe(mapElement);
    // A resize before the map has finished loading is not retained
    map.once("load", () => map.resize());
    return observer;
};

/**
 * Find the camera of the first pane whose map has one, on which a map is placed if the pane first shown has none, so
 * that the map is never seen at its default view of the whole world.
 * @param {Object} mapData - The story's map data, as written by storyBuild.js
 * @return {Object|undefined} The camera, with members `center` and `zoom`, if any pane has one
 */
bioreportr.storyMap.firstCamera = function (mapData) {
    return Object.values(mapData.panes).find(paneMap => paneMap.center);
};

/**
 * Find the camera to which a story's map returns once its filters are cleared.
 * @param {Object} mapData - The story's map data, as written by storyBuild.js
 * @param {String} activePaneKey - The key of the active pane
 * @return {Object|undefined} The active pane's camera, with members `center` and `zoom`, or else the first pane's
 */
bioreportr.storyMap.homeCamera = function (mapData, activePaneKey) {
    const paneMap = mapData.panes[activePaneKey];
    return paneMap?.center ? paneMap : bioreportr.storyMap.firstCamera(mapData);
};

bioreportr.storyPage.noRecordSelected = filterState => !hortis.isValue(filterState);

/**
 * Clear the selected record, and the plant chosen in the checklist, when the story page moves from one pane to another
 * - but not as it first shows a pane, so that a record or plant held in the URL survives the page's loading, nor a
 * record or plant chosen together with the move, e.g. by the speech bubble of the curation pane, or a species of the
 * Community Science pane opening on the atlas - see the story page's `keepTaxon`. A plant carried into another pane
 * may have no records within that pane's selection - e.g. in the History pane's years before it was first recorded, or
 * in a protected area where it has not been found - leaving the map nothing to show.
 * @param {bioreportr.storyPage} storyPage - The story page
 * @param {Object} paneTransition - The move from the pane last shown to the active one - see
 * bioreportr.storyPage.paneTransition
 */
bioreportr.storyPage.clearRecordOnPaneChange = function (storyPage, paneTransition) {
    const {from, to} = fluid.unwrapProxy(paneTransition);
    if (from !== undefined && from !== to) {
        // Deferred since an effect may not write signals
        fluid.invokeLater(() => {
            const kept = storyPage.keepRecord;
            storyPage.keepRecord = null;
            if (kept === null || kept !== storyPage.map.recordSelector.filterState) {
                storyPage.map.recordSelector.reset();
            }
            const keepTaxon = storyPage.keepTaxon;
            storyPage.keepTaxon = false;
            if (!keepTaxon) {
                storyPage.checklist.search.reset();
            }
            // Each pane opens on the whole of its map - an area drawn, a cell, a region or a group of species chosen in
            // another is not carried into it
            const read = value => fluid.unwrapProxy(value);
            if ((read(storyPage.map.polygonDraw?.filterState) || []).length > 0) {
                storyPage.map.polygonDraw.reset();
            }
            if (hortis.isValue(read(storyPage.map.gridSelector?.filterState))) {
                storyPage.map.gridSelector.reset();
            }
            if (read(storyPage.selectedRegion)) {
                storyPage.selectRegion(null);
            }
            if (read(storyPage.selectedStatus)) {
                storyPage.selectedStatus = null;
            }
            if (read(storyPage.timelineYear)) {
                storyPage.timelineYear = null;
            }
        });
    }
};

/**
 * Pass a click within a pane's section or data pane to the story page, which a project may handle.
 * @param {bioreportr.storyPage} storyPage - The story page
 * @param {Event} event - The click
 */
bioreportr.storyPane.click = function (storyPage, event) {
    storyPage.paneClick(event);
};

bioreportr.storyMap.untrackSize = function (observer) {
    observer.disconnect();
};

/**
 * Whether the records include those of the taxa kept off the checklist, each marked by its `checklist` - see
 * scripts/prepare_set_aside.R. Records without that column are all of the list's own taxa.
 * @param {VizPackage} pkg - The data package
 * @return {Boolean} Whether they do
 */
bioreportr.storyPage.hasSetAside = pkg => !!fluid.unwrapProxy(pkg)?.tables.obs.columns.checklist;

/**
 * The predicates of the records of the list's own taxa, for a story which holds the taxa kept off its checklist beside
 * them - see bioreportr.checklistStatusFilter - and none for one which doesn't.
 * @param {Boolean} hasSetAside - Whether the story holds the taxa kept off its checklist
 * @return {Object[]} The predicates
 */
bioreportr.storyPage.listedPredicates = hasSetAside => hasSetAside ? [{field: "checklist", op: "in", value: ["listed"]}] : [];

/**
 * The records of the list's own taxa, or of the checklist statuses given, as a Selection - every record, for a story
 * without taxa kept off its checklist, which has no such predicates.
 * @param {VizPackage} pkg - The data package
 * @param {Object[]} listedPredicates - The predicates of the records
 * @return {Selection} The records
 */
bioreportr.storyPage.listedObs = (pkg, listedPredicates) => listedPredicates.length ?
    hortis.selectObs(pkg, listedPredicates) : hortis.selectAllObs(pkg);

/**
 * Close the menu of any search box of the page - an accessible-autocomplete, as in the checklist, the extirpation risk
 * pane and the Lost Plants gallery - which opens while its box hasn't the focus. A taxon chosen otherwise than through
 * the box, e.g. in the checklist or by a link, has its name written into the box, which the widget takes as a query,
 * opening its menu on the one taxon matching it and leaving it open, since the box is never left to close it. The
 * widget closes its menu once its box is left, so the box is given the focus and left again, the focus returning to
 * wherever it was. The widget is imerss-bioinfo's, so it is closed from here, rather than changed.
 * @param {Window} window - The window holding the page
 * @return {Object} The binding, to be disposed by bioreportr.unbind
 */
bioreportr.storyPage.bindAutocompleteMenus = function (window) {
    const binding = bioreportr.binding();
    const dokkument = window.document;
    if (dokkument?.body && window.MutationObserver) {
        let closing = false;
        const close = menu => {
            const input = dokkument.getElementById(menu.id.replace(/__listbox$/, ""));
            if (input && dokkument.activeElement !== input && !closing) {
                closing = true;
                const previous = dokkument.activeElement;
                input.focus({preventScroll: true});
                input.blur();
                previous?.focus?.({preventScroll: true});
                closing = false;
            }
        };
        const observer = new window.MutationObserver(mutations => mutations.forEach(mutation => {
            const menu = mutation.target;
            if (menu.classList?.contains("autocomplete__menu--visible")) {
                close(menu);
            }
        }));
        observer.observe(dokkument.body, {subtree: true, attributes: true, attributeFilter: ["class"]});
        binding.onDispose(() => observer.disconnect());
    }
    return binding;
};

/**
 * Whether a filter of the records is shown, and applied, on the pane shown - on any pane showing filters, unless the
 * story's paneFilters names those the pane shows, e.g. {Protected: ["Status"]}. A filter not shown is not applied, so that
 * nothing filters the records which can't be seen to.
 * @param {Object<String, String[]>} paneFilters - The names of the filters shown on each pane which doesn't show them all, by its key
 * @param {String} filterName - The filter's name
 * @param {String} activePaneKey - The key of the pane shown
 * @param {Boolean} visibleFilters - Whether the pane shows filters at all
 * @return {Boolean} Whether the filter is shown
 */
bioreportr.storyPage.filterShown = function (paneFilters, filterName, activePaneKey, visibleFilters) {
    const names = fluid.unwrapProxy(paneFilters)?.[activePaneKey];
    return !!visibleFilters && (!names || names.includes(filterName));
};

/**
 * The period of the records of the list's own taxa, not those of the taxa kept off it.
 * @param {VizPackage} pkg - The data package
 * @param {Object[]} listedPredicates - The predicates of those records - see bioreportr.storyPage.listedPredicates
 * @return {{first: Number, last: Number}} Their first and last years
 */
bioreportr.storyPage.recordPeriod = function (pkg, listedPredicates) {
    const year = {year: "eventDate"};
    const result = hortis.query(pkg, {from: "obs", where: listedPredicates, measures: {first: {min: year}, last: {max: year}}});
    return {first: isNaN(result.first) ? Infinity : result.first, last: isNaN(result.last) ? -Infinity : result.last};
};

// The class of the filter panel hiding each filter which a story may show on some panes only, by the filter's name - the
// filters of taxon attributes hide themselves - see the rules for them in imerss-story.css
bioreportr.storyPage.filterHidingClasses = {
    "Status": "mxcw-hide-status",
    "Checklist": "mxcw-hide-checklist",
    "Recorder": "mxcw-hide-recorder",
    "Locality": "mxcw-hide-locality",
    "Time period": "mxcw-hide-time-period"
};

/**
 * The classes of the filter panel hiding the filters which the story's paneFilters doesn't show on the pane shown.
 * @param {Object<String, String[]>} paneFilters - The names of the filters shown on each pane which doesn't show them all, by its key
 * @param {String} activePaneKey - The key of the pane shown
 * @return {String} The classes
 */
bioreportr.storyPage.hiddenFilterClasses = function (paneFilters, activePaneKey) {
    const names = fluid.unwrapProxy(paneFilters)?.[activePaneKey];
    return Object.entries(bioreportr.storyPage.filterHidingClasses)
        .filter(([name]) => names && !names.includes(name)).map(([, hiding]) => hiding).join(" ");
};

/** The tables of taxa and records **/

/**
 * The columns of a table of records for which the project's records have a field, e.g. not degreeOfEstablishment, which
 * those of a project without cultivated plants lack.
 * @param {Object[]} columns - The columns, as for hortis.dataTable
 * @param {VizPackage} pkg - The data package
 * @return {Object[]} Those columns whose fields the records have
 */
bioreportr.storyPage.heldColumns = (columns, pkg) => columns.filter(column => pkg.tables.obs.fields.includes(column.key));

/**
 * Render the date of a record - iNaturalist's records carry a full timestamp, of which only the date is shown.
 * @param {String} value - The record's eventDate
 * @return {String} The markup of the cell
 */
bioreportr.formatDate = function (value) {
    return hortis.dataTable.encode(bioreportr.eventDay(value));
};

/**
 * Flag a taxon of which some records lack coordinates, and so cannot be mapped.
 * @param {Number} value - The number of the taxon's records without coordinates
 * @param {Object} row - The taxon's row, with `n_obs` its number of records
 * @return {String} The markup of the cell, empty if every record is georeferenced
 */
bioreportr.formatUnmapped = function (value, row) {
    return value > 0 ? `<span class="mxcw-georef-flag" title="${value} of ${row.n_obs} records have no coordinates">⚠ ${value}</span>` : "";
};

/**
 * Annotate each taxon with its number of records, and of those which can't be mapped.
 * @param {Object[]} taxaRows - The taxa
 * @param {VizPackage} pkg - The data package
 * @return {Object[]} The taxa, each copied with members `n_obs` and `n_unmapped`
 */
bioreportr.annotateGeoref = function (taxaRows, pkg) {
    const result = hortis.query(pkg, {from: "obs", groupBy: ["iNaturalistTaxonId"],
        measures: {total: {count: true}, unmapped: {count: true, filter: [{not: {all: bioreportr.coordinatePredicates}}]}}});
    const counts = new Map();
    for (let g = 0; g < result.groups; ++g) {
        counts.set(String(result.keys.iNaturalistTaxonId[g]), {total: result.measures.total[g], unmapped: result.measures.unmapped[g]});
    }
    return taxaRows.map(taxon => {
        const entry = counts.get(taxon.id) || {total: 0, unmapped: 0};
        return {...taxon, n_obs: entry.total, n_unmapped: entry.unmapped};
    });
};

/**
 * The period of the extirpation risk analysis, which always runs over the period of the records.
 * @param {Object} period - The period of the records, as returned by `bioreportr.storyPage.recordPeriod`
 * @return {Object} The analysis's `baselineYear` and `analysisYear`, as for `bioreportr.solowBayesFactor`
 */
bioreportr.storyPage.solowParams = period => ({baselineYear: period.first, analysisYear: period.last});

/**
 * The first time the extirpation risk pane is shown with real data, select the species at the top of its list unless
 * one has already been chosen - the map is then fitted to its records, see bioreportr.atlas.fitToTaxon.
 * @param {bioreportr.storyPage} storyPage - The story page
 * @param {Boolean} isShown - Whether the pane is showing
 * @param {Boolean} loaded - `true` once the page's data is real rather than placeholders
 * @param {Object[]} displayRows - The rows of the species list, in their displayed order
 * A plant named by the URL is chosen in place of the top species.
 */
bioreportr.storyPage.selectTopSpecies = function (storyPage, isShown, loaded, displayRows) {
    if (isShown && loaded && !storyPage.topSpeciesSelected && displayRows.length > 0) {
        storyPage.topSpeciesSelected = true;
        // Deferred since an effect may not write signals
        fluid.invokeLater(() => {
            const table = storyPage.solowTaxa.taxaTable;
            if (!table.selectedRow) {
                const shared = bioreportr.storyPage.plantRow(storyPage, storyPage.selectedPlant);
                storyPage.openingPlant = shared ? null : displayRows[0];
                table.selectedRow = shared || displayRows[0];
            }
        });
    }
};

// The row of the species list of the extirpation risk pane with the given taxon id, if there is one
bioreportr.storyPage.plantRow = (storyPage, id) => id ? storyPage.annotatedTaxa.find(row => String(row.id) === String(id)) : undefined;

/**
 * Hold the plant chosen in the extirpation risk pane in the URL whilst the pane is shown, so that it may be shared - but not
 * the top species on which the pane opens by itself.
 * @param {bioreportr.storyPage} storyPage - The story page
 * @param {Boolean} isShown - Whether the pane is showing
 * @param {TaxonRow|null} plant - The plant chosen in the pane, if any
 */
bioreportr.storyPage.holdPlant = function (storyPage, isShown, plant) {
    // Deferred since an effect may not write signals
    fluid.invokeLater(() => {
        if (storyPage.topSpeciesSelected) {
            const held = isShown && plant && plant.id !== storyPage.openingPlant?.id ? String(plant.id) : null;
            if (held !== (storyPage.selectedPlant ?? null)) {
                storyPage.selectedPlant = held;
            }
        }
    });
};

/**
 * Choose the plant held in the URL in the extirpation risk pane, as the browser's history is navigated.
 * @param {bioreportr.storyPage} storyPage - The story page
 * @param {String|undefined} id - The id of the plant's taxon, if the URL holds one
 */
bioreportr.storyPage.restorePlant = function (storyPage, id) {
    fluid.invokeLater(() => {
        if (storyPage.solowShown && storyPage.topSpeciesSelected) {
            const table = storyPage.solowTaxa.taxaTable;
            const row = bioreportr.storyPage.plantRow(storyPage, id) || storyPage.openingPlant;
            if (row && row.id !== table.selectedRow?.id) {
                table.selectedRow = row;
            }
        }
    });
};

/** Sharing **/

fluid.registerNamespace("bioreportr.share");

// Whether a page was written by which a taxon may be shared - see bioreportr.storyBuild.writeSharePages, which also writes
// the pages of the regions, selections and panes named below
bioreportr.share.hasPage = row => !!row && !!(row.inSummary || row.checklist_status || ["genus", "family"].includes(row.rank));

bioreportr.share.hasOpenPhoto = row => /inaturalist-open-data/.test(row?.iNaturalistTaxonImage);

// The name of a region as it stands in the name of its page - the same as bioreportr.storyBuild.slug in storyBuild.js
bioreportr.share.slug = label => label.normalize("NFD").replace(/\p{M}/gu, "").replace(/[^A-Za-z0-9]+/g, "-").replace(/^-|-$/g, "").toLowerCase();

/**
 * The page of a region selected in any pane, if it is one of the story's - a selection of some of a region's species, e.g.
 * "Mount Work Regional Park \u00b7 native species", is shared by the page of its region.
 * @param {String|undefined} region - The region selected, if any
 * @param {Object[]} indirectionRows - The rows of the region indirection table
 * @return {String|undefined} The name of the page's file
 */
bioreportr.share.regionFile = function (region, indirectionRows) {
    const whole = region || "", last = whole.lastIndexOf(" \u00b7 ");
    const label = [whole, last > 0 ? whole.substring(0, last) : ""].find(candidate => candidate &&
        indirectionRows.some(row => row.label === candidate && ["BEC", "KBA", "ProtectedArea"].includes(row.regionField)));
    return label && `region-${bioreportr.share.slug(label)}.html`;
};

/**
 * Choose the plant which pictures a selection - one well recorded in the selection, and recorded there more than elsewhere, so
 * that each is pictured by what is particular to it. A native plant is preferred, and one other than a grass, sedge or rush.
 * @param {Object[]} candidates - The plants of the selection, each with members `row`, and `records` and `total`, its numbers
 * of records in the selection and altogether
 * @return {String|undefined} The name of the page's file, if the selection holds any plant which may picture it
 */
bioreportr.share.representative = function (candidates) {
    const tier = ({row}) => row.introduction_status !== "native" ? 2 : hortis.graminoidValue(row) === "graminoid" ? 1 : 0;
    const score = ({records, total}) => records * records / Math.max(records, total || 0);
    const pictured = candidates.filter(({row}) => row?.inSummary && bioreportr.share.hasOpenPhoto(row))
        .sort((a, b) => tier(a) - tier(b) || score(b) - score(a) || a.row.id - b.row.id);
    const setAside = candidates.find(({row}) => ["excluded", "underReview"].includes(row?.checklist_status));
    return pictured.length ? `selection-${pictured[0].row.id}.html` : setAside ? `selection-${setAside.row.checklist_status}.html` : undefined;
};

/**
 * The plants of the records shown, with their numbers of records - see bioreportr.share.representative.
 * @param {bioreportr.storyPage} storyPage - The story page
 * @return {Object[]} The plants
 */
bioreportr.share.plantsShown = function (storyPage) {
    const {keys, measures, groups} = hortis.query(storyPage.pkg, {from: "obs", groupBy: ["iNaturalistTaxonId"], measures: {records: {count: true}}},
        storyPage.finalFilteredObs);
    const totals = new Map(storyPage.annotatedTaxa.map(row => [String(row.id), row.n_obs]));
    return fluid.iota(groups).map(g => {
        const id = String(keys.iNaturalistTaxonId[g]);
        return {row: storyPage.taxa.rowById[id], records: measures.records[g], total: totals.get(id)};
    });
};

// The keys of the hash which select no records by themselves
bioreportr.share.paneKeys = ["pane", "gallery", "ep", "introduction", "radius", "taxon", "plant", "record"];

/**
 * The file of the page standing for what the story page shows when it is shared, so that the site it is shared on
 * shows its title and picture - that of the plant chosen in any pane, or of the plant of the record chosen, or else of the
 * region selected, or else of a plant of the gallery or records selected, or else of the pane.
 * @param {bioreportr.storyPage} storyPage - The story page
 * @param {Object} hash - The state held in the URL
 * @return {String} The file's name, or the empty string if nothing is chosen
 */
bioreportr.share.file = function (storyPage, hash) {
    const read = fluid.unwrapProxy;
    const {rowById} = storyPage.taxa;
    const paneKey = hash.pane;
    const plants = [hash.taxon, hash.plant, read(storyPage.map?.recordSelector?.selectedRow)?.iNaturalistTaxonId];
    const id = plants.find(id => hortis.isValue(id) && id !== "");
    const region = bioreportr.share.regionFile(hash.region, storyPage.regionIndirectionRows);
    let selection;
    if (paneKey === "LostPlants") {
        const shown = hash.gallery && read(storyPage.lostPlants?.plants)?.[hash.gallery];
        selection = shown && bioreportr.share.representative(shown.map(({taxon}) => ({row: rowById[taxon.id], records: 1})));
    } else if (paneKey === "Traces") {
        // The plants of the timeline's latest moments by the year chosen
        const events = hash.year ? read(storyPage.traces?.events || []).filter(event => event.year <= hash.year) : [];
        const latest = fluid.peek(events)?.year;
        selection = bioreportr.share.representative(events.filter(event => event.year === latest).map(({taxon}) => ({row: rowById[taxon.id], records: 1})));
    } else if (paneKey === "Solow") {
        // The plants of the list stand in its order, the likeliest lost first
        const keys = ["ep", ...read(storyPage.taxaFilterRecords).map(bioreportr.solowTaxa.urlKey)];
        const shown = keys.some(key => hash[key]) ? read(storyPage.solowTaxa.taxaTable.displayRows) : [];
        const first = shown.find(bioreportr.share.hasOpenPhoto);
        selection = first && `selection-${first.id}.html`;
    } else if ((storyPage.activePane?.visibleFilters || hash.year) && Object.keys(hash).some(key => hortis.isValue(hash[key]) && !bioreportr.share.paneKeys.includes(key))) {
        selection = bioreportr.share.representative(bioreportr.share.plantsShown(storyPage));
    }
    return bioreportr.share.hasPage(rowById[id]) ? `taxon-${id}.html` : region || selection || (paneKey ? `pane-${paneKey}.html` : "");
};

/**
 * Show the address by which the story page is shared in the browser's address bar, before the hash holding its state. The
 * page it names lies beside the story page, so that relative addresses resolve as before, and leads back to it. This runs
 * once the state has rested, and so after the hash manager has written it into the URL, and without delaying the map.
 * @param {bioreportr.storyPage} storyPage - The story page
 * @param {Window} window - The window
 * @param {Object} hash - The state held in the URL
 * @param {Boolean} loaded - `true` once the page's data is real rather than placeholders
 */
bioreportr.share.showAddress = function (storyPage, window, hash, loaded) {
    if (loaded) {
        const file = bioreportr.share.file(storyPage, fluid.unwrapProxy(hash));
        const {pathname, search, hash: urlHash} = window.location;
        const current = pathname.substring(pathname.lastIndexOf("/") + 1);
        const isShared = /^(taxon|region|selection|pane)-/.test(current);
        if (file ? current !== file : isShared) {
            window.history.replaceState(window.history.state, "", (file || "./") + search + urlHash);
        }
    }
};
