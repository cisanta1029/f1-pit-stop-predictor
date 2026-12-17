# F1 Pit-Stop Project: Decisions Log

`project_spec.md` (v1.0) is frozen. This log records what we decide and learn after the freeze: EDA findings, implementation choices and resolved open questions, with the reasons and the alternatives considered. Newest entries go at the top of the log. Each entry points to the spec section it affects. What is *configured* is described in `workstation_environment.md`; this log explains *why*.

**Master copy:** `docs/decisions_log.md` in the GitHub repo. Handoff copies elsewhere must be synced to it (see the sync rules in `roadmap.md`).

**Entry template**

```
### YYYY-MM-DD: <short title>
- Phase/chat: <e.g. 4 EDA>
- Spec section: <e.g. 3>
- Decision or finding: <one or two lines>
- Alternatives considered: <optional; what was rejected and why>
- Evidence: <query, notebook, MLflow run, or commit>
- Follow-up: <none, or next task>
```

---

## Status

| Milestone | Status |
|---|---|
| Specification v1.0 frozen | Done (2026-12-13) |
| Phase 1 repo and environment setup | Done (2026-12-17) |
| Acceptance criteria frozen and git-tagged | Pending: record date and tag before the 2026 test |
| 2026 test run | Not started |

---

## Open tasks

These are implementation or EDA tasks, not reasons to revise the spec. Tick them off here with a log entry.

**Data access and setup**

- [ ] Check the data access terms to confirm that private local and cloud storage and the intended use are permitted (Section 12). Blocks the off-site backup copy and the cloud warehouse.
- [ ] Identify which timestamped source messages FastF1 exposes, so they can be preserved at ingestion (Sections 4, 12).
- [ ] Phase 2: decide how FastF1 timedelta fields (`Time`, `LapTime`, `PitInTime`, ...) are stored: integer milliseconds since session start, absolute UTC timestamps, or both. Warehouses handle interval types inconsistently and the point-in-time rule depends on these comparisons.
- [ ] Phase 2: `config.py` deriving data subpaths from `F1_DATA_ROOT`.
- [ ] Phase 2: run `scripts/backup.sh` as the last step of every ingestion run.
- [ ] After the terms check: add an off-site restic copy to a private GCS bucket.

**Labels and events**

- [ ] Validate the pit-event extraction on a sample of known stops, including penalties served during a tire stop and retirements in the pits (Section 2).
- [ ] Verify the denominators behind the preliminary event rates (Section 3). Note: the starter's ~7% figure was for a three-lap window, so a two-lap target should come out lower (roughly 2 × the per-lap stop rate, about 5%). Confirm on eligible rows.

**Point-in-time checks (Section 4)**

- [ ] Validate how FastF1 reconstructs or back-fills `Compound`, `TyreLife`, `FreshTyre` and `Stint`.
- [ ] Audit whether `IsAccurate` depends on information received after the cutoff.
- [ ] Verify that `session.total_laps` is the originally scheduled distance, using a shortened race.
- [ ] Compare the lap-level `TrackStatus` string with the timestamped `track_status` table on safety-car laps.
- [ ] Confirm how the live feed populates records (record a live session, e.g. 2027 preseason testing).
- [ ] Phase 5: decide the split between dbt and the Python feature function. Section 12 puts the feature mart in dbt; Section 4 requires one feature function for historical and live scoring. Likely answer: dbt for staging, labels, eligibility and circuit history; Python for as-of features. Not a spec change.

**Inclusion and exclusion (Section 5)**

- [ ] Count red-flagged races and the rows affected by the red-flag rule.
- [ ] Check whether Qatar 2026 had a maximum-stint or minimum-stop rule (a regulation check, not a data look).
- [ ] Define the observable wet-condition rule (rainfall reported, intermediate or wet tires fitted) and count the affected rows.
- [ ] Build the attrition table.
- [ ] Count eligible races per season, including 2026 (structural count only).

**Seeds and mappings (Section 12)**

- [ ] Normalized compound mapping, including 2018's old compound names.
- [ ] Team lineage mapping across name changes.

**Tooling**

- [ ] Phase 3: delete the dbt smoke model when real staging models exist.
- [ ] Phase 4: add `ipykernel` (dev) and nbstripout; EDA notebooks read pre-2026 models only.
- [ ] Optional: pre-commit hooks (ruff, large-file guard).

**Optional**

- [ ] Choose the cloud warehouse for the stretch deliverable (Databricks Free Edition preferred, BigQuery fallback).

---

## Log

### 2026-12-17: Handoff documents and sync rules
- Phase/chat: 1 Repo and environment setup
- Spec section: none (process)
- Decision or finding: the project can switch between Claude and ChatGPT at any point. `roadmap.md` holds a rolling Checkpoint (replaced every session) and the sync rules; `project_instructions.md` holds one end-of-session procedure for every assistant; learning status sits in `roadmap.md`. Sync is manual: the repo is authoritative for code, the spec and this log; the shared docs folder is authoritative for the handoff-only documents; the owner moves changes between them.
- Alternatives considered: separate checkpoint, sync and learning files (rejected: more files to keep consistent); automated sync between the repo and the shared folder (rejected: not worth the infrastructure for two documents); keeping this log only in the shared folder (rejected: the public repo history is what makes the decision record credible).
- Evidence: this restructuring, 2026-12-17.
- Follow-up: none.

### 2026-12-17: Data backup with restic
- Phase/chat: 1 Repo and environment setup
- Spec section: 12
- Decision or finding: `raw/` and `manifest/` are backed up with restic (encrypted, deduplicated, versioned) to a dedicated ext4 USB drive by `scripts/backup.sh`. The FastF1 cache, DuckDB warehouse and MLflow runs are rebuildable and not backed up. Old backups are never pruned (the data is a few GB at most). The backup runs after each ingestion, not on a timer.
- Alternatives considered: Timeshift (rejected: excludes home directories by default, so it never covered the data); a daily cron job (rejected: the workstation dual-boots and the drive isn't always attached; data only changes during ingestion); exFAT (rejected: no journaling; cross-platform readability is useless because restic data needs restic anyway); cloud bucket first (deferred until the data access terms check).
- Evidence: restore test passed 2026-12-17 (snapshot 85536228, `diff -r` identical, `restic check` clean).
- Follow-up: wire into ingestion (phase 2); GCS copy after the terms check.

### 2026-12-17: CI, dbt and tooling
- Phase/chat: 1 Repo and environment setup
- Spec section: 12
- Decision or finding: GitHub Actions runs on every push to `main` and on pull requests: `uv sync --locked`, ruff check, ruff format check, pytest, then `dbt build --target ci`. The dbt project lives in `dbt/` with `profiles.yml` committed (it holds no secrets): `dev` target at `$F1_DATA_ROOT/warehouse/f1pit.duckdb`, `ci` target a throwaway local file. A smoke model and smoke tests prove the wiring until phase 3. ruff rules E, F, I, B, UP, SIM, line length 88, E501 ignored because the formatter handles length. Boilerplate (CI YAML, dbt config, scripts) may come from an assistant; project logic is written by the owner.
- Alternatives considered: `extend-select` for ruff (rejected for `select`, so the full rule set is visible in the file).
- Evidence: first CI run green, 2026-12-17 (commit SHA not recorded).
- Follow-up: delete the smoke model in phase 3.

### 2026-12-16: Python environment, package layout and path configuration
- Phase/chat: 1 Repo and environment setup
- Spec section: 12
- Decision or finding: Python 3.12 pinned with uv (`.python-version`, `pyproject.toml`, `uv.lock`; `requires-python >=3.12`). Package `f1pit` in a src layout, so tests and Docker import the installed package. Runtime dependencies (dbt-duckdb) are separate from dev ones (ruff, pytest) so Docker can install with `--no-dev`. Dependencies are added only in the phase that needs them; FastF1 will be pinned exactly (`==3.10.0`). Paths come from one variable, `F1_DATA_ROOT=/home/cs/data/f1-pit-stop-predictor`, in a git-ignored `.env`; `.env.example` is committed.
- Alternatives considered: pip with pinned `requirements.txt` (rejected: no cross-platform lock, no Python pinning, slower CI); Python 3.14, the system default (rejected: dbt and compiled packages historically lag new releases); Python 3.13 (probably fine but not verified; 3.12 chosen as the conservative option, with security support to late 2028); several path variables (rejected: one root with derived subpaths leaves less to misconfigure).
- Evidence: commits on `main`; `uv run pytest` and CI pass.
- Follow-up: `config.py` (phase 2).

### 2026-12-16: DuckDB locally, built for a later cloud move
- Phase/chat: 1 Repo and environment setup
- Spec section: 12
- Decision or finding: DuckDB is the warehouse for development, CI and v1. The cloud warehouse stays the spec's stretch goal, but these habits start now to make it cheap: portable dbt SQL (cross-database macros, or wrapping DuckDB-specific functions in macros), no dbt Python models, Parquet with Hive-style partitions as the raw format, warehouse access only through dbt targets and one Python connection module, timing fields stored in portable types, and CI permanently on DuckDB (no cloud credentials in GitHub). No serving API in v1 (Section 12); the prediction ledger and historical replay take its place.
- Alternatives considered: setting up a cloud target now (rejected: the spec allows it only after the local pipeline is reliable, and the data access terms check comes first).
- Evidence: n/a (convention).
- Follow-up: timing-field storage decision (phase 2).

### 2026-12-15: Workstation, repo and data locations, git conventions
- Phase/chat: 1 Repo and environment setup
- Spec section: 12
- Decision or finding: all development on the Ubuntu 26.04 workstation, CPU only. Public repo `cisanta1029/f1-pit-stop-predictor` at `~/code/f1-pit-stop-predictor`, outside Google Drive, SHA-1 object format. Commits and tags are SSH-signed (Verified on GitHub) so the acceptance-criteria freeze tag can be signed. Data lives outside the repo at `~/data/f1-pit-stop-predictor/`; `.gitignore` is a second layer and `.gitattributes` forces LF endings. The spec and this log are committed under `docs/` as master copies. Files are staged explicitly by path. In phase 9, containers run with `--user $(id -u):$(id -g)` (or rootless Docker) so files written to the data root aren't root-owned; the owner runs Docker with `sudo` and deliberately isn't in the `docker` group.
- Alternatives considered: Mac or Windows (WSL2) as the main machine (rejected: Ubuntu matches CI and Docker and keeps all data on one machine); repo inside the Drive-synced folder (rejected: sync can corrupt `.git`); a git-ignored `data/` folder inside the repo (rejected: one git mistake could publish data, `git clean -fdx` or a fresh clone would delete it, and Docker build contexts and editor indexing would pick it up); GitHub's SHA-256 repositories (rejected: public preview since 2026-12-03, can't be converted back, MLflow's git-commit logging on SHA-256 unverified, and hardened SHA-1 plus signing already covers integrity); GPU LightGBM (rejected: can be nondeterministic and the data is small).
- Evidence: first commit `48b4cf8` (docs: add frozen project spec v1.0), signed and verified.
- Follow-up: none.
