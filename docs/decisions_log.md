# F1 Pit-Stop Project: Decisions Log

`project_spec.md` (v1.0) is frozen. This log records what we decide and learn after the freeze: EDA findings, implementation choices and resolved open questions. Newest entries go at the top of the log. Each entry points to the spec section it affects.

**Entry template**

```
### YYYY-MM-DD: <short title>
- Phase/chat: <e.g. 4 EDA>
- Spec section: <e.g. 3>
- Decision or finding: <one or two lines>
- Evidence: <query, notebook, MLflow run, or commit>
- Follow-up: <none, or next task>
```

---

## Status

| Milestone | Status |
|---|---|
| Specification v1.0 frozen | Done (2026-12-13) |
| Acceptance criteria frozen and git-tagged | Pending: record date and tag before the 2026 test |
| 2026 test run | Not started |

---

## Open tasks carried over from the spec

These are EDA or implementation tasks, not reasons to revise the spec. Tick them off here with a log entry.

**Data access and setup**

- [ ] Check the data access terms to confirm that private local and cloud storage and the intended use are permitted (Section 12).
- [ ] Identify which timestamped source messages FastF1 exposes, so they can be preserved at ingestion (Sections 4, 12).

**Labels and events**

- [ ] Validate the pit-event extraction on a sample of known stops, including penalties served during a tire stop and retirements in the pits (Section 2).
- [ ] Verify the denominators behind the preliminary event rates (Section 3). Note: the starter's ~7% figure was for a three-lap window, so a two-lap target should come out lower (roughly 2 × the per-lap stop rate, about 5%). Confirm on eligible rows.

**Point-in-time checks (Section 4)**

- [ ] Validate how FastF1 reconstructs or back-fills `Compound`, `TyreLife`, `FreshTyre` and `Stint`.
- [ ] Audit whether `IsAccurate` depends on information received after the cutoff.
- [ ] Verify that `session.total_laps` is the originally scheduled distance, using a shortened race.
- [ ] Compare the lap-level `TrackStatus` string with the timestamped `track_status` table on safety-car laps.
- [ ] Confirm how the live feed populates records (record a live session, e.g. 2027 preseason testing).

**Inclusion and exclusion (Section 5)**

- [ ] Count red-flagged races and the rows affected by the red-flag rule.
- [ ] Check whether Qatar 2026 had a maximum-stint or minimum-stop rule (a regulation check, not a data look).
- [ ] Define the observable wet-condition rule (rainfall reported, intermediate or wet tires fitted) and count the affected rows.
- [ ] Build the attrition table.
- [ ] Count eligible races per season, including 2026 (structural count only).

**Seeds and mappings (Section 12)**

- [ ] Normalized compound mapping, including 2018's old compound names.
- [ ] Team lineage mapping across name changes.

**Optional**

- [ ] Choose the cloud warehouse for the stretch deliverable (Databricks Free Edition preferred, BigQuery fallback).

---

## Log

*(No entries yet.)*
