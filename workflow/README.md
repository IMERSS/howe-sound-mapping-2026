# The records of the region's vascular plants

This folder takes the records of the vascular plants of the Átl'ḵa7tsem/Howe Sound Biosphere Region from their sources to one catalogue.
It is laid out as the general framework is in every project.

The website takes its records, and which taxa are on its checklist, excluded or under review, from here. After a run, prepare the site's data again
and build the site with `Rscript scripts/update_records.R no-fetch`, from the project's root, which runs the steps listed in `update` in `../scripts/project.R`.

Run it all with `Rscript workflow/run_workflow.R` from the project's root, or from one step on with that step's number, e.g. `Rscript workflow/run_workflow.R 2`.

| Folder | What it holds |
|---|---|
| `records/raw` | the sources as they came. Those too large, or too private, to be checked in are in `../big_data` |
| `records/digitized` | each source as a table, `duplicate_records.csv`, the records eliminated as repeats of another, and `records_left_out.csv`, those left out for any other reason |
| `records/digitized/DarwinCore` | one Darwin Core file for each source |
| `keys` | the taxon key, the decisions on names, records and duplicates, and the order of precedence of the sources |
| `summaries` | the summary of the taxa |
| `synthesized` | the catalogue, and the records which are not of a taxon on the summary |
| `working_list` | every name reported, with the decision on it and the evidence for it |
| `scripts` | the steps which are this project's own: those reading its sources, and the one pooling its keys. The others are in `../scripts`, shared between the projects |

## Duplicates

A record which several sources have is counted once. It is eliminated as redundant from the sources which repeat it, and stays in the catalogue
from the one which holds it. This is done for all sources together in one place, `../scripts/deduplicate_records.R`, shared between the projects, before their Darwin Core files
are written. No source's own script leaves out a repeat.

- `keys/source_precedence.csv` says which source or dataset keeps a record that several have, the lowest rank first, and how its records are matched.
  **A new source needs a row here**, or the run stops.
- `keys/duplicate_decisions.csv` is for decisions by hand, which come before every rule. `same` eliminates the record of that `source` and `recordID` in
  favour of `duplicateOf`; `different` keeps it.
- `records/digitized/duplicate_records.csv` has every record eliminated, the record it repeats, the rule which matched them, whether their names agree, and
  how far apart they are.
- `records/digitized/possible_duplicates.csv` has records which look alike, but are kept, e.g. two specimens of one gathering.

The rules, in order, are a decision, the record's ID, the herbarium's number, and, only for datasets which republish herbaria, the number with its date or
collector, and the gathering. Lists and surveys count in their own right. A record kept without a date, collector or place takes that of its repeat, and says so in
`occurrenceRemarks`. A decision on a record which is later eliminated follows it to the one kept.

## Bringing the records up to date

`Rscript scripts/update_records.R`, run from the project's root, does it all: it fetches the records into `big_data/`, which is not checked in, runs this workflow, prepares and builds
the site, and ends with a report of what there is to look at. The steps which prepare the site are listed, in order, in `update` in `../scripts/project.R`. The workflow takes the latest download there, and sorts every record fetched into those already represented, those identified anew since, which are updated, and those which are new,
by the rules of `../notes/curatorial-rules.md`, 22 to 26. `records/digitized/fetched_records_sorted.csv` counts them, and `records/digitized/identification_changes.csv`
lists each identification which changed. Names never decided on go under review.

## Review

`keys/common_review_key.csv` pools every decision and note on a name, one row each, with the file in which it is to be changed. From it,
`working_list/Howe_Sound_Tracheophyta_working_list.csv` gives every name reported its decision, its records, the evidence for it, and whether it
is still `to_review`, those with most need first. Both are written afresh on each run, in the columns which Galiano's and the Saanich Peninsula's
have, and by the curatorial rules common to the three, in `../notes/curatorial-rules.md`.

- To settle a name in question, fill in its row in the review list - see below.
- To accept, reject or take off the checklist a name which is not in that list, add a row to `keys/checklist_decisions.csv`.
- To give it to another name, add it to `keys/vascular_plant_taxon_key_2024.csv`.
- To keep a plant which E-Flora BC lists as not established in the province, give the reviewers' reason in the column `Kept.On.Checklist` of
  `keys/BC_non_established_plants.csv`.

## The review list

`keys/Howe_Sound_Tracheophyta_review_list.xlsx` has one row for each name in question, in the format of Emma Menchions' review worksheet, with what is
in question in `critical_comments` and those of most evidence first. Its second sheet says how to fill it in. It works in Excel or, once
uploaded, in Google Sheets.

1. Reviewers fill in the yellow columns, and set `review_status` to `complete`, or to `in progress` for a name still to be thought about.
2. Save it over `keys/Howe_Sound_Tracheophyta_review_list.xlsx`. From Google Sheets, first download it with *File > Download > Microsoft Excel*.
3. Run `Rscript workflow/run_workflow.R 3`, or `2` if a name was given to another, so that its records follow. It collects the answers in `keys/review_sheet_answered.csv`, follows them, and writes the list afresh. If any row is not
   valid, it stops and names each such row, and keeps nothing until they are put right.

The list and the answers are not in this repository, which is public: what is made from them has the reviewers' decisions, without their
initials or comments. Keep a copy of both, since without the answers the next run would lose the decisions they hold.

An answer is revisited by changing its row, which stays in the list below those still open. **Download the sheet from Google before each run,
and upload the new list after it**: a list written afresh does not reach the copy on Google by itself.

## Decisions on the sources

- **iNaturalist** (2026-12-28): an observation comes from iNaturalist's own export where that has it, and otherwise from GBIF. The catalogue of June 2026
  had both copies: 15,006 of its 66,611 rows repeated a record, all but one of them an observation of iNaturalist.
- **UBC's specimens of 2022** (2026-12-28): those which UBC has since moved out of the region, though their labels say Garibaldi or Bowen Island, keep their
  position of 2022. The two whose labels say North Delta are left out.
- **Pl@ntNet** (2026-12-28): the records of its dataset "automatically identified occurrences" are left out, since they were identified by image
  recognition alone. Those which its users submitted as observations stay.
- **Specimens mapped outside the region by mistake** (2026-12-28): `scripts/digitize_GBIF_specimens_by_locality.R` finds the specimens whose label names a
  place well within the region, e.g. Bowen Island, but whose herbarium has them outside it. They count as records, but are not mapped.
- **Rare plants** (2026-12-29): the positions of rare plants are shown as their sources give them. Only those which iNaturalist itself obscures are not known.

## Positions to review

A record whose position is to be found by a curator has the `georeferenceVerificationStatus` "requires georeference", and a curatorial note in `georeferenceRemarks`
saying why. All are listed in `keys/georeferences_to_review.csv`. To place one, add a row to `keys/record_decisions.csv` with its `recordID` and name, the action
`move`, and as `newValue` its position as `latitude, longitude`. On the next run it is mapped, marked as verified, and leaves the list.

## The penultimate working list

`../scripts/write_penultimate_list.R`, shared between the projects, writes `working_list/Howe_Sound_Tracheophyta_penultimate_list.csv`: every taxon on the
checklist, excluded or under review, in the columns of the reviewers' Google Sheets, with its name, records, origin and conservation status as they
now are. It is for bringing such a sheet up to date by hand, and is written whenever the site's summary is prepared. It is not in this repository.
