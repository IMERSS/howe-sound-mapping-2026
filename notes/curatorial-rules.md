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
2. The rank of an infrataxon is written as iNaturalist has it, as `ssp.`, `var.` or `f.`. A name carries no `complex`, `agg.`, `s. lat.` or
   `cf.` unless what is meant by it is an open question.
3. A plant is named to subspecies or variety only where that was determined. One reported only to species is counted with an infrataxon if the
   checklist has only one of them, and is held at species if it has more.
4. A taxon's id is that of its accepted name, and one which iNaturalist still keeps. A wrong id is corrected in
   `scripts/taxon_id_corrections.csv`, with the reason.
5. Two names of one plant are one row of the checklist. It was reported if it was reported under either name.
6. Names are compared without regard to case, the hybrid sign, marks of rank, or the qualifiers of rule 2: see `name_key`.

`scripts/assign_accepted_names.R` applies these to the site's data. The workflow's files keep the names under which the reviewers decided.

## Origin and conservation status

7. Whether a plant is native or exotic, and its provincial, COSEWIC and SARA statuses, with the year of each, are those of the BC Conservation
   Data Centre's table, matched by name, then id, then synonym.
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
17. A decision stands until its reviewers change it. It gives a reason, and is recorded in the names of those who made it. Nobody's note is written or signed for them.
18. The original wording of a source, account or note is never changed.

## Open questions

`scripts/taxon_questions.csv` lists the names which these rules don't settle, and why. Each keeps its checklist's name until the reviewers decide,
and where its origin and status depend on the answer, those too, as `held` says. To settle one, delete its row, correct the id in
`scripts/taxon_id_corrections.csv` if need be, and run the scripts again. Since the file is shared, that settles it for every project.

## Where each step comes from

The workflow follows Galiano Island's: one Darwin Core file for each source, pooled, then named by one key, then reviewed from one list. The removal of duplicate
records and the precedence of sources are Howe Sound's. The evidence score and the order of review are Emma Menchions', as is the format of the review worksheet.
