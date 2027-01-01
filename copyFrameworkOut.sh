#!/usr/bin/env bash
# Copy the bioReportR "framework" files from this project into another bioReportR project.
#
# Usage: ./copyFramework.sh [-n] <target-project-dir>
#   -n   Dry run - report what would change without copying anything
#
# Deliberately NOT copied:
#  - Project-local content and configuration: hugo.yaml, package.json, mapboxData.json, content/,
#    layouts/partials/custom/head-end.html, layouts/partials/favicons.html, static/local/,
#    bioreportr.yaml (names the data files the story page reads), bioreportr-prep.yaml (those which prepare them), scripts/project.R (the settings of the shared R scripts),
#    scripts/*.R map and analysis scripts
#  - Experimental R parsing work: src/js/parseR.mjs, src/js/r-parser/
#  - The story page's driver static/local/story/<project>-story.vue, its development page static/story/index-dev.html,
#    and the material written into static/story by "npm run story" (src/js/storyBuild.js) from content/story
#  - Generated output: static/vendor, written by "npm run vendor", static/bioreportr/hextra, written by "npm run theme",
#    and docs/

set -euo pipefail

DRY_RUN=0
if [ "${1:-}" = "-n" ]; then
    DRY_RUN=1
    shift
fi

if [ $# -ne 1 ]; then
    echo "Usage: $0 [-n] <target-project-dir>" >&2
    exit 1
fi

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET="$(cd "$1" && pwd)"

if [ "$SRC" = "$TARGET" ]; then
    echo "Target is the same as the source project" >&2
    exit 1
fi

if [ ! -f "$TARGET/src/js/storyBuild.js" ] || [ ! -f "$TARGET/layouts/story/baseof.html" ]; then
    echo "$TARGET does not look like a bioReportR project (no src/js/storyBuild.js or layouts/story/baseof.html)" >&2
    exit 1
fi

FILES=(
    # Ourselves
    copyFrameworkOut.sh
    # Guidance for agents, which covers both projects alike
    AGENTS.md
    # The bioReportR story page - its build step, and its Single File Components, scripts and the
    # htmlwidgets runtime they load. Those it uses of imerss-bioinfo and Infusion 6 are copied into each project's
    # static/vendor by "npm run vendor" (Infusion 6's copyOut.js)
    src/js/storyBuild.js
    # The build's own clean-up of the published site - see "npm run site"
    src/js/adoptPublished.js
    static/bioreportr/sfc/bioreportr-dataPane.vue
    static/bioreportr/sfc/bioreportr-epFilter.vue
    static/bioreportr/sfc/bioreportr-pageFragment.vue
    static/bioreportr/sfc/bioreportr-recordAndTaxaReporter.vue
    static/bioreportr/sfc/bioreportr-sectionTab.vue
    static/bioreportr/sfc/bioreportr-solowRadius.vue
    static/bioreportr/sfc/bioreportr-solowSearch.vue
    static/bioreportr/sfc/bioreportr-solowTaxa.vue
    static/bioreportr/sfc/bioreportr-solowTaxonInfo.vue
    static/bioreportr/sfc/bioreportr-statusFilter.vue
    static/bioreportr/sfc/bioreportr-checklistStatusFilter.vue
    # The filters of the records shown above every checklist, the same in each story
    static/bioreportr/sfc/bioreportr-recordFilters.vue
    static/bioreportr/sfc/bioreportr-taxonAttributeFilter.vue
    static/bioreportr/sfc/bioreportr-timePeriodFilter.vue
    static/bioreportr/sfc/bioreportr-storyMap.vue
    static/bioreportr/sfc/bioreportr-storyPage.vue
    static/bioreportr/sfc/bioreportr-storyPane.vue
    # The atlas's panel, tiles and summaries, and the panes shared between the stories, each laid over the story page by
    # a layer which the project names in its <project>-story.vue, with its own settings - see AGENTS.md. Each project's
    # own content/story/Traces.Rmd, LostPlants.Rmd and Protected.Rmd write their sections into the panes' templates
    static/bioreportr/sfc/bioreportr-atlasPanel.vue
    # The list of the plants of a place, beneath the Atlas's map, made a member of the story page by the atlas's panel
    static/bioreportr/sfc/bioreportr-list.vue
    static/bioreportr/sfc/bioreportr-listInvite.vue
    static/bioreportr/sfc/bioreportr-tracesPane.vue
    static/bioreportr/sfc/bioreportr-lostPlantsPane.vue
    static/bioreportr/sfc/bioreportr-protectedPane.vue
    static/bioreportr/sfc/bioreportr-storyPageTraces.vue
    static/bioreportr/sfc/bioreportr-storyPageLostPlants.vue
    static/bioreportr/sfc/bioreportr-storyPageProtectedAreas.vue
    # The pane in memory of Harvey Janszen, whose map scripts/Janszen_checklists_mapbox.R draws - each project's own
    # content/story/Remembering.Rmd writes its section into the pane's template
    static/bioreportr/sfc/bioreportr-rememberingPane.vue
    static/bioreportr/sfc/bioreportr-storyPageRemembering.vue
    # Community curation - see notes/community-curation-design.md. Each project has its own static/curation/config.json
    # and its own content/story/Curation.Rmd, whose section each build writes into bioreportr-curationPane.vue
    static/bioreportr/sfc/bioreportr-curationPane.vue
    static/bioreportr/sfc/bioreportr-curationForm.vue
    static/bioreportr/sfc/bioreportr-curation.vue
    static/bioreportr/sfc/bioreportr-storyPageCuration.vue
    src/js/consolidateCuration.js
    src/curation/oauthWorker.mjs
    src/curation/wrangler.toml
    src/curation/enrol.mjs
    src/curation/listDiscussions.mjs
    .github/workflows/curation.yml
    static/bioreportr/js/story.js
    static/bioreportr/js/solow.js
    static/bioreportr/vendor/htmlwidgets.js
    static/bioreportr/vendor/htmlwidgets-plotly.js
    static/bioreportr/vendor/plotly-2.1.1.js

    # Story page styling
    # The small data files from which every story page is rendered statically, in place of its own data
    static/bioreportr/data/placeholder/obs.csv
    static/bioreportr/data/placeholder/taxa.csv
    static/bioreportr/data/placeholder/regionIndirection.csv
    static/bioreportr/css/imerss-inat-panels.css
    static/bioreportr/css/imerss-story.css
    static/bioreportr/css/imerss-viz-story.css
    static/bioreportr/css/imerss-blitzr.css
    static/bioreportr/images/imerss-header-cropped.jpg

    # Overrides of the hextra theme: its scripts and styles are published as static files at stable URLs, rather than
    # through Hugo's asset pipeline. src/js/themeAssets.js writes them into static/bioreportr/hextra from the theme and
    # the override of its menu script - each project runs it, as "npm run theme", since it reads the project's hugo.yaml
    src/js/themeAssets.js
    src/hextra/js/menu.js
    layouts/partials/scripts.html
    layouts/partials/head-css.html
    layouts/_default/baseof.html
    layouts/partials/footer.html
    # How a page is named in its tab, and described to sites it is shared on, from params of hugo.yaml - each project
    # gives its own params.siteURL, and params.images for the image shown with a shared page
    layouts/partials/head.html
    layouts/partials/opengraph.html
    layouts/partials/language-switch.html
    layouts/partials/navbar.html
    layouts/partials/search.html
    layouts/partials/sidebar.html
    layouts/partials/subnav.html
    layouts/partials/toc.html
    layouts/shortcodes/new-feature.html
    layouts/story/baseof.html
    layouts/story/single.html

    # Shared R: blogdown hooks and map/geometry utilities
    R/build.R
    R/build2.R
    R/npm.R
    R/knit_render.R
    scripts/utils.R
    scripts/geomUtils.R
    scripts/mapbox_map_common.R
    # The labelling of each record with the regions it falls in, whose project's settings are in scripts/project.R
    scripts/intersectShapes.R
    # The map of the Atlas pane, whose view may be set in scripts/project.R, and the period of the records, which the panes' text gives
    scripts/Community_science_contributions_mapbox.R
    scripts/record_period.R
    # The map and summaries of the Protected Areas pane, whose project's settings are in scripts/project.R
    scripts/Protected_map_mapbox.R
    # The map of Harvey Janszen's checklists, for a project's pane in memory of him, whose settings are in project.R
    scripts/Janszen_checklists_mapbox.R
    # The curation history and the taxa kept off the checklist, read by the curation pane and the Lost Plants gallery,
    # prepared from the lists of checklist-catalogue-alignment-workflow, whose project's settings are in project.R
    scripts/prepare_curation_history.R
    scripts/curation_notes.R
    scripts/prepare_excluded_taxa.R
    # The common curatorial rules, which each project's workflow and the preparation of its site share, and the document of them
    notes/curatorial-rules.md
    scripts/curatorial_rules.R
    # How the records which one source repeats of another are found and eliminated
    scripts/deduplicate_records.R
    # The pooling of the records of many sources, for a project whose workflow does so, whose settings are in project.R
    scripts/consolidate_records.R
    scripts/fetch_gbif.R
    scripts/fetch_inaturalist.R
    scripts/gbif_records.R
    scripts/gbif_sources.csv
    scripts/inaturalist_taxonomy.R
    scripts/sort_fetched.R
    scripts/source_files.R
    scripts/take_sources.R
    scripts/update_records.R
    # The conservation status and origin of each taxon of the summary, from the BC CDC's rankings
    scripts/assign_conservation_status.R
    # The name of each taxon accepted by all the projects, with the ids corrected and the taxa still in question
    scripts/assign_accepted_names.R
    scripts/taxon_id_corrections.csv
    scripts/taxon_names.csv
    scripts/bc_cdc_names.csv
    scripts/common_names.csv
    scripts/write_penultimate_list.R
    scripts/taxon_questions.csv
    # The taxa kept off the checklist, and their records, brought into the story's data for the Atlas and Living Data
    scripts/prepare_set_aside_taxa.R
    scripts/prepare_set_aside.R
    # The study area's boundary as KML, linked from the Atlas pane
    scripts/write_study_area_kml.R
    # The lost plants found again, added to the Lost Plants gallery
    scripts/prepare_rediscovered.R
    # The reporting status of each taxon, assigned afresh from its records
    scripts/assign_reporting_status.R
    # The steps of the workflow, which are the same in every project: its sources, keys and decisions are its own, as are the two scripts of
    # workflow/scripts which read them, write_one_DwC_file_per_source.R and pool_review_decisions.R
    workflow/run_workflow.R
    # The columns and terms of the common review key and working list which each project's workflow writes, and their checks
    scripts/review_key.R
    scripts/write_working_list.R
    # The review list, the workbook in which reviewers settle the names in question: its format, the writing of it, and the
    # collecting of what is filled in
    scripts/review_list.R
    scripts/write_review_list.R
    scripts/collect_review_answers.R

    # Lint configuration
    .eslintrc.json
    .fluidlintallrc.json
)

# The content of a file as it is to be copied - for a Single File Component holding a pane's section, written into its
# <template> block by each project's "npm run story", the source's file with the target's own template, so that the
# section of one project is never copied into another
sourceContent() {
    local f="$1"
    if [ -f "$TARGET/$f" ] && [[ "$f" == *.vue ]] && grep -q "written by src/js/storyBuild.js" "$SRC/$f"; then
        node -e '
            const fs = require("fs");
            const [src, target] = process.argv.slice(1).map(file => fs.readFileSync(file, "utf8"));
            const block = /^<template>[\s\S]*^<\/template>/m;
            const own = target.match(block);
            process.stdout.write(own ? src.replace(block, () => own[0]) : src);
        ' "$SRC/$f" "$TARGET/$f"
    else
        cat "$SRC/$f"
    fi
}

new=0
changed=0
unchanged=0
for f in "${FILES[@]}"; do
    if [ ! -f "$SRC/$f" ]; then
        echo "MISSING in source: $f" >&2
        exit 1
    fi
    if [ ! -f "$TARGET/$f" ]; then
        status="new"
        new=$((new + 1))
    elif sourceContent "$f" | cmp -s - "$TARGET/$f"; then
        unchanged=$((unchanged + 1))
        continue
    else
        status="changed"
        changed=$((changed + 1))
    fi
    echo "$status: $f"
    if [ $DRY_RUN -eq 0 ]; then
        mkdir -p "$(dirname "$TARGET/$f")"
        # Read whole before writing, since the target's own template is read from the file written
        content="$(sourceContent "$f"; printf x)"
        printf "%s" "${content%x}" > "$TARGET/$f"
    fi
done

echo
echo "$new new, $changed changed, $unchanged unchanged$([ $DRY_RUN -eq 1 ] && echo " (dry run - nothing copied)")"
if [ $DRY_RUN -eq 0 ] && [ $((new + changed)) -gt 0 ]; then
    echo "Now run \"npm run build\" in $TARGET to rebuild its story material, vendored framework and site"
fi
