# The records of the region's vascular plants

This folder takes the records of the vascular plants of the Átl'ḵa7tsem/Howe Sound Biosphere Region from their sources to one catalogue.
It is laid out as Galiano's is. The website does not read it yet.

Run it all with `Rscript run_workflow.R`, or from one step on with that step's number, e.g. `Rscript run_workflow.R 2`.

| Folder | What it holds |
|---|---|
| `records/raw` | the sources as they came. Those too large, or too private, to be checked in are in `../big_data` |
| `records/digitized` | each source as a table, `duplicate_records.csv`, the records eliminated as repeats of another, and `records_left_out.csv`, those left out for any other reason |
| `records/digitized/DarwinCore` | one Darwin Core file for each source |
| `keys` | the taxon key, the decisions on names, records and duplicates, and the order of precedence of the sources |
| `summaries` | the summary of the taxa |
| `synthesized` | the catalogue, and the records which are not of a taxon on the summary |
| `working_list` | every name reported, with the decision on it and the evidence for it |
| `scripts` | the steps |

## Duplicates

A record which several sources have is counted once. It is eliminated as redundant from the sources which repeat it, and stays in the catalogue
from the one which holds it. This is done for all sources together in one place, `scripts/deduplicate_records.R`, before their Darwin Core files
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
`occurrenceRemarks`. A decision on a record which is later eliminated follows it to the one kept. `scripts/test_deduplicate_records.R` checks the rules on made-up cases.

## Review

`keys/common_review_key.csv` pools every decision and note on a name, one row each, with the file in which it is to be changed. From it,
`working_list/Howe_Sound_Tracheophyta_working_list.csv` gives every name reported its decision, its records, the evidence for it, and whether it
is still `to_review`, those with most need first. Both are written afresh on each run, in the columns which Galiano's and the Saanich Peninsula's
have, and by the curatorial rules common to the three, in `../notes/curatorial-rules.md`.

- To accept a name under review, reject it, or take one off the checklist, add a row to `keys/checklist_decisions.csv`.
- To give it to another name, add it to `keys/vascular_plant_taxon_key_2024.csv`.
- To keep a plant which E-Flora BC lists as not established in the province, give the reviewers' reason in the column `Kept.On.Checklist` of
  `keys/BC_non_established_plants.csv`.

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
