# Curatorial rules common to the projects

The rules by which every project names, describes and reviews its vascular plants, from the sources of the records (upstream) to what
each site shows (downstream). They hold for Galiano Island, Átl'ḵa7tsem/Howe Sound and the W̱SÁNEĆ/Saanich Peninsula alike. The code which
applies them is `scripts/curatorial_rules.R` and the scripts named below, shared between the projects by `copyFrameworkOut.sh`. This
document is shared too.

**What stays with each project.** Whether a plant is on the checklist, doubtful, planted or not established is the judgement of that project's
reviewers. No rule here decides it, and the projects need not agree. A rule may only raise a question for them.

## Names

1. A taxon goes by the name iNaturalist now accepts, so that one plant has one name on every site. The name by which the project's own
   checklist or flora has it is kept beside it, in `checklistName`, and every script finds a taxon by either.
   Where the reviewers' names and iNaturalist's disagree, the BC Conservation Data Centre's is preferred. `scripts/taxon_names.csv` gives each such
   name, which every project then uses, and its basis.
2. The rank of an infrataxon is written as iNaturalist has it, as `ssp.`, `var.` or `f.`. A name carries no `complex`, `agg.`, `s. lat.` or
   `cf.` unless what is meant by it is an open question, or its records are known to be of a complex, by `scripts/taxon_names.csv`.
3. A plant is named to subspecies or variety only where that was determined. One reported only to species is counted with an infrataxon if the
   checklist has only one of them, and is held at species if it has more.
   A species whose records seldom tell its infrataxa apart may be held at species in every project, by giving them its id in
   `scripts/taxon_id_corrections.csv`. *Circaea alpina* is.
   So is a species of which one infrataxon is now another species which is much the less common, e.g. *Plectritis congesta*, beside
   *P. brachystemon*: a record naming only *P. congesta* is counted as that.
4. A taxon's id is that of its accepted name, and one which iNaturalist still keeps. A wrong id is corrected in
   `scripts/taxon_id_corrections.csv`, with the reason. A species which iNaturalist has merged into another, but which is a different plant, keeps
   its own id, e.g. *Erythranthe sookensis*, merged into *E. nasuta*.
   A subspecies or variety which iNaturalist has within its species keeps an id of its own where records naming only the species may be of
   another plant, e.g. *Stellaria borealis* ssp. *borealis*, since ssp. *sitchana* is now *S. sitchana*. Those records are held at species.
5. Two names of one plant are one row of the checklist. It was reported if it was reported under either name.
6. Names are compared without regard to case, the hybrid sign, marks of rank, or the qualifiers of rule 2: see `name_key`.

`scripts/assign_accepted_names.R` applies these to the site's data. The workflow's files keep the names under which the reviewers decided.

A plant has one common name in every project, given by its id in `scripts/common_names.csv`. It is that of the projects' curated summaries: Howe
Sound's, or else Saanich's, or else Galiano's, and iNaturalist's only where none of them has one. Common names are in lower case, but for the names
of people, peoples and places, e.g. *western redcedar* but *Pacific yew* and *Scouler's willow*: see `common_name_case` in `scripts/utils.R`. To
change a common name, change it in that table.

## Origin and conservation status

7. Whether a plant is native or exotic, and its provincial, COSEWIC and SARA statuses, with the year of each, are those of the BC Conservation
   Data Centre's table, matched by name, then id, then synonym. `scripts/bc_cdc_names.csv` gives the plants which the table has by another
   name, or no longer ranks, so that every project has the same for them.
8. An infrataxon the table lacks is never given its species' status. A species of which the table ranks only infrataxa has whatever they share,
   leaving out any of unknown rank (SU). Where they differ, its rank is given as "ranked by subspecies".
9. Where the table says nothing, the project's checklist does. `conservation_source` says which was used. A plant whose origin neither gives
   is "unknown".

`scripts/assign_conservation_status.R` applies these.

## Plants not established in BC

10. A name on E-Flora BC's list of the plants not established in the province, `workflow/keys/BC_non_established_plants.csv`, is always a question
    for the reviewers, whether on the checklist or under review. The list never removes a plant.
11. To keep one, the reviewers' reason goes in the column `Kept.On.Checklist`, and it isn't asked again.

## The evidence for a name, and the order of review

These are Emma Menchions' steps, from `checklist-catalogue-alignment-workflow`, with the thresholds set there.

12. Every name is scored by four things: a voucher specimen; whether it is confirmed for the region; 10 or more records; and fewer than 75% of its records
    still needing an identification.

    | It has | `confidence` |
    |---|---|
    | all four | high |
    | three | medium-high |
    | two | medium-low |
    | one or none | low |

    A name new to the checklist is always low if it has a single record, or if all its records need an identification.
13. A name is confirmed for the region, `regionally_confirmed`, if the BC Conservation Data Centre lists it, or its species, for the province. That table takes
    the place of the regional list of 2024: they agree on 97% of the names which both have judged.
14. `to_review` orders the review. It is `yes` for an open name on low or medium-low evidence, or on E-Flora BC's list; `maybe` for an open name on better
    evidence; and `no` once decided.
15. The score never decides. No name is accepted or rejected automatically, however good or poor its evidence. Those which the original workflow accepted
    automatically stand as they were recorded.

Scores already recorded in a project's review are kept, and only names without one are scored afresh.

## Decisions

16. Every decision and note is one row of the project's `workflow/keys/common_review_key.csv`, in the columns which `scripts/review_key.R` defines. The key and the working
    list are written by the workflow. A decision is changed only in the file which the key's `keptIn` names.
17. A decision stands until its reviewers change it. It gives its justification alone, since who made it and when have fields of their own, and is recorded in the names of those who made it. Nobody's note is written or signed for them.
18. The original wording of a source, account or note is never changed.
    A decision on a name which every project follows, in `scripts/taxon_names.csv` or `scripts/taxon_id_corrections.csv`, names who
    made it and when there, and is a note of each project's key. A correction of an id alone isn't a decision, so names nobody.

## The memory of names

19. No name is changed without the one before it being kept, whatever changes it: a reviewer, this workflow, or iNaturalist.
20. A record keeps its names in the fields of Darwin Core: `scientificName` (`taxon_name` in the Saanich Peninsula's files) is the name now applied to it,
    `previousIdentifications` every name we applied to it before, the latest last, and `verbatimIdentification` the name by which its source has it, which we never
    change: it only follows its source, by rule 23.
21. Every name and iNaturalist id which a taxon of the checklist has had is kept in the project's `name-history` table, which is only ever added to, and is given
    in its summary as `previousNames`.

`scripts/assign_accepted_names.R` does this whenever a name changes, and stops if any name would be lost. Names are changed for a site by that script alone, or
in the workflow's key, whose records keep `verbatimIdentification` too.

## Bringing the records up to date

22. Every record fetched from iNaturalist or GBIF is compared with those which the project has. Which record it is, is told by its identifiers first: its number on
    iNaturalist or GBIF, its `occurrenceID`, or for a specimen its herbarium and catalogue number. Only a copy without its herbarium's number is matched by its collector, day
    and collector's number or name. The names are compared only then, to tell whether the record has changed. It is one of three:
    - **already represented**, with the same identification: it is dropped
    - **changed**: the same record, identified anew since. It is updated, by rule 23
    - **new**: it is added, under the source which holds it
23. An older copy is never taken for a mere repeat of a newer one. Where the observer's or herbarium's own dataset now has another identification, the record takes it,
    goes to that taxon, and keeps the former one in `previousIdentifications`. A synonym, or another spelling, is no change. One named less precisely in a copy changes nothing,
    nor does the name given by a dataset which republishes others. A reviewer's decision on a record stands: one renamed is known by its number, and keeps the reviewer's
    name; one rejected, or left out of the reviewed catalogue, stays out. Another record of a gathering which a reviewer rejected is pointed out in the report, to be decided on too.
    The name is that which the source itself gives, not GBIF's, which leaves out a *cf.* or *aff.*: a specimen named with doubt is a record of its genus alone, and one named as a hybrid, e.g. *Rumex crispus* x *obtusifolius*, is a record of the hybrid, not of its first parent. Records of absence,
    of a plant looked for and not found, are not taken.
24. GBIF is where a record was found, never its source. `scripts/gbif_sources.csv` gives the source of each dataset or institution, e.g. every specimen of the Royal BC Museum
    goes with `RBCM`, from whatever file it comes, and the datasets which are left out, with why.
25. A name which the project has never decided on goes under review: to the *Under review* tab of the site, and to the working and penultimate lists, with its records. Nothing
    fetched changes what is on the checklist. A name never reviewed, whose every record has since been identified otherwise, leaves the list.
26. `workflow/records/digitized/fetched_records_sorted.csv` counts the records of each kind, by dataset, and `identification_changes.csv` lists each changed identification: what it was,
    what it is, and what was done. The second is only ever added to.

To bring a project up to date, from its root, e.g. once a month:

    Rscript scripts/update_records.R

or all three, one after another, from any of them: `Rscript scripts/update_records.R . ../galiano-island-flora ../howe-sound-mapping-2026`.

| Step | What runs | Who |
|---|---|---|
| 1. Fetch | `scripts/fetch_inaturalist.R`, for what was added or changed since the last fetch, and `scripts/fetch_gbif.R`, whose settings are in `scripts/project.R` | the command |
| 2. Sort, update and pool | `workflow/run_workflow.R` | the command |
| 3. Prepare the site | the scripts named, in order, in `update` in `scripts/project.R` | the command |
| 4. Check | it stops here, before the site is built, if the checklist has gained or lost a plant, if more than one plant in twenty has another status, or if records have gone missing | the command, and a curator if it stops |
| 5. Build | the panes named in `update`, and `npm run build` | the command |
| 6. Read the report | `big_data/update_report.md`: how many records are of each kind, the names newly under review, the statuses changed, and the specimens identified anew | a curator |
| 7. Commit and publish | | a curator |

The command commits and publishes nothing. If a step fails, it says which and stops; run it again once that is put right. With `no-fetch` it prepares the site again
without fetching, e.g. once reviewers have made decisions. With `go-on` it builds the site after a check which stopped it. Observations deleted from iNaturalist can't
be told from what has changed, so once or twice a year run it with `complete`, which asks for every one.

The names are matched to iNaturalist's taxonomy by `scripts/inaturalist_taxonomy.R`, with `taxonomy.assignr`, against the taxonomy on the machine, which
`taxonomy.assignr::update_dumps()` brings up to date.

Two of these steps are to be Antranig Basman's, and are kept apart so that his can take their place without the others changing: the matching of names to iNaturalist's
taxonomy in step 2, and in step 3 the assignment of the summary's taxa, by `assignBNames.js`, and the packing of the data which the site reads, by `R/build.R`.

## The names of fields

The fields of every record, of the working list, and of what is downloaded from the sites are named by Darwin Core wherever it has a term, e.g. `scientificName`,
`verbatimIdentification`, `vernacularName`, `establishmentMeans`, with its values. Two kinds of field keep other names:

* those of a file which the project receives, or which reviewers fill in: the Google Sheet and the penultimate list for it, the taxon keys and the curated summaries
* those which the site's framework reads by name, in the table of taxa: `id`, `parentId`, `rank`, `commonName`, `iNaturalistTaxonId`, `iNaturalistTaxonName`,
  `iNaturalistTaxonImage`, `inSummary`, `reportingStatus`, `nameStatus`, `introduction_status` and `solow_EP`. Renaming one of these breaks the site. Nor may that
  table have a field `taxonName`, which the framework takes as a name of its own

The fields of records by which the site selects them must be in every project, even if blank: a query naming a field which the data lacks stops the page. They are
`iNaturalistTaxonId`, `decimalLatitude`, `decimalLongitude`, `occurrenceID`, `eventDate`, `recordedBy`, `locality`, `datasetName` and `ProtectedArea`.

## Open questions

`scripts/taxon_questions.csv` lists the names which these rules don't settle, and why. Each keeps its checklist's name until the reviewers decide,
and where its origin and status depend on the answer, those too, as `held` says. To settle one, delete its row, correct the id in
`scripts/taxon_id_corrections.csv` if need be, and run the scripts again. Since the file is shared, that settles it for every project.

## Where each step comes from

The workflow is one general framework for every project: one Darwin Core file for each source, pooled, repeats eliminated by the precedence of sources, then
named by one key, then reviewed from one list. The evidence score and the order of review are Emma Menchions', as is the format of the review worksheet.
