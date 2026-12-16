# F1 Pit-Stop Propensity: Project Specification v1.0

**Author:** Carlos Santa
**Status:** Final. Frozen for implementation. Remaining empirical questions are tracked as implementation or EDA tasks, not as reasons to revise this specification.
**Format:** A one-page summary comes first; Sections 1–12 hold the full detail.

**Guiding principle.** Point-in-time correctness, reproducibility, production readiness and credible evaluation are non-negotiable. Exhaustive edge-case handling, sophisticated modeling extensions and marginal predictive gains are not. The goal is a well-engineered, defensible MVP that can become a living product during the 2027 season.

---

## Summary

**Question.** At the end of each lap of a Formula 1 race, how likely is it that a given driver makes a pit stop on one of the next two laps, using only information available at that moment?

**User and decision.** A race strategist watching rival cars from the pit wall. An alert prompts the team to reassess strategy and prepare the crew to cover, undercut or stay out. A missed stop is assumed, as an illustrative 3:1 ratio, to cost three times a false alarm, which sets the alert threshold at 0.25; other ratios are tested in sensitivity analysis (Section 1).

**Target.** A qualifying stop is a pit entry with a tire change and a return to the race; penalties without a tire change, retirements in the pits and red-flag tire changes do not count. The label is whether such a stop happens on lap t+1 or t+2 (k = 2, which leaves time to prepare and to pit before a competitor) (Section 2).

**Data and unit.** Public F1 timing data via FastF1, 2018–2026: one row per driver per completed lap, snapshotted when the car crosses the timing line. All completed laps pass through the pipeline; only eligible observations receive predictions and alerts (Section 3). Features use only information available at that moment, distinguishing event, availability and ingestion time, and are enforced by automated leakage tests (Section 4). v1 covers dry racing: scoring stops when wet conditions become observable and after a red flag; sprints and races with special stop rules are excluded (Section 5).

**Evaluation design.** Five rolling-origin folds by season (validation seasons 2021–2025, including the 2022 regulation change) for selection. 2026, a new regulation era, is the untouched test: before the test run it is used only for structural integrity checks, and it is evaluated once (Sections 5–6).

**Candidates.** Baseline 0 (constant rate, no-skill reference), Baseline 1 (circuit stint-length rule of thumb), Baseline 2 (two-lap event probability table by compound and tire age, the bar to beat), regularized logistic regression, and LightGBM, all with deterministic training-only fallbacks so every candidate scores the same rows (Sections 7–8).

**Primary metric.** Mean alert cost at the 0.25 threshold, (FP + 3 × FN) / N, compared against an explicit never-alert policy, with stop-level recall, alert burden, discrimination, calibration and skill scores as secondary metrics, and paired race-level bootstrap intervals (Section 9).

**Acceptance bar.** A trained model must beat the never-alert policy and cut mean alert cost by at least 10% relative to Baseline 2, with a confidence interval excluding zero and operational guardrails met. LightGBM must also beat logistic regression by 5%; otherwise the simpler model stays champion. The 2026 result is labeled confirmed improvement, inconclusive or confirmed deterioration; a confirmed improvement establishes eligibility for prospective validation, not readiness to advise teams. Criteria are frozen and git-tagged before the test (Section 10).

**Engineering.** Incremental, idempotent ingestion to Parquet with retained snapshots, preserved source messages and a manifest that pins each experiment's data version; dbt models and tests on DuckDB (cloud warehouse as a stretch deliverable); MLflow tracking and registry; Docker; CI on synthetic fixtures with no data or credentials in GitHub; an append-only prediction ledger with a historical race replay, ready for 2027 (Section 12).

**Deferred.** Telemetry, wet-weather and post-red-flag strategy, multiple horizons, survival models, team-specific rival prioritization, context-dependent costs, strategy optimization, and live deployment (Section 11). No claim of race-time or strategic benefit is made without simulation or prospective evaluation.

**Status.** Specification v1.0, frozen. Next step: ingestion.

---

## 1. Decision and stakeholder

**Primary user and decision.** An F1 race strategy engineer monitoring direct competitors during a Grand Prix. At each completed lap, the strategist uses predicted competitor pit stop probabilities to determine whether an impending stop warrants immediate tactical strategy reassessment before their own driver's next pit entry opportunity.

**Available actions and actionable lead time.**

| Action | What it means | Warning needed |
|---|---|---|
| Cover | Pit preemptively to defend against a competitor's undercut. | ~1–2 laps |
| Undercut | Pit before a competitor ahead to exploit the performance advantage of fresher tires. | ~1–3 laps |
| Prepare | Ready the pit crew and evaluate alternative strategies without committing to a stop. | ~1–2 laps |
| Stay out | Maintain or extend the current stint. Proactive stint-extension planning would benefit from a longer 2–5 lap horizon and is deferred beyond the MVP. | 2–5 laps (deferred) |

These lead times are proposed operational assumptions. The primary two-lap prediction horizon supports covering, undercutting and pit crew preparation.

**Alert trigger and error economics.** An alert triggers tactical strategy reassessment and pit crew preparation, not an automatic pit stop. A false alarm consumes personnel attention and may contribute to alert fatigue, while a missed alert reduces the opportunity to anticipate and respond to a competitor's stop. For the initial evaluation, a missed alert is assumed to be three times as costly as a false alarm. This 3:1 ratio is an illustrative assumption, not an empirically established value; sensitivity analysis tests alternative ratios (Section 9).

Under a simplified cost-sensitive classification framework, the resulting alert threshold is:

```
p* = C_FA / (C_FA + C_Miss) = 1 / (1 + 3) = 0.25
```

An alert is generated when the predicted probability exceeds 25%. This establishes the importance of probability calibration. Sensitivity analysis will evaluate alternative cost ratios, including scenarios where alerts directly influence pit stop decisions.

**Value proposition.** The model earns a strategist's trust by demonstrating, on unseen races, that combining historical circuit patterns with evolving race conditions produces more accurate, better-calibrated and earlier actionable pit stop predictions than conventional tire-age and pit-window heuristics.

---

## 2. Target and horizon k

**Event definition.** A qualifying pit stop is defined as a pit lane entry resulting in a tire change, followed by a return to the race.

| Counts | Does not count |
|---|---|
| Normal tire stops, including under safety car or virtual safety car conditions | Drive-through penalties |
| Penalties served in conjunction with an otherwise qualifying tire stop | Stop-go penalties without tire changes |
| | Retirements in the pits |
| | Tire changes under red flag conditions |

**Event identification and lap assignment.** FastF1's `PitInTime` is the primary event marker, with `PitOutTime`, `Stint`, `Compound`, `TyreLife`, and race control information used to validate and classify the event. The event is assigned to the in-lap, representing when the driver commits to entering the pit lane. Subsequent tire and pit exit information may be used for label construction but not as predictive features before they become available. The event extraction logic will be validated against a sample of known pit stops.

**Prediction horizon.** The primary prediction horizon is **k = 2 laps**. At the completion of lap t, the model predicts whether a qualifying pit stop will occur on lap t+1 or t+2. This horizon directly supports the actionable warning requirements established in Section 1 for covering an undercut, initiating an undercut, and preparing the pit crew.

A one-lap horizon (k = 1, the textbook discrete-time hazard) was considered and rejected: it provides less tactical preparation time and may leave insufficient opportunity to pit before a competitor, which an undercut requires. The cost of k = 2 is overlapping label windows: a single stop makes the two preceding rows positive. This is handled in evaluation, not by changing the target (see Section 3).

**Terminal events and incomplete observation windows.**

- Observations near the end of the race remain eligible while the driver is active. If the driver finishes or retires before the prediction window closes without making a qualifying pit stop, the observation is labeled negative. If a qualifying stop occurs before finishing or retiring, it is labeled positive.
- Retirement is treated as a competing terminal event rather than an unknown outcome. Although we cannot observe whether a retired driver would have pitted had they continued racing, a retired competitor no longer presents a strategic pit stop threat. Negative labeling therefore aligns with the operational objective.
- The number and percentage of observations affected by retirement will be reported, and a sensitivity analysis excluding these observations will assess their influence on model performance.
- Observations with genuinely unknown outcomes due to incomplete timing data are excluded. No predictions are generated after a driver finishes or retires.

---

## 3. Unit of prediction

**Unit of prediction.** One row per driver per completed lap: a snapshot of what is visible about that car when it crosses the timing line at the end of lap t. The row's features use only information known at that moment; its label says whether a qualifying stop occurs on lap t+1 or t+2. A typical race yields about 1,100 rows (≈20 drivers × ≈55 laps).

**Pipeline vs. eligibility.** Every completed lap observation may pass through the pipeline, so feature computation behaves the same on every lap and is ready for live use. Only eligible observations receive operational predictions and alerts, and only they are used for training and evaluation; an `is_eligible` flag marks them. Eligibility is decided only from information available at scoring time; labels may use outcomes observed later. Ineligible rows:

| Excluded row | Why |
|---|---|
| Lap 1 | No prior lap time, chaotic gaps, and lap-1 stops are mostly damage rather than strategy. |
| In-laps | The stop is already visible by the end of the lap (`PitInTime` is set), so there is nothing to predict; keeping it would also teach the model "oldest tires, no stop." |

**Early-stint laps are kept.** Out-laps and the lap after them stay eligible once the driver is back racing. Stops this early are rare and usually exceptional (wrong tire choice, damage, rapidly changing conditions), but they are real. These rows are mostly easy negatives, which can make log loss and Brier score look better (lower) without reflecting skill, so as a lightweight check:

- the frequency of qualifying stops within early-stint prediction windows is counted;
- performance is compared with and without these rows;
- performance on established stints is reported separately if useful.

Metrics are reported on eligible rows so they describe the situations where a strategist actually needs help. The number of rows removed by each rule will be reported.

**Overlapping windows and the independent unit.** With k = 2, adjacent rows share label windows (row t looks at laps t+1 and t+2; row t+1 looks at laps t+2 and t+3), so one stop creates two positive rows. The number of independent events is therefore the number of stops, not the number of positive rows. The data probe produced two preliminary figures, about 7% positive rows for the two-lap target and about 2.5% of laps ending in a stop. Their denominators are verified in EDA: if both use the same denominator they are inconsistent, since one stop generates at most two positive rows. Neither is treated as an established fact. Rows are also correlated through their features (tire age 16 and 17 look alike). Therefore:

- Confidence intervals are computed by bootstrapping whole races, not individual rows.
- A stop-level metric (e.g. share of stops flagged at least one lap before the in-lap) is reported alongside row-level metrics, since row-level recall can over- or understate how many stops were actually caught in time.

---

## 4. Point-in-time rule

**The rule.** A feature for driver D on lap t can only use data with a timestamp at or before the moment D crossed the line to end lap t. The rule is defined by timestamps, not by records or lap numbers, because cars finish lap t at different moments.

**Lag is leakage in a backtest.** Historical data is fully populated, so information that would arrive a few seconds late in a live race is already in the table. Any feature built with a join on lap number can pick it up. All cross-driver features join on timestamps, never on lap number.

**Three kinds of time.**

| Time | Meaning |
|---|---|
| Event time | When something happened on track. |
| Availability time | When the information became available to the prediction pipeline. |
| Ingestion time | When our system retrieved or stored the information. |

The point-in-time rule is about availability time. A value being observable during a race does not guarantee it was available to the pipeline at the prediction cutoff. Where FastF1 reconstructs or fills values, their availability at time T is treated as something to validate, not assume, using the underlying timestamped source messages preserved at ingestion (Section 12) wherever they are accessible.

Historical availability times may not be recoverable for every attribute. These limitations are documented, and a simple, conservative policy applies: a value whose availability at T cannot be established is used only as of the previous completed lap, or left missing with a "was missing" flag. These are validation requirements, not an assumption that FastF1 leaks; where a check fails, the simplest fix is preferred over building a custom reconstruction engine.

**Live data and train/serve skew.** In a live race, records may arrive in pieces (e.g. sector times as they are set) rather than as complete lap rows; this will be confirmed by recording a live session. Because the rule is timestamp-based, it holds either way. To avoid skew between training (finished lap tables) and live scoring (a stream), one feature function builds features from "all data up to timestamp T" in both settings.

**Feature groups and point-in-time review.**

| Group | Source | Verdict | Condition or fix |
|---|---|---|---|
| A. Tire and stint state | `laps`: `Compound`, `TyreLife`, `FreshTyre`, `Stint` | Conditionally safe | Pending validation of how FastF1 reconstructs and back-fills these fields. Where a value's availability at T cannot be established, it is left missing (with a "was missing" flag), not recovered from later laps. |
| B. Pace and degradation | `laps`: `LapTime`, sector times, speed traps, `IsAccurate` | Safe, with exclusions | `Deleted` and `IsPersonalBest` are excluded: both depend on stewards' deletions made later. "Best lap so far" is computed from `LapTime`. Rolling windows use laps ≤ t only (no centered windows). Comparisons to other drivers use only laps completed before D's crossing. `IsAccurate` is audited to confirm it does not depend on information received after the cutoff. |
| C. Position and gaps | `laps`: `Position`, `Time`, `LapStartTime` | Safe with fix | Gap to the car ahead is known at D's crossing. Gap to the car behind is not (it crosses later). Cross-driver features use timestamp-based as-of joins (the latest value available at D's crossing), not an automatic previous-lap value. |
| D. Race progress | `session.total_laps`, `LapNumber` | Safe, to verify | Per the FastF1 docs, `total_laps` is the originally scheduled count, so a shortened race does not leak its early finish; this is verified on a shortened race. Never use the maximum `LapNumber`. |
| E. Track status | `laps.TrackStatus`, `session.track_status`, `race_control_messages` | Safe, to verify | Timestamped status changes are safe. Verify by hand on SC laps that the lap-level `TrackStatus` string does not include statuses starting after D's crossing. |
| F. Rival activity | Other drivers' `PitInTime`, `PitOutTime`, `Compound` | Safe with fix | Only count rival stops with `PitInTime` ≤ D's crossing time. A lap-number join would leak stops made later on the same lap. |
| G. Strategy constraints | This driver's `Compound` and `Stint` history | Safe | Counted over laps ≤ t only. |
| H. Circuit history | Earlier races' `laps`, `session.event` | Safe if as-of each race | Computed as of each race using only information available before it, including for rows inside the training set (no averages over the whole training window). Kept in v1: baseline 1 depends on it. |
| I. Weather | `weather_data` | Safe | Use the latest reading at or before T (logged about once a minute). |
| J. Identity | `laps`: `Driver`, `Team`; `results`: `GridPosition` | Safe with restriction | Only `GridPosition` is taken from `results`; final `Position`, `Status` and `Points` are excluded. Team names change across seasons, so teams are mapped to stable lineages (or team is dropped). |
| K. Telemetry (deferred) | `car_data`, `pos_data` | Safe in principle | Deferred from v1. If added, avoid interpolated values near T that draw on samples after T. |

**Automated leakage tests.**

1. **Truncation (prefix-invariance) test:** build features for a full race; for sampled (driver, lap) pairs, delete all data timestamped after the driver's crossing time, rebuild, and assert the features are identical. Runs in CI on synthetic fixtures, and locally on the actual timestamped source messages FastF1 exposes, not only on reconstructed lap tables. Catches C, E and F.
2. **Forbidden columns:** no feature derives from `Deleted`, `IsPersonalBest`, or `results` columns other than `GridPosition`.
3. **Circuit history:** every circuit-history value joined to a row comes only from races before that row's race.
4. **Rival stops:** every rival stop counted for a row has `PitInTime` ≤ that row's crossing time.

---

## 5. Inclusion and exclusion

**Seasons.** 2018–2026. 2026 is kept because 2027 runs on the same regulations, which makes it the most relevant season for the live version. It serves as the final test season (see Section 6), which measures how well the model holds up across a regulation change; the 2027 live model is retrained on all seasons including 2026.

**Protecting the 2026 test season.** 2026 data may be ingested and checked for basic structural integrity (schema, completeness, row counts). Its target distribution, strategic patterns and model performance must not inform feature selection, model development, calibration or acceptance criteria. The comparison of stops per race and stint lengths between 2025 and 2026 is moved to the final evaluation phase, after the test run.

**Race-level exclusions.**

| Rule | Decision | Rationale |
|---|---|---|
| Wet conditions | Scoring suspended once wet conditions are observable | v1 covers dry racing; wet strategy follows different incentives. Whole races are not excluded because they later turn wet, which would be retrospective selection and would not match live use. Dry-weather rows before the change stay eligible; scoring stops once rainfall is reported or intermediate or wet tires appear, using the same logic in historical and live scoring. Stops in those rows' windows still count as positives even if weather-driven. Resuming scoring after a wet-to-dry transition is deferred to v2. |
| Sprint races | Excluded | Short races with different stop incentives (usually no stops). |
| Special stop rules | Excluded | Mandated stop counts or maximum stint lengths change the strategic calculus: Qatar 2023 (18-lap maximum stint), Monaco 2025 (minimum two stops), Qatar 2025 (25-lap maximum stint). Monaco 2026 reverted to normal rules. Qatar 2026 to be checked. |
| Red-flagged races | Scored up to the red flag | Red-flag tire changes are free and reset every stint. Eligible rows before the red flag are kept, with labels built from the complete event history (a red-flag tire change is still not a qualifying stop, per Section 2). Rows after the red flag are not scored in v1. The same rule applies to training and test. |

**Row-level rules.**

- **Labels are built before any filtering.** Pit events come from the full lap table, so a row dropped for data quality can never delete a stop from the labels.
- **Inaccurate laps (`IsAccurate == False`) are kept.** They are mostly lap 1, in- and out-laps and SC laps; lap 1 and in-laps are already ineligible (Section 3), and SC laps are where many stops happen. The flag is used inside pace features: rolling pace is computed from accurate laps only.
- **Missing `LapTime`:** row kept. Pace features carry forward the last valid value with a "was missing" flag (LightGBM handles missing values directly).
- **Missing tire attributes:** left missing with a "was missing" flag when their availability at the cutoff cannot be established; not recovered from later laps (Section 4, group A).
- **Early retirements are not excluded.** Excluding drivers who retire in the first laps would use future information and conflict with treating retirement as a competing terminal event (Section 2). Their eligible rows are kept like any other.
- **Lapped cars are kept.** They still take part in strategy battles (e.g. midfield fights for points), and their stop timing has its own logic (pace distorted by blue flags, cheap stops under safety cars, unlapping behind the safety car). A "laps down" feature captures this, and dropping them would train the model only on front-runners. Metrics may be reported separately for lapped and unlapped cars.

**Attrition table.** The final report includes a table starting from all driver-laps and showing the number and percentage of rows and races removed by each rule above (including the Section 3 eligibility rules), ending at the final modeling set.

**Principle.** Prediction eligibility is determined only from information available at scoring time; labels may use outcomes observed afterwards.

---

## 6. Train / validation / test split

**Seasons.** FastF1 lap-level timing data starts in 2018, so the project uses every available season: train 2018–2024, validate 2025, test 2026. The training window already spans one regulation change (2022: ground-effect cars, 18-inch tires), which makes generalization across regulation sets testable.

**Rolling-origin folds (not leave-one-race-out).** Leaving out random races would let the model learn from later seasons (newer tire behavior, strategy trends, circuit history built from the future) and overstate performance. Folds are expanding windows by season; each trains on all seasons before its validation season:

| Fold | Train | Validate |
|---|---|---|
| 1 | 2018–2020 | 2021 |
| 2 | 2018–2021 | 2022 (regulation change) |
| 3 | 2018–2022 | 2023 |
| 4 | 2018–2023 | 2024 |
| 5 | 2018–2024 | 2025 |

Final run: train on 2018–2025, test once on 2026. Fold 2 doubles as a rehearsal for 2026: it shows how much performance drops across a regulation change before the real test is touched. Circuit history (Section 4, group H) is computed as of each race, so no fold's features use races after the row being scored.

**Circuits in train and test.** No circuit-ID feature is used: one category per track overfits and cannot handle new tracks. Circuit history describes a track by what it does to tires instead. The same circuits appear in train and test, which matches live use, where the model always scores tracks with history. New circuits have no history; they fall back to the overall typical stint length for the compound and are reported separately in the test.

**Tuning and test discipline.**

- Everything is tuned on the rolling validation folds only: hyperparameters, feature choices, calibration, and the champion/challenger decision.
- Before the test run, the acceptance bar (Section 10) and the final model configuration are frozen and committed with a git tag.
- 2026 data is kept out of the training and validation code paths (a separate dbt model read only by the final evaluation script). Only structural integrity checks touch it before the test (Section 5).
- The test run is logged in MLflow once. If anything is changed after seeing it, the write-up says so and the 2026 result is reported as a validation result, not a clean test.
- 2027 live races provide a second, fully fresh test.

---

## 7. Baselines

**Baseline 0: unconditional event probability (no-skill reference).** Every eligible driver-lap gets the same predicted probability: the share of eligible training rows that are positive. For example, if 7% of eligible training rows are positive (a preliminary figure), every row is assigned 0.07, regardless of tire age, compound, circuit or race conditions. It is recalculated for each rolling fold from that fold's training data only and evaluated on the same eligible rows as every other model. It serves as the no-skill reference for Brier score, log loss, discrimination, calibration and alert cost. At the 0.25 threshold its constant probability normally produces no alerts, but it is distinct from the explicit never-alert policy (Section 9): under cost ratios with lower thresholds, Baseline 0 may alert on every row. It is not the operational benchmark the trained models must beat; it costs almost nothing to implement and anchors every metric.

**Baseline 1: circuit rule of thumb (the heuristic comparison).** "Drivers pit when tire age reaches the typical stint length for that compound at that circuit." To make it comparable on every metric, the rule is turned into a score (laps until the typical stint length) and the score into a probability: the observed pit rate at each score value in the training data. This answers the stakeholder's question and backs the value proposition in Section 1: does the model beat a conventional tire-age heuristic? It reuses the circuit-history table from Section 4 (group H), so it adds little work.

**Baseline 2: empirical two-lap event probability table (the bar to beat).** The target is the cumulative probability of a stop over the next two laps, not a conventional single-period discrete-time hazard, and the name reflects that. For each compound and tire age, the share of eligible training rows where the driver pitted within the next two laps. The rate is the predicted probability, so every metric applies directly. Thin cells at high tire ages are grouped into bands above a cutoff, or blended toward the compound's overall rate, so rare rows do not get noisy, extreme probabilities. This answers the modeler's question: do the extra features (pace drop-off, gaps, SC/VSC, rival stops) add anything beyond tire age and compound? It remains the primary benchmark in the model acceptance criteria (Section 10).

**Point-in-time and fairness rules.**

- All three baselines are rebuilt for every fold from that fold's training seasons only; Baseline 1's typical stint lengths use only races before the race being scored. No baseline ever sees validation or test data.
- Baselines are scored on the same eligible rows, folds and metrics as the models.

**Deterministic, training-only fallbacks.** Every candidate must produce a prediction for every eligible observation, so all candidates are evaluated on the same rows. Fallbacks are fixed in advance and computed from the fold's training data only:

| Situation | Fallback |
|---|---|
| Missing compound | Baseline 2 and Baseline 1 use the Baseline 0 rate for that fold. |
| Missing tire age | Baseline 2 uses the compound's overall rate; Baseline 1 uses the Baseline 0 rate. |
| Unseen or thin compound × tire-age cell | The banded or compound-level rate (as in Baseline 2's definition). |
| No circuit history for this circuit (new circuits) | The typical stint length for the compound across all earlier races at all circuits. |
| No earlier races at all (the earliest races in the dataset) | Circuit-history features are missing with a "was missing" flag; Baseline 1 uses the Baseline 0 rate. |

---

## 8. Models

**Model ladder.** Five candidates in total; no additional algorithms are added for v1. Baseline 0 anchors every metric as the no-skill reference. Above it, four candidates each answer one question: baseline 1 (heuristic), baseline 2 (tire age × compound), regularized logistic two-lap event probability model (do extra features help, in an explainable model?), LightGBM (is there structure logistic regression misses?). A broader algorithm bake-off is deliberately skipped: on tabular data, gradient-boosting variants perform within noise of each other, and comparing many models on the same validation folds increases the chance of picking a winner by luck.

**Logistic regression.**

- **Tire age** enters as a spline (`SplineTransformer`, about 4 knots) on *relative* tire age: tire age divided by the typical stint length for that compound at that circuit (Section 4, group H). The two-lap pit-stop probability bends (near zero early, rising steeply around the typical stint length, flattening after), so a straight line is wrong and bins jump at their edges. The relative scale lets one curve work across circuits.
- **Interactions added by hand:** compound × tire-age spline (compounds wear at different rates) and SC/VSC now × relative tire age (a safety car only triggers stops on worn tires).
- **Regularization:** L2, with strength tuned on the rolling folds. Continuous features are standardized.
- **Missing values:** filled with the last valid value within the same confirmed stint, plus a "was missing" flag (Section 5). Tire attributes are never carried across an unconfirmed stint boundary. When no previous valid value exists, the value is imputed with the fold's training-set median (training data only), and the missingness indicator is kept.

**LightGBM challenger.**

- **Expected advantage, stated before running:** learning interactions without being told, above all SC/VSC × tire age, and gaps × tire-age difference to nearby cars (undercut pressure). If LightGBM wins, the gap is checked by adding the strongest interaction it found to logistic regression.
- **Settings:** a small, fixed tuning grid (number of leaves, minimum rows per leaf, learning rate around 0.05). Minimum rows per leaf is kept fairly high because positives are rare. Missing values are left as-is (LightGBM handles them natively).
- **Early stopping on an inner temporal holdout.** The outer validation season never influences the fitting of the model that predicts it. Within each rolling fold:
  1. The final season of the training window is reserved for early stopping; LightGBM trains on the seasons before it.
  2. The optimal number of boosting iterations (`best_iteration_`) is recorded.
  3. LightGBM is refit on the entire training window with that fixed number of iterations and early stopping disabled.
  4. Out-of-fold predictions are generated on the untouched outer validation season.

  Example: fold 3 trains on 2018–2021 with 2022 for early stopping, refits on 2018–2022, and is evaluated on 2023. The final model uses 2025 for early stopping, refits on 2018–2025, and is evaluated on the untouched 2026 test season. The outer validation folds are still used for hyperparameter and model selection. This keeps temporal integrity, uses all available training data, supports more reliable calibration, and makes the comparison with logistic regression fairer.
- **No monotonic constraint on tire age,** because the two-lap pit-stop probability may flatten or dip on very long stints.

**Class imbalance.** Roughly 7% of rows are positive (preliminary; confirmed in EDA). No resampling or class weights are used: they distort predicted probabilities, and the decision threshold (Section 1) already handles the asymmetric costs.

**Calibration (temporally validated).** Fitting a calibrator on pooled out-of-fold predictions and evaluating it on the same predictions would overstate calibration quality, so:

- Out-of-fold predictions are generated with the rolling-origin folds (Section 6).
- For validation-fold comparisons, the calibrator (isotonic or Platt) is fit on predictions from earlier validation folds and evaluated on the next fold. The first validation fold is left uncalibrated, since no earlier out-of-fold predictions exist.
- Calibration is kept only if it improves calibration on these temporally held-out folds. Logistic regression without class weights is usually well calibrated; boosted trees often are not.
- After model selection, the chosen calibration method is refit on all eligible pre-test out-of-fold predictions, frozen, and applied unchanged to the final 2026 test predictions. Calibration data never includes the test season.

**Modeling scope.** The objective is not to extract every increment of predictive performance. It is to establish whether additional race context adds meaningful predictive value beyond the baselines, and whether LightGBM's extra complexity is justified relative to logistic regression. Model complexity must be earned through measurable improvement, not introduced for its own sake.

**Champion rule.** If LightGBM does not clear the acceptance bar over logistic regression (Section 10), logistic regression stays champion because it is simpler to explain.

---

## 9. Metrics

**Primary metric.** Mean cost-weighted classification error at the prespecified alert threshold of 0.25:

```
Mean alert cost = (FP + 3 × FN) / N
```

This directly reflects the asymmetric error economics established in Section 1. Costs are expressed in hypothetical relative units, not race-time losses. All candidates are evaluated on the same eligible prediction opportunities.

**Never-alert benchmark.** The never-alert policy is an explicit reference policy that never issues an alert. Its mean alert cost is the missed-alert cost multiplier × the evaluation-set positive-class prevalence: 3 × prevalence at the primary 3:1 ratio, or 0.21 relative cost units at the preliminary 7% estimate. A model must beat this policy to show positive operational value under the assumed cost framework. It is distinct from Baseline 0: at 0.25, Baseline 0's constant probability normally produces no alerts and matches the never-alert policy, but under cost ratios with lower thresholds Baseline 0 may alert on every row, so both are reported separately in the sensitivity analysis.

The primary metric evaluates individual driver-lap decisions. Because overlapping windows may generate multiple alerts or misses associated with the same pit stop, stop-level and alert-burden metrics are reported separately.

**Secondary metrics.**

| Metric | Purpose |
|---|---|
| Stop-level recall | Percentage of qualifying stops receiving at least one alert during the preceding two eligible prediction laps. |
| Two-lap warning rate | Percentage of qualifying stops alerted two laps before pit entry. |
| Warning lead time | Distribution of the earliest successful warning, measured in laps and, where available, seconds. |
| Alert burden | Alerts split into three operational categories (below), plus total distinct alert episodes per race as a measure of personnel attention and alert fatigue. Consecutive alerts for the same driver are grouped into episodes. |
| Average precision (PR-AUC summary) | Discrimination under class imbalance, with evaluation-set prevalence as the theoretical no-skill reference. |
| ROC-AUC | Overall discrimination across classification thresholds. |
| Log loss | Probability accuracy with a strong penalty for confident incorrect predictions. Reported raw and as a skill score relative to Baseline 0. |
| Brier score | Mean squared error of predicted probabilities. Reported raw and as a skill score relative to Baseline 0. |
| Calibration curves | Agreement between predicted probabilities and observed event frequencies, particularly around the operational threshold. |

**Alert categories (operational reporting only).** The binary target and primary cost metric are unchanged: an alert with no qualifying stop in its two-lap window is still a false positive. For reporting, alerts are classified as:

- **On-time:** a qualifying stop occurs within the next two laps.
- **Early:** a qualifying stop occurs three or four laps after the prediction. Potentially useful, but not counted as a successful prediction.
- **Unmatched:** no qualifying stop occurs within the next four laps.

Unmatched alerts are reported separately from early alerts.

**Skill scores.** Brier score and log loss are also reported relative to Baseline 0:

```
Skill score = 1 − Model loss / Baseline 0 loss
```

Positive values indicate improvement, zero indicates equivalent performance, and negative values indicate deterioration.

Stop-level recall is reported both across all qualifying stops and across stops with at least one eligible prediction opportunity. This distinguishes model performance from operational coverage.

**Sensitivity analysis.** Evaluate alert cost under missed-alert to false-alarm ratios of 1:1, 2:1, 3:1, 5:1 and 10:1, using the corresponding cost-based threshold for each scenario. Report the resulting trade-off between stop detection and alert burden, together with the never-alert cost at each ratio. The primary 3:1 assumption remains fixed for model selection.

**Uncertainty.** Construct 95% confidence intervals using 2,000 race-level bootstrap replicates. Sample complete races with replacement, preserving within-race driver dependencies and overlapping label windows. Comparisons between models use paired bootstrap samples so that every candidate is evaluated on the same resampled races. Validation-fold comparisons preserve season membership through stratified race-level resampling.

**Reporting slices.** Two prespecified, confirmatory slice dimensions:

- Green flag versus SC/VSC at prediction time.
- Regulation era.

All other slices are exploratory diagnostics:

- Current tire compound.
- Individual season.
- Front, midfield and back of the field, determined by position at prediction time.
- Tire age relative to historical stint length.
- Familiar circuits versus circuits without historical data.
- Lapped versus unlapped drivers.
- Early versus established stints.
- Missing versus complete feature information.

Each slice includes observation counts, unique qualifying stop counts, event prevalence and uncertainty. Formal statistical significance claims are made only for the two confirmatory dimensions; exploratory and small slices are reported descriptively.

---

## 10. Acceptance bar

**Predictive value.** A trained model must demonstrate at least a **10% relative reduction** in mean alert cost compared with Baseline 2 (compound × tire age) at the prespecified 0.25 alert threshold:

```
Relative cost reduction = (Cost_baseline − Cost_model) / Cost_baseline
```

The paired race-level bootstrap 95% confidence interval for the relative improvement must exclude zero. This combines a practical significance requirement with an uncertainty requirement.

In addition, a trained model must outperform the never-alert policy (Section 9) on mean alert cost.

The operational guardrails below (green-flag cost, stop-level recall and calibration near the threshold) also apply to any trained model replacing Baseline 2, measured against Baseline 2, so no model can win overall by excelling only on easy SC/VSC laps.

**Champion/challenger rule.** Logistic regression becomes or remains champion only if it independently clears the baseline acceptance criteria above. LightGBM becomes champion over regularized logistic regression only if:

- LightGBM independently clears the acceptance bar against Baseline 2.
- Mean alert cost is at least 5% lower than logistic regression.
- The paired race-level bootstrap 95% confidence interval for the improvement over logistic regression excludes zero.
- Green-flag mean alert cost is no more than 5% worse than logistic regression.
- Overall stop-level recall is no more than 5 percentage points below logistic regression.
- Absolute calibration error between mean predicted probability and observed event frequency in the prespecified probability band surrounding the 0.25 threshold (0.15–0.35) does not exceed 5 percentage points, provided the band has sufficient observations and unique events, defined as at least 300 rows and 30 unique qualifying stops in the 0.15–0.35 band.

Calibration support, alert burden and slice-level uncertainty will be reported explicitly. Insufficient evidence to assess an operational guardrail is treated as uncertainty, not as a successful pass.

The simpler model remains champion when the improvement is insufficient or uncertain. If neither trained model clears the baseline acceptance bar, Baseline 2 remains the operational reference.

**Selection and final test.** Model selection is performed exclusively on temporally valid rolling-origin validation predictions. The selected champion, calibration procedure, thresholds and acceptance criteria are frozen before the 2026 test.

The 2026 test evaluates whether the selected champion generalizes to a new regulation era. It does not provide another opportunity to select a model, adjust thresholds or tune features. Each 2026 comparison is labeled with one statistical outcome:

| Outcome | Evidence |
|---|---|
| Confirmed improvement | The practical improvement margin is met, the confidence interval excludes zero in the model's favor, and operational guardrails pass. |
| Inconclusive | Insufficient evidence to establish meaningful improvement or deterioration. |
| Confirmed deterioration | The confidence interval establishes worse performance relative to the comparison model. |

A negative point estimate does not by itself establish deterioration if the confidence interval includes zero.

**Statistical conclusions vs. engineering decisions.**

- Confirmed historical improvement establishes eligibility for prospective validation, not readiness to advise actual Formula 1 teams.
- Live data availability, latency, reliability and train/serve consistency must be demonstrated separately.
- Inconclusive results do not automatically prevent shadow deployment. A negative point estimate may justify additional investigation before shadow deployment even when statistical deterioration has not been established.
- The production pipeline and prediction ledger are completed regardless of which model wins.

A single test season of limited size (the number of eligible races is established in EDA) makes an inconclusive outcome plausible even for a real improvement. 2027 prospective evaluation then supplies additional evidence.

**Publication policy.** All candidate results are published regardless of outcome. If LightGBM loses, logistic regression remains champion and the report examines whether additional complexity improved discrimination, calibration, lead time or particular race-condition slices without producing sufficient overall operational value.

If neither trained model beats the empirical baseline, the report presents the negative result, investigates the limits of the available features and identifies the next hypothesis to test.

The acceptance thresholds are deliberately chosen engineering criteria rather than established industry standards.

**Acceptance criteria frozen on:** [Date and git commit/tag, recorded before accessing test results.]

---

## 11. Deferred items (out of v1)

| Deferred item | Rationale |
|---|---|
| High-frequency telemetry | Adds ingestion, synchronization and feature-engineering complexity. Establish the value of lap-level information first. |
| Wet-weather strategy | Tire transitions and weather uncertainty introduce a substantially different prediction problem. |
| Post-red-flag strategy | Free tire changes and restarted races require additional state reconstruction. |
| Sprint races and special tire regulations | Different strategic incentives require separate modeling or explicit regulatory features. |
| Multiple prediction horizons | Longer-horizon stint planning and shorter-horizon reactive alerts are deferred until the two-lap target is validated. |
| Discrete-time survival and competing-risk models | May provide a more coherent distribution of time until the next stop, but direct binary classification is sufficient for the initial operational target. A v2 hazard model could estimate conditional per-lap probabilities and derive cumulative event probabilities across multiple prediction horizons. |
| Team-specific competitor prioritization | Requires an observing-driver context and dynamic identification of strategically relevant rivals. |
| Context-dependent alert costs and alert suppression | True costs vary with gaps, race conditions and competitor relevance. V1 uses a transparent fixed-cost approximation. |
| Strategy optimization and race simulation | Predicting a competitor's action does not establish the optimal response or its counterfactual race outcome. |
| Live deployment and prospective monitoring | Historical point-in-time backtesting must be validated before operational live predictions are relied upon. Prospective predictions will subsequently be recorded and evaluated during the 2027 season. |

**Most consequential omission.** Team-specific strategic context and decision optimization represent the largest limitation to operational usefulness. Although the model estimates the probability that a competitor will pit, it does not estimate the consequences of responding to that stop or determine whether covering, undercutting or staying out is optimal.

High-frequency telemetry and additional publicly available strategic signals are plausible sources of incremental predictive performance, but their value cannot be established without testing them.

The final report will distinguish predictive performance, hypothetical alert economics and actual race strategy value. No claim of improved race results, time saved or causal strategic benefit will be made without an appropriate simulation or prospective evaluation framework.

---

## 12. Engineering and deployment scope

**Environment and data handling.**

- Python virtual environment per machine (not synced through Google Drive), with pinned dependency versions.
- The FastF1 cache lives outside the synced project folder and is git-ignored. Raw timing data is never committed or published; only code, methods and aggregate results are public.
- F1TV credentials stay on the local machine. Ingestion runs locally; nothing in CI or the cloud needs them.
- Before the ingestion and cloud storage architecture is committed to, the relevant data access terms are checked to confirm that private storage and the intended use are permitted.

**Ingestion.**

- Incremental and idempotent: one pull per (season, round, session) into partitioned Parquet. Re-running a pull never duplicates rows: identical content (same hash) creates nothing new, while changed content (e.g. a FastF1 correction) is written as a new snapshot and earlier snapshots are retained, never overwritten.
- Underlying timestamped source messages are preserved alongside FastF1's reconstructed tables wherever they are accessible, so reconstructed attributes can be audited (Section 4).
- A source manifest records, for every snapshot, season, round, session, ingestion time, FastF1 version, row counts and a content hash.
- Each experiment records the exact data version it used (the set of snapshot IDs, captured as one manifest version). Snapshots associated with published results are frozen and kept private. No dedicated data versioning platform is used in v1; snapshots plus the manifest are sufficient.

**Transformation (dbt).**

- Local DuckDB target for development, CI and the v1 deliverable.
- **Stretch deliverable:** a cloud warehouse target (Databricks Free Edition preferred, BigQuery as fallback), undertaken only after the local DuckDB and dbt pipeline works reliably, using the same dbt project with portable SQL. Cloud storage stays private. v1 completion does not depend on it.
- Staging models for laps, stints, pit events, track status, race control messages and weather.
- Seeds for the normalized compound mapping (including 2018's old compound names) and team lineages.
- Models for race and row eligibility (Sections 3 and 5), labels (Section 2), circuit history computed as of each race (Section 4), and the point-in-time feature mart. The 2026 test season sits in a separate model read only by the final evaluation script.
- dbt tests for keys, nulls, accepted values and relationships, plus custom tests for the leakage rules in Section 4.

**Training, tracking and registry (MLflow).**

- Every run logs parameters, per-fold metrics, the git commit and the data manifest version.
- The champion model and its frozen calibrator are registered together, with champion and challenger aliases.
- The 2026 test run is logged once (Section 6).

**Testing and CI.**

- pytest unit tests for labels, eligibility rules and feature functions, including the truncation (prefix-invariance) test on synthetic fixtures.
- GitHub Actions on every push: linting, pytest, and a dbt build on synthetic DuckDB fixtures. No live data and no credentials in CI.

**Packaging.** A Docker image runs the pipeline (ingest from the local cache → dbt → train → evaluate) with a single command.

**Prediction ledger.** An append-only table, never updated in place, with one row per prediction: prediction ID, race, driver, lap, crossing timestamp, model version, calibrator version, feature-snapshot hash, predicted probability, threshold and alert flag, plus creation time. Outcomes are joined later from a separate table. In v1 the schema exists and at least one historical race is replayed through it, so the 2027 live version starts from a tested structure.

**Reproducibility.** Every reported number traces to a git commit, a data manifest version (and its frozen snapshots) and an MLflow run. Random seeds are fixed.

**Definition of done for v1.** The local end-to-end pipeline is the core v1 engineering deliverable.

1. The full pipeline rebuilds from the frozen local snapshots with one command.
2. CI is green, and all dbt tests (including leakage tests) pass.
3. MLflow holds runs for all five candidates across all folds.
4. Acceptance criteria are frozen and git-tagged; the champion and calibrator are registered.
5. The 2026 test has been run once and logged.
6. The prediction ledger schema exists and a historical race has been replayed into it.
7. The README case study and the carlossanta.com write-up are published.

Cloud warehouse migration is a stretch deliverable and is not required for v1 to be complete.

**Not in v1:** a real-time serving API, a workflow scheduler (e.g. Airflow or Dagster) and monitoring dashboards. These arrive with the 2027 live version.
