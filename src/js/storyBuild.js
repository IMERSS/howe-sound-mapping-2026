/* eslint-env node */
"use strict";

// Build the material of a story map from the HTML knitted from its R Markdown panes - the step between knitting and
// rendering the story page statically with Infusion 6's hydrate.js. It writes small files which the story page's
// Single File Components fetch:
//   - <out>/bioreportr-storyData.vue - the layer bioreportr.storyData, naming the story's data files as bioreportr.yaml
//     names them - see bioreportr.storyBuild.writeStoryData
//   - <out>/panes.json - one record per pane, in order of the `weight` of its front matter, holding its front matter,
//     its `paneKey`, the name of its file, and any members of its <viz_data>/<paneKey>-mapData.json
//   - <out>/<paneKey>.html - the section of each pane, without the pandoc page around it, and without the data of
//     its map widgets, which are folded into mapData.json. A pane whose front matter names a `paneComponent` instead
//     has its section written into the <template> block of the Single File Component defining that component - see
//     bioreportr.storyBuild.writeTemplate
//   - <out>/<paneKey>-data.html - any widgets of a pane bearing an mx_widgetId, e.g. a chart driving a slider, which
//     are shown in the pane's data pane beside the map
//   - <out>/mapData.json - a single map style, holding every source and layer of every pane's map once, together
//     with the layers, camera and fill patterns of each pane
//   - <out>/taxon-<id>.html, region-<name>.html, selection-<id>.html and pane-<paneKey>.html - a page for each state of the
//     story page which may be shared, giving the sites it is shared on a title and picture - see bioreportr.storyBuild.writeSharePages
// Usage: node storyBuild.js <contentDir> <vizDataDir> <outDir>
// e.g. from a bioReportR project, node src/js/storyBuild.js content/story viz_data static/story
// This is notionally part of the bioReportR package, and is copied between
// bioReportR projects by copyFrameworkOut.sh

const fs = require("fs"),
    path = require("path"),
    yaml = require("js-yaml"),
    JSON5 = require("json5"),
    Papa = require("papaparse"),
    linkedom = require("linkedom");

/**
 * Load Infusion 6 for a project - from the checkout named for "infusion-6" by the project's moduleOverrides.json5, if
 * it has one, as do Infusion 6's tools run from its package.json, or else as installed by npm
 * @param {String} projectDir - The directory holding the project's package.json
 * @return {Object} Infusion 6's `fluid`
 */
const loadInfusion6 = function (projectDir) {
    const overridesFile = path.join(projectDir, "moduleOverrides.json5");
    const overrides = fs.existsSync(overridesFile) ? JSON5.parse(fs.readFileSync(overridesFile, "utf8")) : [];
    const override = overrides.find(entry => entry.moduleName === "infusion-6");
    return require(override ? path.resolve(projectDir, override.baseDir) : "infusion-6");
};

const projectDir = path.resolve(__dirname, "../..");
const fluid = loadInfusion6(projectDir);

const bioreportr = fluid.registerNamespace("bioreportr");
fluid.registerNamespace("bioreportr.storyBuild");

/**
 * Copy an object, omitting some of its members.
 * @param {Object} record - The object
 * @param {String[]} keys - The members to be omitted
 * @return {Object} The copy
 */
bioreportr.storyBuild.censorKeys = (record, keys) => Object.fromEntries(Object.entries(record).filter(([key]) => !keys.includes(key)));

/**
 * Parse the YAML front matter of an R Markdown file.
 * @param {String} text - The text of the file
 * @return {Object} The front matter, or an empty object if there is none
 */
bioreportr.storyBuild.frontMatter = function (text) {
    const match = text.match(/^---\r?\n([\s\S]*?)\r?\n---/);
    return match ? yaml.load(match[1]) : {};
};

/**
 * Find the panes of a story, in order of the weight of their front matter.
 * @param {String} contentDir - The directory holding each pane's .Rmd file and the .html knitted from it
 * @return {Object[]} A record for each pane, with members `paneKey`, `htmlFile` and `frontMatter`
 */
bioreportr.storyBuild.findPanes = function (contentDir) {
    const panes = fs.readdirSync(contentDir).filter(file => file.endsWith(".Rmd")).map(file => {
        const paneKey = path.basename(file, ".Rmd");
        const frontMatter = bioreportr.storyBuild.frontMatter(fs.readFileSync(path.join(contentDir, file), "utf8"));
        return {paneKey, htmlFile: path.join(contentDir, paneKey + ".html"), frontMatter};
    }).filter(pane => fs.existsSync(pane.htmlFile));
    return panes.sort((a, b) => (parseFloat(a.frontMatter.weight) || 0) - (parseFloat(b.frontMatter.weight) || 0));
};

/**
 * Create an empty accumulation of the maps of a story's panes.
 * @return {Object} The accumulation, with members `sources`, `layers` and `panes`, each keyed by id
 */
bioreportr.storyBuild.makeMapData = function () {
    return {sources: {}, layers: {}, fillPatterns: {}, panes: {}};
};

/**
 * Remove the map widgets from a pane, folding their sources and layers into the accumulated map data. Each source
 * and layer is held once, however many panes' maps hold it. The plotly widgets which are not maps are left in place.
 * @param {Element} container - The pane's markup
 * @param {String} paneKey - The pane's key
 * @param {Object} mapData - The accumulated map data
 */
bioreportr.storyBuild.extractMaps = function (container, paneKey, mapData) {
    [...container.querySelectorAll(".html-widget.plotly")].forEach(widget => {
        const dataNode = widget.id ? container.querySelector(`[data-for="${widget.id}"]`) : null;
        const mapbox = dataNode ? JSON.parse(dataNode.textContent)?.x?.layout?.mapbox : null;
        if (mapbox) {
            Object.assign(mapData.sources, mapbox.style.sources);
            const paneLayers = {};
            mapbox.style.layers.forEach(layer => {
                mapData.layers[layer.id] = layer;
                paneLayers[layer.id] = 1;
                const fillPattern = layer.paint?.["fill-pattern"];
                if (fillPattern) {
                    mapData.fillPatterns[fillPattern] = 1;
                }
            });
            mapData.panes[mapbox.style.id || paneKey] = {layers: paneLayers, center: mapbox.center, zoom: mapbox.zoom};
            widget.remove();
            dataNode.remove();
        }
    });
};

/**
 * Remove from a pane the widgets bearing an `mx_widgetId` in their layout's metadata, e.g. a chart driving a slider,
 * which the story page shows in the pane's data pane beside the map rather than in its section.
 * @param {Element} container - The pane's markup, from which its maps have been removed
 * @return {Object} Members `markup`, the markup of the widgets together with their data, and `widgetIds`, their ids
 */
bioreportr.storyBuild.extractDataWidgets = function (container) {
    const widgetIds = [];
    const markup = [...container.querySelectorAll(".html-widget.plotly")].map(widget => {
        const dataNode = widget.id ? container.querySelector(`[data-for="${widget.id}"]`) : null;
        const widgetId = dataNode ? JSON.parse(dataNode.textContent)?.x?.layout?.meta?.mx_widgetId : null;
        let togo = "";
        if (widgetId) {
            widgetIds.push(widgetId);
            widget.setAttribute("data-widget-id", widgetId);
            togo = widget.outerHTML + dataNode.outerHTML;
            widget.remove();
            dataNode.remove();
        }
        return togo;
    }).join("\n");
    // Markup of the pane's own, such as a chart written as HTML, marked by the class mxcw-data-pane-html, is shown in
    // the data area below the map too
    const htmlMarkup = [...container.querySelectorAll(".mxcw-data-pane-html")].map(element => {
        const togo = element.outerHTML;
        element.remove();
        return togo;
    }).join("\n");
    return {markup: [markup, htmlMarkup].filter(part => part).join("\n"), widgetIds};
};

/**
 * Extract the section of a knitted pane, ready to be rendered by the story page. Its content other than its heading
 * is enclosed in a column, so that the page can lay it out beside the map, and any fixed dimensions are removed from
 * its plotly widgets, so that they can be resized.
 * @param {Document} document - The knitted pane
 * @param {String} paneKey - The pane's key
 * @param {Object} mapData - The accumulated map data, into which the pane's maps are folded
 * @return {Object} Members `section`, the markup of the pane's section, and `data`, the result of
 * `bioreportr.storyBuild.extractDataWidgets`
 */
bioreportr.storyBuild.extractSection = function (document, paneKey, mapData) {
    const container = document.querySelector(".main-container");
    container.querySelector("#header")?.remove();
    container.querySelectorAll(".html-widget.plotly").forEach(widget => widget.removeAttribute("style"));
    bioreportr.storyBuild.extractMaps(container, paneKey, mapData);
    const data = bioreportr.storyBuild.extractDataWidgets(container);
    const section = container.querySelector(".section.level2");
    section.classList.add("mxcw-paneKey-" + paneKey);
    const children = [...section.childNodes].filter(node => node.tagName !== "H2");
    const inner = document.createElement("div");
    inner.setAttribute("class", "mxcw-sectionInner");
    const column = document.createElement("div");
    column.setAttribute("class", "mxcw-sectionColumn");
    children.forEach(child => column.appendChild(child));
    inner.appendChild(column);
    section.appendChild(inner);
    return {section: section.outerHTML, data};
};

/**
 * Compose the accumulated map data into a single map style, with the layers highlighting a selection last.
 * @param {Object} mapData - The accumulated map data
 * @return {Object} The map data to be written, with members `style`, `panes` and `fillPatterns`
 */
bioreportr.storyBuild.composeMapData = function (mapData) {
    const layers = Object.values(mapData.layers);
    layers.sort((a, b) => (+a.id.endsWith("-highlight")) - (+b.id.endsWith("-highlight")));
    return {
        style: {version: 8, sources: mapData.sources, layers},
        panes: mapData.panes,
        fillPatterns: mapData.fillPatterns
    };
};

/**
 * Read the members of a pane's map data file which configure its pane, and the ids of its selectable layers.
 * @param {String} vizDataDir - The directory holding each pane's <paneKey>-mapData.json
 * @param {String} paneKey - The pane's key
 * @return {Object} Members `view` and `regionField` of the file, if any, and `selectableRegions`, the ids of its
 * layers marked as selectable
 */
bioreportr.storyBuild.paneMapData = function (vizDataDir, paneKey) {
    const file = path.join(vizDataDir, paneKey + "-mapData.json");
    let togo = {};
    if (fs.existsSync(file)) {
        const plotData = JSON5.parse(fs.readFileSync(file, "utf8"));
        togo = {
            ...(plotData.view ? {view: plotData.view} : {}),
            ...(plotData.regionField ? {regionField: plotData.regionField} : {}),
            selectableRegions: (plotData.layers || []).filter(layer => layer.metadata?.selectable).map(layer => layer.id)
        };
    }
    return togo;
};

bioreportr.storyBuild.isLocalRef = ref => !!ref && !/^([a-z][a-z0-9+.-]*:|\/\/|#|\/)/i.test(ref);

/**
 * Find the local files referred to by the images of a pane's section.
 * @param {String} section - The markup of the section
 * @return {String[]} The references, relative to the knitted pane
 */
bioreportr.storyBuild.localRefs = function (section) {
    const {document} = linkedom.parseHTML("<div>" + section + "</div>");
    return [...document.querySelectorAll("img[src], source[src]")].map(node => node.getAttribute("src")).filter(bioreportr.storyBuild.isLocalRef);
};

/**
 * Copy the files referred to by the panes and their maps, which are relative to the knitted panes, so that they lie at
 * the same paths relative to the material written.
 * @param {String} contentDir - The directory holding the knitted panes
 * @param {String} outDir - The directory to which the material is written
 * @param {Set<String>} assets - The references
 */
bioreportr.storyBuild.copyAssets = function (contentDir, outDir, assets) {
    assets.forEach(ref => {
        const from = path.join(contentDir, decodeURIComponent(ref));
        if (fs.existsSync(from)) {
            const to = path.join(outDir, decodeURIComponent(ref));
            fs.mkdirSync(path.dirname(to), {recursive: true});
            fs.copyFileSync(from, to);
            console.log("Copied " + from + " to " + to);
        } else {
            console.log("Warning: file " + from + " referred to by a pane was not found");
        }
    });
};

/**
 * Write a file, reporting its size.
 * @param {String} file - The file to be written
 * @param {String} text - Its text
 */
bioreportr.storyBuild.write = function (file, text) {
    fs.mkdirSync(path.dirname(file), {recursive: true});
    fs.writeFileSync(file, text, "utf8");
    console.log("Written " + Buffer.byteLength(text) + " bytes to " + file);
};

// The directories, relative to the project, searched for the Single File Component defining a pane's `paneComponent`
bioreportr.storyBuild.componentDirs = ["static/local/story", "static/bioreportr/sfc"];

/**
 * Find the Single File Component defining a pane's component.
 * @param {String} projectDir - The project's directory
 * @param {String} componentName - The name of the component, as the `paneComponent` of the pane's front matter
 * @return {String} The path of the file
 */
bioreportr.storyBuild.findComponentFile = function (projectDir, componentName) {
    const definition = "fluid.def(\"" + componentName + "\"";
    const files = bioreportr.storyBuild.componentDirs.map(dir => path.join(projectDir, dir)).filter(dir => fs.existsSync(dir))
        .flatMap(dir => fs.readdirSync(dir).filter(file => file.endsWith(".vue")).map(file => path.join(dir, file)))
        .filter(file => fs.readFileSync(file, "utf8").includes(definition));
    if (files.length !== 1) {
        throw new Error("Expected one Single File Component in " + bioreportr.storyBuild.componentDirs.join(" or ") +
            " defining " + componentName + ", named as a paneComponent, but found " + (files.join(", ") || "none"));
    }
    return files[0];
};

/**
 * Write a pane's section into the <template> block of the Single File Component defining its component. Only what lies
 * between the block's opening and closing tags is replaced, and the file is left alone unless it holds exactly one of
 * each, at the start of a line, so that nothing else in it is ever disturbed.
 * @param {String} file - The path of the Single File Component
 * @param {String} section - The markup of the pane's section
 */
bioreportr.storyBuild.writeTemplate = function (file, section) {
    const text = fs.readFileSync(file, "utf8");
    const opens = [...text.matchAll(/^<template>[ \t]*\r?\n/gm)], closes = [...text.matchAll(/^<\/template>/gm)];
    if (opens.length !== 1 || closes.length !== 1 || closes[0].index < opens[0].index) {
        throw new Error("Expected " + file + " to hold one <template> block, opening and closing at the start of a line, " +
            "into which to write its pane's section");
    }
    const start = opens[0].index + opens[0][0].length;
    const written = text.substring(0, start) + section + "\n" + text.substring(closes[0].index);
    if (written !== text) {
        bioreportr.storyBuild.write(file, written);
    }
};

/**
 * Remove the files of panes written by an earlier build which the current build no longer writes, e.g. those of a pane
 * since removed or renamed. The files of the earlier build are those listed by the panes.json it wrote.
 * @param {String} outDir - The directory to which the material is written
 * @param {Object[]} panes - The records of the panes of the current build
 */
bioreportr.storyBuild.removeStale = function (outDir, panes) {
    const panesFile = path.join(outDir, "panes.json");
    const filesOf = records => records.flatMap(pane => [pane.file, pane.dataFile]).filter(file => file);
    const previous = fs.existsSync(panesFile) ? filesOf(JSON.parse(fs.readFileSync(panesFile, "utf8"))) : [];
    const current = new Set(filesOf(panes));
    previous.filter(file => !current.has(file) && !path.isAbsolute(file) && !file.includes("..")).forEach(file => {
        const stale = path.join(outDir, file);
        if (fs.existsSync(stale)) {
            fs.unlinkSync(stale);
            console.log("Removed " + stale + ", written by an earlier build");
        }
    });
};

/**
 * Write the layer of the story page naming its data files, bioreportr.storyData, from the project's bioreportr.yaml, which
 * names them once for every part of the project which reads them - its R scripts read it too, through scripts/project.R
 * and R/build.R. The files are those published in static/local/data/tabular by R/build.R. The settings of its
 * `settings` section, which its R scripts read too, become members of the layer of the same names, holding their values.
 * @param {String} projectDir - The project's directory, holding bioreportr.yaml
 * @param {String} outDir - The directory to which the material is written, from which the story page imports the layer
 * @return {Object} The members of the layer
 */
bioreportr.storyBuild.writeStoryData = function (projectDir, outDir) {
    const {data, settings = {}} = yaml.load(fs.readFileSync(path.join(projectDir, "bioreportr.yaml"), "utf8"));
    const file = name => name ? JSON.stringify(`../local/data/tabular/${name}`) : "null";
    const members = {
        // The columnar data package, once the story page reads it - see imerss-bioinfo's hortis.dataLoader
        ...(data.viz ? {vizFile: file(data.viz)} : {}),
        obsFile: file(data.labels),
        regionIndirectionFile: file(data.regionIndirection),
        taxaFile: file(data.summary),
        curationHistoryFile: file(data.curationHistory),
        curationNotesFile: file(data.curationNotes),
        recordAnnotationsFile: file(data.recordAnnotations),
        excludedTaxaFile: file(data.excludedTaxa),
        rediscoveredFile: file(data.rediscovered),
        ...fluid.transform(settings, value => JSON.stringify(value))
    };
    const text = `<script>
"use strict";

// Written by src/js/storyBuild.js from bioreportr.yaml - do not edit. The story's data files, relative to the story page,
// and the settings it shares with the project's R scripts, laid over its story page by naming bioreportr.storyData in the
// $layers of its <project>-story.vue

fluid.def("bioreportr.storyData", {
    $layers: "fluid.component",
${Object.entries(members).map(([key, value]) => `    ${key}: ${value}`).join(",\n")}
});
</script>
`;
    bioreportr.storyBuild.write(path.join(outDir, "bioreportr-storyData.vue"), text);
    return members;
};

/** Sharing **/

// The key of the pane on which a shared taxon opens, should the address it is shared by have lost its hash
bioreportr.storyBuild.sharedTaxonPane = "Status";

bioreportr.storyBuild.escapeHtml = text => String(text).replace(/&/g, "&amp;").replace(/"/g, "&quot;").replace(/</g, "&lt;").replace(/>/g, "&gt;");

/**
 * The photo of a taxon to be shown when it is shared, if it has one under an open licence, as those held in iNaturalist's
 * open data are. Its largest usual size is taken, since a small picture is shown only as a thumbnail.
 * @param {TaxonRow} [taxon] - The taxon
 * @return {String|undefined} The address of the photo
 */
bioreportr.storyBuild.openPhoto = taxon => /inaturalist-open-data/.test(taxon?.iNaturalistTaxonImage) ?
    taxon.iNaturalistTaxonImage.replace("/medium.", "/large.") : undefined;

bioreportr.storyBuild.capitalise = text => text.charAt(0).toUpperCase() + text.slice(1);

/**
 * Describe a taxon in few words when it is shared - its reporting status, its origin and its conservation status.
 * @param {TaxonRow} taxon - The taxon
 * @return {String} The description, empty for a genus or family
 */
bioreportr.storyBuild.describeTaxon = function (taxon) {
    const status = taxon.reportingStatus || "";
    const statusLabel = taxon.checklist_status === "underReview" ? "Under review" : taxon.checklist_status === "excluded" ? "Excluded from the checklist" : !status ? "" : status === "confirmed" ? "Confirmed" : status.startsWith("new") ? "Newly reported" : "Historical";
    const origin = ["native", "exotic"].includes(taxon.introduction_status) ? bioreportr.storyBuild.capitalise(taxon.introduction_status) : "";
    return [statusLabel, origin, taxon.provincial_status].filter(part => part).join(" \u00b7 ");
};

/**
 * Write a page which stands for one state of the story page when it is shared. The story page holds its state in the hash of
 * its address, which is never sent to the site it is shared on, and so each state to be given a title and picture of its own
 * needs an address of its own, which the story page shows in place of its own - see bioreportr.share in story.js. The
 * page lies beside the story page, so that everything the story page fetches by relative address is still found, and takes
 * whoever follows it on to the story page in that state.
 * @param {String} outDir - The directory to which the page is written
 * @param {String} file - The page's file name
 * @param {Object} site - The members `title`, `siteURL`, `image` and `imageAlt` of the site
 * @param {Object} page - The members `title`, `description`, `image`, `imageAlt` and `hash` of the page
 */
bioreportr.storyBuild.writeSharePage = function (outDir, file, site, page) {
    const escape = bioreportr.storyBuild.escapeHtml;
    const image = page.image || site.image;
    const tags = [
        ["property", "og:title", page.title],
        ["property", "og:description", page.description],
        ["property", "og:type", "article"],
        ["property", "og:url", `${site.siteURL}/story/${file}`],
        ["property", "og:image", image],
        ["property", "og:image:alt", page.image ? page.imageAlt : site.imageAlt],
        ["property", "og:site_name", site.title],
        ["name", "twitter:card", image ? "summary_large_image" : "summary"],
        ["name", "twitter:title", page.title],
        ["name", "twitter:description", page.description],
        ["name", "twitter:image", image]
    ].filter(([, , content]) => content).map(([kind, name, content]) => `<meta ${kind}="${name}" content="${escape(content)}">`);
    // Written directly rather than by bioreportr.storyBuild.write, which would report each of thousands
    fs.writeFileSync(path.join(outDir, file), `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>${escape(page.title)}</title>
<meta name="description" content="${escape(page.description)}">
${tags.join("\n")}
<script>location.replace("./" + location.search + (location.hash.length > 1 ? location.hash : "${page.hash}"));</script>
</head>
<body><a href="./${page.hash}">${escape(page.title)}</a></body>
</html>
`, "utf8");
};

// The name of a region as it stands in the name of its page - the same as bioreportr.share.slug in story.js
bioreportr.storyBuild.slug = label => label.normalize("NFD").replace(/\p{M}/gu, "").replace(/[^A-Za-z0-9]+/g, "-").replace(/^-|-$/g, "").toLowerCase();

/**
 * Choose the plant which pictures each region of the story, e.g. a protected area or a biogeoclimatic zone - the native plant
 * with a photo under an open licence which is both well recorded there and recorded there more than elsewhere, by the same
 * measure as bioreportr.share.representative in story.js.
 * @param {String} labelsFile - The records, with a column for each field of regions holding the id of that in which each falls
 * @param {String} indirectionFile - The index of the regions, with the label of each id of each field
 * @param {Object<String, TaxonRow>} taxonById - The taxa by id
 * @return {Object<String, TaxonRow|undefined>} The plant picturing each region, by the region's label
 */
bioreportr.storyBuild.regionTaxa = function (labelsFile, indirectionFile, taxonById) {
    const parse = (file, options) => Papa.parse(fs.readFileSync(file, "utf8"), {skipEmptyLines: true, ...options}).data;
    const labels = {}, counts = {}, totals = {};
    parse(indirectionFile, {header: true}).filter(row => ["BEC", "KBA", "ProtectedArea"].includes(row.regionField)).forEach(row => {
        fluid.pushArray(labels, `${row.regionField}:${row.id}`, row.label);
        counts[row.label] = {};
    });
    const canPicture = Object.fromEntries(Object.entries(taxonById).filter(([, taxon]) => Number(taxon.inSummary) &&
        taxon.introduction_status === "native" && bioreportr.storyBuild.openPhoto(taxon)));
    let columns;
    Papa.parse(fs.readFileSync(labelsFile, "utf8"), {skipEmptyLines: true, step: ({data}) => {
        if (!columns) {
            columns = data;
        } else {
            const id = data[columns.indexOf("iNaturalistTaxonId")];
            if (canPicture[id]) {
                totals[id] = (totals[id] || 0) + 1;
                const within = new Set(["BEC", "KBA", "ProtectedArea"].flatMap(field => labels[`${field}:${data[columns.indexOf(field)]}`] || []));
                within.forEach(label => counts[label][id] = (counts[label][id] || 0) + 1);
            }
        }
    }});
    const score = (label, id) => counts[label][id] ** 2 / totals[id];
    return Object.fromEntries(Object.keys(counts).map(label =>
        [label, taxonById[Object.keys(counts[label]).sort((a, b) => score(label, b) - score(label, a) || a - b)[0]]]));
};

/**
 * Write the pages by which the states of the story page are shared, in place of those of the last build:
 *   - a taxon, pictured by its photo - those of the checklist, those excluded or under review, and the genera and families
 *   - a region, pictured by the plant chosen by bioreportr.storyBuild.regionTaxa
 *   - any other selection, e.g. by a filter or an area drawn on the map, pictured by a plant found in it, which the story page
 *     chooses among the plants of the checklist with a photo under an open licence - or by one of those excluded or under
 *     review, if it holds only these
 *   - a pane, pictured by the taxon its front matter names as `shareTaxon`, if it names one
 * Any without such a photo is pictured by the site's own image, from `images` and `imageAlt` in the params of hugo.yaml.
 * The story page names these files itself - see bioreportr.share.file in story.js.
 * @param {String} projectDir - The project's directory
 * @param {String} contentDir - The directory holding the story's index.md, whose description describes the site
 * @param {String} outDir - The directory to which the pages are written
 * @param {Object[]} panes - The records of the panes
 */
bioreportr.storyBuild.writeSharePages = function (projectDir, contentDir, outDir, panes) {
    fs.readdirSync(outDir).filter(file => /^(taxon|region|selection|pane)-.*\.html$/.test(file)).forEach(file => fs.unlinkSync(path.join(outDir, file)));
    const {title, params} = yaml.load(fs.readFileSync(path.join(projectDir, "hugo.yaml"), "utf8"));
    const site = {title, siteURL: params.siteURL, image: params.images?.[0], imageAlt: params.imageAlt};
    const indexFile = path.join(contentDir, "index.md");
    const siteDescription = bioreportr.storyBuild.frontMatter(fs.readFileSync(indexFile, "utf8")).description || params.description;
    const {data} = yaml.load(fs.readFileSync(path.join(projectDir, "bioreportr.yaml"), "utf8"));
    const taxa = Papa.parse(fs.readFileSync(path.join(projectDir, "tabular_data", data.summary), "utf8"), {header: true, skipEmptyLines: true}).data;
    const taxonTitle = ({scientificName, iNaturalistTaxonName, commonName}) =>
        (scientificName || iNaturalistTaxonName) + (commonName ? ` (${commonName})` : "");
    const photoAlt = taxon => `${taxon.scientificName || taxon.iNaturalistTaxonName}, photographed for iNaturalist`;
    const taxonById = Object.fromEntries(taxa.map(taxon => [taxon.id, taxon]));
    const openPhoto = bioreportr.storyBuild.openPhoto;
    const shared = taxa.filter(taxon => Number(taxon.inSummary) || taxon.checklist_status || ["genus", "family"].includes(taxon.rank));
    shared.forEach(taxon =>
        bioreportr.storyBuild.writeSharePage(outDir, `taxon-${taxon.id}.html`, site, {
            title: taxonTitle(taxon),
            description: bioreportr.storyBuild.describeTaxon(taxon) || siteDescription,
            image: bioreportr.storyBuild.openPhoto(taxon),
            imageAlt: photoAlt(taxon),
            hash: `#pane:${bioreportr.storyBuild.sharedTaxonPane}&taxon:${taxon.id}`
        }));
    // Pages titled by the site or a region, each pictured by a plant found in what is shared
    const writePictured = (file, pageTitle, taxon, hash) => bioreportr.storyBuild.writeSharePage(outDir, file, site, {
        title: pageTitle,
        description: openPhoto(taxon) ? `Pictured: ${taxonTitle(taxon)}` : siteDescription,
        image: openPhoto(taxon),
        imageAlt: taxon && photoAlt(taxon),
        hash
    });
    const atlasHash = `#pane:${bioreportr.storyBuild.sharedTaxonPane}`;
    taxa.filter(taxon => Number(taxon.inSummary) && openPhoto(taxon)).forEach(taxon =>
        writePictured(`selection-${taxon.id}.html`, title, taxon, atlasHash));
    ["excluded", "underReview"].forEach(status =>
        writePictured(`selection-${status}.html`, title, taxa.find(taxon => taxon.checklist_status === status && openPhoto(taxon)),
            `${atlasHash}&listing:${status}`));
    const regionTaxa = bioreportr.storyBuild.regionTaxa(path.join(projectDir, "tabular_data", data.labels),
        path.join(projectDir, "tabular_data", data.regionIndirection), taxonById);
    Object.entries(regionTaxa).forEach(([label, taxon]) =>
        writePictured(`region-${bioreportr.storyBuild.slug(label)}.html`, `${label} \u2013 ${title}`, taxon, `#pane:Protected&region:${encodeURIComponent(label)}`));
    panes.forEach(pane => {
        const shareTaxon = taxonById[pane.shareTaxon];
        bioreportr.storyBuild.writeSharePage(outDir, `pane-${pane.paneKey}.html`, site, {
            title: pane.title,
            description: siteDescription,
            image: bioreportr.storyBuild.openPhoto(shareTaxon),
            imageAlt: shareTaxon && photoAlt(shareTaxon),
            hash: `#pane:${pane.paneKey}`
        });
    });
    console.log(`Written the pages by which ${shared.length} taxa, ${Object.keys(regionTaxa).length} regions and ${panes.length} panes are shared to ${outDir}`);
};

/**
 * Build the material of a story map.
 * @param {String} contentDir - The directory holding the panes' .Rmd files and the .html knitted from them
 * @param {String} vizDataDir - The directory holding the panes' map data files
 * @param {String} outDir - The directory to which the material is written
 * @return {Object[]} The records written to panes.json
 */
bioreportr.storyBuild.build = function (contentDir, vizDataDir, outDir) {
    const mapData = bioreportr.storyBuild.makeMapData();
    const assets = new Set();
    const panes = bioreportr.storyBuild.findPanes(contentDir).map(({paneKey, htmlFile, frontMatter}) => {
        const {document} = linkedom.parseHTML(fs.readFileSync(htmlFile, "utf8"));
        const {section, data} = bioreportr.storyBuild.extractSection(document, paneKey, mapData);
        bioreportr.storyBuild.localRefs(section).forEach(ref => assets.add(ref));
        // A pane naming a component has its section written into the component's template, and no file of its own
        const file = frontMatter.paneComponent ? null : paneKey + ".html";
        if (file) {
            bioreportr.storyBuild.write(path.join(outDir, file), section + "\n");
        } else {
            bioreportr.storyBuild.writeTemplate(bioreportr.storyBuild.findComponentFile(projectDir, frontMatter.paneComponent), section);
        }
        const dataFile = data.markup ? paneKey + "-data.html" : null;
        if (dataFile) {
            bioreportr.storyBuild.write(path.join(outDir, dataFile), "<div class=\"mxcw-dataPane-widgets\">" + data.markup + "</div>\n");
        }
        // The knit hook of the front matter is R's concern alone
        const rest = bioreportr.storyBuild.censorKeys(frontMatter, ["knit", "paneHandlerLayers"]);
        const paneHandlerLayers = frontMatter.paneHandlerLayers;
        return {...rest, ...bioreportr.storyBuild.paneMapData(vizDataDir, paneKey), paneKey, file,
            dataFile, widgetIds: data.widgetIds, layers: paneHandlerLayers || []};
    });
    Object.values(mapData.sources).filter(source => source.type === "image" && bioreportr.storyBuild.isLocalRef(source.url))
        .forEach(source => assets.add(source.url));
    bioreportr.storyBuild.copyAssets(contentDir, outDir, assets);
    bioreportr.storyBuild.removeStale(outDir, panes);
    bioreportr.storyBuild.writeStoryData(projectDir, outDir);
    bioreportr.storyBuild.writeSharePages(projectDir, contentDir, outDir, panes);
    bioreportr.storyBuild.write(path.join(outDir, "panes.json"), JSON.stringify(panes, null, 2) + "\n");
    bioreportr.storyBuild.write(path.join(outDir, "mapData.json"), JSON.stringify(bioreportr.storyBuild.composeMapData(mapData)) + "\n");
    return panes;
};

module.exports = bioreportr.storyBuild;

if (require.main === module) {
    const [contentDir, vizDataDir, outDir] = process.argv.slice(2);
    if (outDir === undefined) {
        console.error("Usage: node storyBuild.js <contentDir> <vizDataDir> <outDir>");
        process.exitCode = 1;
    } else {
        bioreportr.storyBuild.build(contentDir, vizDataDir, outDir);
    }
}
