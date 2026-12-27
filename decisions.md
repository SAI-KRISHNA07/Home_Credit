# Decisions Log

Tracks every structural, methodological, data-handling, and tooling decision made in this project, from initial setup onward. Each entry records **what**, **why**, **how**, **evidence/impact**, and **status**.

> **Convention:** Append new decisions with the next `D-XX` ID. Never silently overwrite a prior decision — mark it `Superseded by D-YY` and explain the change.

---

## Summary Index

| ID | Date | Step | Decision (short) | Status |
|---|---|---|---|---|
| D-01 | 2026-11-18 | Setup | Descriptive SQL (DuckDB) + pandas only; no predictive modeling | Active (locked) |
| D-02 | 2026-11-18 | Setup | Restrict scope to 4 tables | Active (locked) |
| D-03 | 2026-11-19 | 1.1 | Generate `home_credit.duckdb` via `sql/00_load.sql` + `run_00_load.py` | Active |
| D-04 | 2026-12-21 | 1.2 | Add `run_01_profile.py` runner and archive output in `logs/profile_output.txt` | Active |
| D-05 | 2026-12-21 | 1.2 | Fix SQL splitter to ignore semicolons inside `--` comments | Active |
| D-06 | 2026-12-21 | 1.2 | Verify column names via `DESCRIBE` before writing profiling SQL | Active (locked) |
| D-07 | 2026-12-21 | 1.2 | Profile `CODE_GENDER` solely for junk-value transparency; exclude from recommendations | Active (locked) |
| D-08 | 2026-12-21 | 1.2 | Investigate child-table overlap and duplicate keys before defining metrics | Active |
| D-09 | 2026-12-21 | 1.2 | Defer `metric_definitions.md` locking until profiling findings are reviewed | Superseded by D-14 |
| D-10 | 2026-12-22 | 1.2 / 1.5 | Verify and codify study-population-outward coverage counting rule for `bureau` | Active (locked) |
| D-11 | 2026-12-22 | 1.2 check | Record `TARGET` rates by bureau presence and `EXISTS` coverage for `previous_application` and `installments_payments` (no interpretation yet) | Active |
| D-12 | 2026-12-22 | 1.2 diag | Complete mutually-exclusive diagnostic of `installments_payments` duplicates and NULL payments; pause before Day 2 until user writes `docs/metric_definitions.md` | Active (paused at gate) |
| D-13 | 2026-12-22 | 1.2 review | Fix `Q3.2` (NULLs = unknown), `Q3.3` (add default rates), and `Q5.5` (collapse to versioned installment level) in `sql/01_profile.sql`; re-run profile | Active |
| D-14 | 2026-12-22 | 1.4 | Draft `docs/metric_definitions.md` from user's rules and verified profiling counts (pending final lock review) | Active (draft) |
| D-15 | 2026-12-22 | 1.4 diag | Prove multi-version installment pairs split `AMT_INSTALMENT` while repeating `AMT_PAYMENT` (`89,593 / 89,594`); flag unit-of-analysis revision before locking | Active (awaiting user decision) |
| D-16 | 2026-12-22 | 1.4 / 1.5 | Apply 3 definition fixes, switch §5 to version-aware `(SK_ID_PREV, NUM_INSTALMENT_NUMBER)` collapse, update `trap_register.md`, and validate in DuckDB | Active |
| D-17 | 2026-12-22 | 1.2 / 1.4 sync | Update `Q5.5` in `sql/01_profile.sql` to the `D-16` version-aware collapse and re-run `run_01_profile.py` | Active |
| D-18 | 2026-12-22 | 1.3–1.5 close | Add 3 caveats, sign off & lock `docs/metric_definitions.md`, write `docs/data_dictionary.md`, update `docs/trap_register.md` (Day 1 complete) | Active (locked) |
| D-19 | 2026-12-22 | 1.5 / 2.1 | Verify NULL-payment default rate (`18.14%`), verify `version = 0` & `XNA`/`365243` overlap, clean docs, write & run `sql/02_applicant_base.sql` (22/22 assertions PASS) + `no_installment_history × NAME_CONTRACT_TYPE` check | Superseded by D-20 |
| D-20 | 2026-12-22 | 2.1 v2 | Materialize `installments_collapsed` once, assert `SK_ID_PREV`→1 applicant, add 200-applicant raw-CSV pandas check (26/26 PASS), refine `data_dictionary.md` (`version=0`), run Checks C/B-decomp/E | Superseded by D-21 |
| D-21 | 2026-12-22 | 2.1 review | Fix `red_flag_status` (`complete_history_no_flag` vs. `incomplete_history_no_flag`) & header comment, document §7 exploratory definitions, run `prev × inst` cross-tab + `refusal_share` split-half & denominator checks (27/27 PASS) | Active |
| D-22 | 2026-12-22 | 2.1 audit | Check `100pct_refused × inst_history_status`, record memo framing caveats (split-half ≠ cut-point validation; don't blend `incomplete_history_no_flag`), and audit the `200`-applicant pandas check sample composition & gaps | Active |
| D-23 | 2026-12-22 | Day 3 (Q1–Q3) | Write & run `sql/06_analysis_q1_q4.sql` (Q1–Q3, 14 queries) + `run_06_analysis_q1_q4.py`; record `100pct_refused` reliability footnote, "new to Home Credit" wording, and Q4 pandas-float prerequisite | Active |
| D-24 | 2026-12-22 | Day 2.4 / 3 | Upgrade Q1–Q3 precision cols (`lift_vs_overall`, `ci95_halfwidth_pp`, `few_defaults`), split Sens. 2 into 5 buckets (`96,171` partial-NULL), add `Q1.6`, pass 9,044-installment pandas float/edge-case check, materialize `installments_agg` (7/7 PASS); pause before Q4 | Active |
| D-25 | 2026-12-22 | Day 3 (Q4 draft) | Add pre-run predictions (P1–P6) and `Q4.1`–`Q4.8` to `sql/06_analysis_q1_q4.sql` in Q1–Q3 style (not executed yet — user reviews predictions first) | Superseded by D-26 |
| D-26 | 2026-12-22 | Day 3 / 4.1 | Check `day_flag × amt_flag` coincidence, settle age policy (description-only), harden & run all 26 Q1–Q4 queries (predictions scored honestly), and pass **35/35** raw-CSV pandas reconciliation for Q1–Q3 | Active |
| D-27 | 2026-12-22 | Day 4–5 | Apply `P5_new`/`P8` scoring corrections, pre-register `P9` & run `Q4.11`/`Q4.12` (28/28 PASS), build 5 CI charts (`docs/charts/`), `notebooks/analysis.ipynb`, one-page `docs/memo.md`, `README.md`, and `run_all.sh` | Active |
| D-28 | 2026-12-22 | Day 4.1 close | Merge Q4 reconciliation into `run_07_reconcile_q1_q4.py` (removing `q1_q3`); pass **69/69** full-population Q1–Q4 headline cells + **200×20** `05_installments_agg.sql` window check from raw CSVs; wire into `run_all.sh` & update docs | Active |
| D-29 | 2026-12-22 | Day 4 QA | Fix all 5 charts (purple label separation, `"% of all defaults"`, blue color bug, appendix Chart 4, unified Chart 5 bands), test age-within-history (`20–29` still lowest!), add `metric_definitions.md` §7.5 (exploratory Tier 1/2), update `docs/memo.md` & `README.md` | Active |
| D-30 | 2026-12-22 | Day 4/5 audit | Recompute Tier 1 as faithful union incl. 3 red flags (`13,316` / `80,219` queue, `+12.81 pp` over random), verify `1–6` `+7.2132 pp` rounding, run full-queue split-half check, audit `run_07` via `Select-String`, tighten `docs/memo.md` to true 1 page (rec-first, Charts 1 & 3), sync `README.md` & Chart 1 label | Active |
| D-31 | 2026-12-23 | Day 5 polish | Add `files reviewed per default` (`Tier 1: 6.5` vs `Random: 12.4`), pivot memo to **Tier 1 pilot first** (Tier 2 monitoring/expansion), name pre-disbursement manual verification step, add no-treatment-effect & shared-author caveats, plot Tier 1 union + Combined queue diamonds on Chart 1 | Active |
| D-32 | 2026-12-23 | Day 5 polish | Remove `"because"` causal wording in Finding 2, cut Finding 3 to 2 sentences (detail in README), add break-even inequality (`cost × 6.5 < share prevented × avg loss`) and note `6.5 = 1 ÷ 15.47%` | Active |

---

## Detailed Decisions

### D-01 — Descriptive SQL (DuckDB) + pandas only; no predictive modeling
- **Date:** 2026-11-18
- **Step:** Planning (`01_Project_Master_Brief.md` §1.3, `AGENTS.md`)
- **What:** Build a descriptive portfolio-health analysis using DuckDB SQL for extraction/aggregation and pandas for reconciliation/charts. Do not build predictive models (e.g., XGBoost/AUC).
- **Why:** The target role tests descriptive-to-prescriptive retail-finance analytics (SQL, metric definitions, auditability, stakeholder memo), not ML modeling.
- **How:** Enforce via `AGENTS.md` hard rules; keep all SQL queries in numbered files under `sql/` and cross-check headline metrics in `notebooks/analysis.ipynb`.
- **Alternatives considered:** Predictive model with AUC (rejected: wrong evidence for the target role and high time cost).
- **Status:** Active (locked).

### D-02 — Restrict scope to four tables
- **Date:** 2026-11-18
- **Step:** Planning (`01_Project_Master_Brief.md` §4.1, `AGENTS.md`)
- **What:** Load and analyze only `application_train`, `bureau`, `previous_application`, and `installments_payments`. Exclude `bureau_balance` (~27M rows), `credit_card_balance`, and `POS_CASH_balance`.
- **Why:** Protects the ~5-day timeline while still forcing multi-table joins, missing-file handling, and delinquency aggregation.
- **How:** Enforced in `sql/00_load.sql` and `run_00_load.py`.
- **Status:** Active (locked).

### D-03 — Reproducible DuckDB load with baseline reconciliation log
- **Date:** 2026-11-19
- **Step:** 1.1 (`sql/00_load.sql`, `run_00_load.py`)
- **What:** Load raw CSVs from `data/` into a generated local `home_credit.duckdb` using `CREATE OR REPLACE TABLE ... read_csv_auto(...)`, then immediately check row counts, natural-key uniqueness, and distinct `SK_ID_CURR` counts.
- **Why:** Establishes the immutable `application_train` baseline (`307,511` rows) so every later join assertion has a recorded reference.
- **How:** `python run_00_load.py` builds `home_credit.duckdb` and appends results to `logs/reconciliation_log.md`. Raw CSVs are gitignored via `data/.gitignore`.
- **Evidence/Impact:** Confirmed `application_train` = 307,511 (0 dup `SK_ID_CURR`), `bureau` = 1,716,428, `previous_application` = 1,670,214, and flagged `installments_payments` = 13,605,401 with 730,634 duplicate `(SK_ID_PREV, NUM_INSTALMENT_NUMBER)` key groups.
- **Status:** Active.

### D-04 — Add `run_01_profile.py` and persist full profiling output
- **Date:** 2026-12-21
- **Step:** 1.2 (`sql/01_profile.sql`, `run_01_profile.py`, `logs/profile_output.txt`)
- **What:** Mirror the `run_00_load.py` pattern by adding `run_01_profile.py`, which runs `sql/01_profile.sql` read-only against `home_credit.duckdb`, prints all results, and writes the full output to `logs/profile_output.txt`.
- **Why:** Keeps profiling repeatable for `run_all.sh` later, guarantees read-only access to the baseline database, and creates an auditable record of exact counts used in documentation.
- **How:** Connects with `duckdb.connect(..., read_only=True)`, splits numbered queries (`Q1.1`–`Q5.6`, 23 queries total), and saves timestamped output to `logs/profile_output.txt` plus a summary table in `logs/reconciliation_log.md`.
- **Status:** Active.

### D-05 — Ignore semicolons inside SQL line comments when splitting statements
- **Date:** 2026-12-21
- **Step:** 1.2 (`run_01_profile.py`)
- **What:** Replace naive `sql_text.split(";")` with a line-based splitter that checks only the non-comment portion (`line.split("--", 1)[0].rstrip()`) for a trailing `;`.
- **Why:** The first run of `run_01_profile.py` threw `_duckdb.ParserException: syntax error at or near "definitions"` because a header comment contained a semicolon.
- **How:** Updated `split_queries()` in `run_01_profile.py` and re-ran cleanly (all 23 queries exited with code 0).
- **Status:** Active.

### D-06 — Verify exact table schemas via `DESCRIBE` before writing profiling SQL
- **Date:** 2026-12-21
- **Step:** 1.2
- **What:** Executed `DESCRIBE <table>` on all four tables in `home_credit.duckdb` before authoring `sql/01_profile.sql`.
- **Why:** Hard rule in `AGENTS.md`: never fabricate column names from memory.
- **How:** Verified every referenced column name and data type directly against DuckDB metadata. Note: Python inside the sandbox did not see user site-packages (`AppData\Roaming\Python\Python311\site-packages`), so DuckDB execution ran outside the sandbox while file inspection/editing stayed local.
- **Status:** Active (locked).

### D-07 — Profile `CODE_GENDER` only for data-quality transparency
- **Date:** 2026-12-21
- **Step:** 1.2 (`sql/01_profile.sql` Q2.1, Q2.6)
- **What:** Included `CODE_GENDER` in NULL and categorical distribution checks solely to inspect for junk categories (`XNA` found: 4 rows). Did not compute default rates by gender and will exclude it from all recommendations.
- **Why:** Complies with `AGENTS.md` and `01_Project_Master_Brief.md` §5 ("no protected attributes in any recommendation").
- **How:** Documented as a profiling-only check with an explicit inline comment in `sql/01_profile.sql`.
- **Status:** Active (locked).

### D-08 — Expand profiling beyond basic counts to diagnose traps early
- **Date:** 2026-12-21
- **Step:** 1.2 (`sql/01_profile.sql`)
- **What:** Added targeted diagnostic queries beyond the minimum checklist:
  - `Q1.2`: `application_train` vs. child-table overlap (separating "no history" from `application_test` child-only IDs).
  - `Q2.3`–`Q2.4`: `DAYS_EMPLOYED = 365243` bucket default rate and `NAME_INCOME_TYPE` breakdown.
  - `Q2.5`: Top-10 `AMT_INCOME_TOTAL` outlier check.
  - `Q3.2`–`Q3.3`: Side-by-side comparison of the three `bureau` overdue columns (`CREDIT_DAY_OVERDUE`, `AMT_CREDIT_SUM_OVERDUE`, `AMT_CREDIT_MAX_OVERDUE`).
  - `Q4.2`: `365243` placeholder scan across all `previous_application` date fields.
  - `Q5.2`–`Q5.5`: Structural diagnosis of the 730,634 duplicate `(SK_ID_PREV, NUM_INSTALMENT_NUMBER)` groups, sample rows, and unpaid/zero/underpaid counts.
  - `Q5.6`: Rows-per-applicant fan-out distribution in child tables restricted to `application_train`.
- **Why:** Each diagnostic directly informs one of the required Day 1 definitions (`docs/metric_definitions.md`) and trap-register entries (`docs/trap_register.md`) with evidence instead of assumptions.
- **Evidence/Impact (key findings from `logs/profile_output.txt`):**
  - **Baseline default rate:** 24,825 / 307,511 = **8.0729%** (0 NULLs).
  - **Missing child records (must NOT become 0):** 44,020 train applicants (14.3%) have no `bureau` file; 16,454 (5.4%) have no `previous_application`; 15,868 (5.2%) have no `installments_payments`. Child tables also contain 42,320 / 47,800 / 47,944 non-train `SK_ID_CURR`s (from `application_test`).
  - **`DAYS_EMPLOYED = 365243`:** 55,374 rows (18.01%), **5.40%** default rate (2,990 defaults) vs. **8.66%** (21,834 / 252,135) for normal negative rows; 2 rows have `0` (1 default = 50.00%, tiny-sample noise). All 55,374 placeholder rows are `Pensioner` (55,352) or `Unemployed` (22). `ORGANIZATION_TYPE = 'XNA'` also has exactly 55,374 rows (to be checked for 1:1 overlap in Day 2).
  - **Income outlier:** max `AMT_INCOME_TOTAL` = 117,000,000 (`SK_ID_CURR = 114967`, `Working`, `Laborers`, `TARGET = 1`) vs. median 147,150 and p99 472,500.
  - **Bureau overdue definition sensitivity:** Among 263,491 train applicants with a bureau file, `CREDIT_DAY_OVERDUE > 0` flags **3,397** (1.29%), `AMT_CREDIT_SUM_OVERDUE > 0` flags **3,334** (1.27%), while `AMT_CREDIT_MAX_OVERDUE > 0` flags **70,440** (26.73%) despite 65.51% record-level NULLs.
  - **`previous_application` placeholders & junk codes:** `365243` appears in `DAYS_FIRST_DRAWING` (934,444), `DAYS_TERMINATION` (225,913), `DAYS_LAST_DUE` (211,221), `DAYS_LAST_DUE_1ST_VERSION` (93,864), and `DAYS_FIRST_DUE` (40,645); `XAP`/`XNA` appear in `CODE_REJECT_REASON`, `NAME_CLIENT_TYPE`, `NAME_CONTRACT_TYPE`.
  - **`installments_payments` duplicate keys:** 730,634 groups (1,474,041 rows; max 12 rows/key). **640,503 groups (87.7%)** sum `AMT_PAYMENT` to `MAX(AMT_INSTALMENT)` within 0.01 (split/partial payments); **89,897** differ in `NUM_INSTALMENT_VERSION`; **303** differ in `DAYS_INSTALMENT`. Also **2,905** rows have NULL `DAYS_ENTRY_PAYMENT` & `AMT_PAYMENT`, **290** have `AMT_INSTALMENT = 0`, and **1,440** have `AMT_PAYMENT = 0`.
  - **Fan-out magnitude (rows per train applicant):** `bureau` median 4 / p95 14 / max 116; `previous_application` median 4 / p95 13 / max 73; `installments_payments` median 25 / p95 130 / max 372.
- **Status:** Active.

### D-09 — Decisions required before locking `docs/metric_definitions.md` (open)
- **Date:** 2026-12-21
- **Step:** Pending Steps 1.3–1.5 (`docs/data_dictionary.md`, `docs/metric_definitions.md`, `docs/trap_register.md`)
- **What:** Before writing `sql/02_applicant_base.sql` through `sql/06_analysis_q1_q4.sql`, lock explicit definitions for:
  1. **Bureau "overdue account" field:** `CREDIT_DAY_OVERDUE > 0` (current, 0% NULL, 3,397 train applicants) vs. `AMT_CREDIT_MAX_OVERDUE > 0` (historical, 65.51% NULL, 70,440 train applicants) vs. tracking both separately.
  2. **Installments split-payment handling:** Collapse `(SK_ID_PREV, NUM_INSTALMENT_NUMBER)` (or versioned key) to installment level first vs. compute DPD on raw payment rows, plus how to treat the 2,905 unpaid NULL rows and 290 zero-amount installments.
  3. **Recent-N window for Q4:** Choose N (e.g., last 6 or 12 installments by due date) and justify.
  4. **Age and income bands:** Fixed cut-offs vs. quantiles (note extreme 117M income outlier makes equal-width bins unusable).
  5. **Junk/rare category treatment:** How to handle `DAYS_EMPLOYED = 365243` (playbook says set to NULL + flag), `NAME_FAMILY_STATUS = 'Unknown'` (n=2), `ORGANIZATION_TYPE = 'XNA'`, and small income types (n=5–22).
- **Why:** Ground rule from `02_Step_by_Step_Playbook.md` ("Define before you analyse") and `AGENTS.md` ("Never change a definition without asking").
- **How:** Confirm choices with the user, then populate `docs/data_dictionary.md`, `docs/metric_definitions.md`, and `docs/trap_register.md`.
- **Status:** Open (awaiting next step).

### D-10 — Codify study-population-outward coverage counting rule (`bureau`)
- **Date:** 2026-12-22
- **Step:** 1.2 verification / start of 1.5 (`logs/reconciliation_log.md`, `AGENTS.md`, `docs/trap_register.md`)
- **What:** Independently verified bureau coverage from `application_train` using `EXISTS` / `NOT EXISTS` (`263,491` with, `44,020` without; total `307,511`) and non-train bureau IDs (`42,320`; `263,491 + 42,320 = 305,811`), added the coverage-counting hard rule and `44,020` note to `AGENTS.md`, appended the 2026-12-22 correction entry to `logs/reconciliation_log.md`, and opened `docs/trap_register.md` with the "Counting coverage against the wrong total" entry.
- **Why:** Prevents the naive subtraction error (`307,511 - 305,811 = 1,700`), which confuses full-table distinct counts (including `application_test` applicants) with `application_train` counts. *(No `~1,700` string existed in repo files prior to this update; the note in `logs/reconciliation_log.md` records that transparently.)*
- **How:** Always start coverage and bucket queries from `application_train` (`EXISTS` or aggregate-then-`LEFT JOIN`), then cross-check against the child table's full distinct `SK_ID_CURR` count.
- **Status:** Active (locked).

### D-11 — Record bureau-presence `TARGET` rates and child-table `EXISTS` coverage
- **Date:** 2026-12-22
- **Step:** Pre-definition verification (`logs/reconciliation_log.md`)
- **What:** Recorded (1) `TARGET = 1` counts and rates for `with_bureau` vs. `without_bureau` (`application_train`), and (2) `EXISTS`-based coverage counts and full-table cross-checks for `previous_application` and `installments_payments`. No interpretation written yet.
- **Why:** Establishes baseline raw figures for the "no file" / "no history" buckets ahead of locking `docs/metric_definitions.md` (Steps 1.3–1.5).
- **How:** Read-only DuckDB queries starting from `application_train` using `EXISTS` / `NOT EXISTS`, cross-checked against `COUNT(DISTINCT SK_ID_CURR)` and logged in `logs/reconciliation_log.md`.
- **Evidence/Impact:**
  - `with_bureau`: `263,491` applicants, `20,368` defaults (`7.7301%`).
  - `without_bureau`: `44,020` applicants, `4,457` defaults (`10.1249%`).
  - `previous_application`: `291,057` with / `16,454` without (`47,800` not in train; `291,057 + 47,800 = 338,857`).
  - `installments_payments`: `291,643` with / `15,868` without (`47,944` not in train; `291,643 + 47,944 = 339,587`).
- **Status:** Active.

### D-12 — Complete `installments_payments` duplicate & NULL-payment diagnostic; hold at `metric_definitions.md` gate
- **Date:** 2026-12-22
- **Step:** 1.2 diagnostic -> Gate before Step 1.4 (`docs/metric_definitions.md`)
- **What:** Verified zero exact-duplicate rows across all 7 columns, produced a mutually-exclusive breakdown of all `730,634` duplicate `(SK_ID_PREV, NUM_INSTALMENT_NUMBER)` groups, and isolated the `2,905` NULL-payment rows (`1,075` train applicants).
- **Why:** Supplies exact facts so the user can write `docs/metric_definitions.md` (especially bureau "overdue account" and installment unit of analysis) before any Day 2 SQL proceeds.
- **How:** Read-only DuckDB diagnostic query; results logged in `logs/reconciliation_log.md`. No edits made to `docs/metric_definitions.md` or Day 2 SQL.
- **Evidence/Impact:**
  - `0` exact duplicate rows across all 7 columns (incl. NULLs).
  - `640,737` same-version split/diff-payment groups (`1,293,952` rows; `640,503` sum to `MAX(AMT_INSTALMENT)` within `0.01`).
  - `89,882` different-version groups (`180,059` rows; `0` sum to `MAX(AMT_INSTALMENT)`).
  - `15` groups (`30` rows) contain a NULL payment row (and also differed in version: `89,882 + 15 = 89,897`).
  - `2,905` NULL payment rows (`100%` both date and amount NULL; `1,075` train applicants): `2,876` unique keys, `28` paired with NULL, `1` paired with non-NULL.
  - `143,781` train applicants (`266,814` `SK_ID_PREV`) have at least one duplicate key.
- **Status:** Active (all Day 2+ SQL paused until `docs/metric_definitions.md` is written by the user).

### D-13 — Fix `Q3.2`, `Q3.3`, and `Q5.5` in `sql/01_profile.sql` after review
- **Date:** 2026-12-22
- **Step:** 1.2 code review (`sql/01_profile.sql`, `logs/profile_output.txt`, `logs/reconciliation_log.md`)
- **What:**
  - `Q3.2`: Added `n_null`, `pct_null`, and `pct_gt_zero_non_null` alongside `n_gt_zero`, documenting that `NULL` means unknown (not zero).
  - `Q3.3`: Added `n_defaults` and `default_rate_pct` per `file_status` and per overdue definition (including all-NULL `AMT_CREDIT_MAX_OVERDUE`), so `docs/metric_definitions.md` weighs both volume and association with `TARGET`.
  - `Q5.5`: Replaced row-level `n_underpaid_rows` / `n_overpaid_rows` with a collapse to `(SK_ID_PREV, NUM_INSTALMENT_NUMBER, NUM_INSTALMENT_VERSION)` first, keeping NULL payment rows flagged separately.
- **Why:** Row-level `AMT_PAYMENT < AMT_INSTALMENT` misclassified split-payment rows as underpaid (`1,295,493` rows vs. `2,934` versioned installments); `Q3.3` counts alone hid default-rate differences; `Q3.2` `n_gt_zero` alone hid `AMT_CREDIT_MAX_OVERDUE`'s `65.51%` NULL rate.
- **How:** Edited `sql/01_profile.sql`, re-ran `python run_01_profile.py` (read-only, refreshed `logs/profile_output.txt`), and logged updated numbers in `logs/reconciliation_log.md`. `docs/metric_definitions.md` remains untouched pending user authorship.
- **Status:** Active.

### D-14 — Draft `docs/metric_definitions.md` from user specifications
- **Date:** 2026-12-22
- **Step:** 1.4 (`docs/metric_definitions.md`)
- **What:** Wrote a complete draft of `docs/metric_definitions.md` incorporating every rule specified by the user, reconciled against verified profiling counts (noting `266` versioned zero-amount installments vs. `290` raw rows, `89,897` multi-version pairs, and `79,605` all-NULL `AMT_CREDIT_MAX_OVERDUE` train applicants).
- **Why:** Locks metric definitions *before* Day 2 SQL so definitions cannot drift after seeing segment results.
- **How:** Key drafted choices:
  - Installment unit: `(SK_ID_PREV, NUM_INSTALMENT_NUMBER, NUM_INSTALMENT_VERSION)` with `SUM(AMT_PAYMENT)` and `MAX(DAYS_ENTRY_PAYMENT)`.
  - DPD = `completion_date - due_date` (<= 0 on time, > 0 late).
  - NULL payments (`2,905`): excluded from DPD, counted separately (`n_no_payment_recorded`), never 0.
  - Zero-amount (`266` versioned / `290` raw): excluded from share-late denominator.
  - Short-paid (`2,934` versioned, `total_paid < inst_amt - 0.01`): flagged separately, neither late nor fully paid.
  - Bureau overdue account: `CREDIT_DAY_OVERDUE > 0` primary; `AMT_CREDIT_SUM_OVERDUE > 0` and `AMT_CREDIT_MAX_OVERDUE > 0` (keeping 4th all-NULL `unknown` bucket) as sensitivity checks.
  - Recent-N: `N = 12` eligible installments by `due_date DESC` (explicitly labeled judgment call).
  - Bands: 10-year age bands (`[20,30)` .. `>=60`), income quintiles (handles `117M` outlier).
  - `DAYS_EMPLOYED = 365243` → `NULL` + flag + own segment.
- **Status:** Active (draft — awaiting user review checklist sign-off before Day 2 SQL).

### D-15 — Diagnose multi-version installment double-counting mechanism (`89,593 / 89,594`)
- **Date:** 2026-12-22
- **Step:** 1.4 diagnostic follow-up (`logs/reconciliation_log.md`)
- **What:** Ran the user's version-pair queries plus `paid_old = amt_old + amt_new` verification and 5 sample pairs. Proved that in **89,593 of 89,594** `matches_neither` multi-version pairs (**99.9989%**), the single payment equals the **sum** of both versions' `AMT_INSTALMENT` (`amt_old + amt_new`) while the **same `AMT_PAYMENT` is repeated** on both version rows (`ver_old_is_0 = 0`).
- **Why:** Exposes a double-counting trap in both naive approaches: keeping `NUM_INSTALMENT_VERSION` in the unit double-counts `~89.6k` payments (and falsely flags them overpaid), while blindly summing `AMT_PAYMENT` across versions doubles the cash paid.
- **How:** Logged findings in `logs/reconciliation_log.md`. Kept `docs/metric_definitions.md` unchanged pending explicit user approval (`AGENTS.md`: never change a definition without asking).
- **Evidence/Impact:** Sample `SK_ID_PREV = 1000049` inst 1: `4,834.395 (v1) + 13,165.605 (v2) = 18,000.0`, repeated `AMT_PAYMENT = 18,000.0` on `-326`. Same pattern across `1000081`, `1000109`, `1000117`.
- **Status:** Active (awaiting user decision on revising `docs/metric_definitions.md` §5 unit of analysis).

### D-16 — Update definitions, switch to version-aware collapse, expand `trap_register.md`, and validate
- **Date:** 2026-12-22
- **Step:** 1.4 / 1.5 (`docs/metric_definitions.md`, `docs/trap_register.md`, `logs/reconciliation_log.md`)
- **What:**
  1. Implemented all three definition fixes in `docs/metric_definitions.md`: renamed `file_no_overdue` → `file_not_currently_overdue` (and checked `0, 1, 2–3, 4+` cell counts); checked short-paid applicant default rate (`15.68%` vs. `8.12%`) and revised rule to include short-paid installments in DPD (flagged) plus report sensitivity excluding them; replaced `NTILE(5)` with `QUANTILE_CONT` cut-points (`99k / 135k / 162k / 225k`).
  2. Revised §5 of `docs/metric_definitions.md` to the two-step version-aware collapse on `(SK_ID_PREV, NUM_INSTALMENT_NUMBER)` and added 5 new trap entries to `docs/trap_register.md`.
  3. Validated the collapse rule in DuckDB (`89,863 / 89,882 = 99.9789%` non-NULL multi-version match; `19` 3-version mismatches) and recomputed every special-case count (`n_overpaid`: `179,407` → `17`).
- **Why:** Fixes misleading labels, removes downward delinquency bias from dropping short-paid installments, prevents arbitrary tie-splitting in income quintiles, and eliminates `~89.6k` double-counted installment payments.
- **How:** Read-only DuckDB validation queries; all verified counts logged in `logs/reconciliation_log.md` and `docs/metric_definitions.md`.
- **Status:** Active (ready for final Day 1 sign-off + `docs/data_dictionary.md`).

### D-17 — Sync `Q5.5` in `sql/01_profile.sql` to `D-16` collapse and re-run profile
- **Date:** 2026-12-22
- **Step:** 1.2 / 1.4 alignment (`sql/01_profile.sql`, `logs/profile_output.txt`, `logs/reconciliation_log.md`)
- **What:** Replaced the `D-13` versioned-unit `Q5.5` query with the two-step version-aware collapse on `(SK_ID_PREV, NUM_INSTALMENT_NUMBER)` (plus `n_mv_mismatch_non_null`), then re-ran `python run_01_profile.py`.
- **Why:** Keeps the archived profiling output in `logs/profile_output.txt` 100% consistent with `docs/metric_definitions.md` §5 and `docs/trap_register.md`.
- **How:** Edited `sql/01_profile.sql` `Q5.5` and re-ran `python run_01_profile.py` (23 queries, exit code 0). All numbers match `D-16` identically (`n_overpaid_inst = 17`, `n_mv_mismatch_non_null = 19`).
- **Status:** Active.

### D-18 — Apply caveats, lock `docs/metric_definitions.md`, and complete `docs/data_dictionary.md`
- **Date:** 2026-12-22
- **Step:** Steps 1.3–1.5 (`docs/metric_definitions.md`, `docs/data_dictionary.md`, `docs/trap_register.md`) — **Day 1 complete**
- **What:**
  1. Applied all three caveats to `docs/metric_definitions.md` and `docs/trap_register.md`: renamed income bands to **"income bands from quintile cut-points"** (`B1`–`B5`, not equal fifths; `35,453`–`85,756`), reinforced `2+` (`n = 220`, `36.36%`) as headline over noisy `2–3` (`n = 201`) / `4+` (`n = 19`), and documented **"no history ≠ risky everywhere"** (`no_installment_history = 5.9806%` vs. `no_bureau_file = 10.1249%`, no speculation on cause).
  2. Completed §6 sign-off and flipped `docs/metric_definitions.md` status to **LOCKED**.
  3. Wrote `docs/data_dictionary.md` using only `DESCRIBE`-verified column names/types and `logs/profile_output.txt`-verified counts/quirks.
- **Why:** Closes Day 1 ("define before you analyze") cleanly before any Day 2 SQL begins.
- **How:** Edited docs directly; no schema/data/definition logic altered beyond the approved caveats and sign-off.
- **Status:** Active (locked).

### D-19 — NULL-payment risk check, doc cleanups, and Day 2 `sql/02_applicant_base.sql`
- **Date:** 2026-12-22
- **Step:** 1.5 cleanup / Day 2 Step 2.1 (`sql/02_applicant_base.sql`, `run_02_applicant_base.py`, `docs/metric_definitions.md`, `docs/data_dictionary.md`, `docs/trap_register.md`, `logs/reconciliation_log.md`)
- **What:**
  1. Verified NULL-payment applicant default rate: `history_has_all_null_inst` (`n = 1,075`, `195` defaults, **`18.1395%`**) vs. `history_no_null_inst` (`n = 290,568`, **`8.1499%`**) and `no_installment_history` (`n = 15,868`, **`5.9806%`**). Updated `docs/metric_definitions.md` and `docs/trap_register.md` to keep `has_null_payment_flag` and report both ways.
  2. Removed remaining `(draft)` labels in `docs/metric_definitions.md` (§2, §4), added the negative-relative-date timing note, and verified `NUM_INSTALMENT_VERSION = 0` directly via join to `previous_application` (`HomeCredit_columns_description.csv` is not in the repo: 100% of matched `version = 0` rows [`2,994,511`] are `Revolving loans`).
  3. Wrote and executed `sql/02_applicant_base.sql` + `run_02_applicant_base.py`, creating `applicant_base` in `home_credit.duckdb` (`CODE_GENDER` excluded). **22/22 assertions PASSED** (`307,511` after every join, unique `SK_ID_CURR`, all bucket/band/flag counts match).
  4. Verified **Check A:** `ORGANIZATION_TYPE = 'XNA'` and `DAYS_EMPLOYED = 365243` overlap **1:1** (`55,374` both true, `252,137` both false, `0` mismatches).
  5. Verified **Check B:** `no_installment_history` × `NAME_CONTRACT_TYPE` (`Cash loans`: `4.66%` no inst, `6.3523%` vs. `8.4433%`; `Revolving loans`: `9.95%` no inst, `4.3269%` vs. `5.6055%` — contract mix accounts for only part of the gap; lower default rate persists within both contract types).
- **Why:** Prevents silently dropping a `18.14%` default-rate group, replaces unverified doc wording with database-verified facts, and delivers the single reconciled baseline table for Day 2/3 SQL.
- **How:** Read-only diagnostic checks + `CREATE OR REPLACE TABLE applicant_base` via `run_02_applicant_base.py`; all assertions appended to `logs/reconciliation_log.md`.
- **Status:** Superseded by D-20.

### D-20 — Materialize `installments_collapsed`, add non-circular pandas check, and run precision-vs-reach checks
- **Date:** 2026-12-22
- **Step:** Day 2 Step 2.1 v2 (`sql/02_applicant_base.sql`, `run_02_applicant_base.py`, `docs/data_dictionary.md`, `logs/reconciliation_log.md`)
- **What:**
  1. Added assertion that every `SK_ID_PREV` in `installments_payments` maps to exactly `1` `SK_ID_CURR` (`0` violations — validates `ANY_VALUE`).
  2. Materialized `installments_collapsed` ONCE (`12,861,994` rows, `0` dup keys, `19` non-NULL multi-version mismatches) so `05_installments_agg.sql` and Q4 read it with zero drift.
  3. Added independent raw-CSV pandas re-implementation across `200` stratified train applicants (`data/installments_payments.csv` → pure pandas collapse vs. DuckDB SQL): **`200/200` exact match** across all 5 counts. **26/26 assertions PASS**.
  4. Updated `docs/data_dictionary.md` so `NUM_INSTALMENT_VERSION = 0` explicitly states *"among matched rows"* (`1,087,987` = `26.6%` unmatched; never filter `installments_payments` through `previous_application`).
  5. Ran Checks C (refusal by volume & share), B (contract-mix decomposition), and E (combined 3 red flags union, flag count, 3-way Venn overlap).
- **Evidence/Impact:**
  - Refusals persist within every `prev_app_cnt` band (`7+_apps`: `10.06%`, `n=53,661` vs. `5.75%`, `n=18,417`) and rise monotonically with refusal share through `(50%, 100%)` (`16.12%`, `n=10,723`).
  - Contract mix explains only **`8.72%`** (`0.1925 pp` / `2.2061 pp`) of the `no_installment_history` gap — most remains unexplained.
  - Combined 3 red flags: **`6,453` applicants (`2.10%` of train)**, **`15.79%`** default rate, **`4.10%`** of all defaults (`1,019 / 24,825`); **`447` of `1,075` NULL-payment applicants also have short-paid** (`20.36%`).
- **Status:** Superseded by D-21.

### D-21 — History-aware `red_flag_status`, §7 exploratory definitions, and robustness checks
- **Date:** 2026-12-22
- **Step:** Day 2 Step 2.1 review (`sql/02_applicant_base.sql`, `run_02_applicant_base.py`, `docs/metric_definitions.md`, `logs/reconciliation_log.md`)
- **What:**
  1. Added `has_complete_history` and three-bucket **`red_flag_status`** (`any_red_flag`, `complete_history_no_flag`, `incomplete_history_no_flag`) in `sql/02_applicant_base.sql`, fixing the contradictory header comment.
  2. Added **§7 Exploratory / Post-Lock Additions** to `docs/metric_definitions.md`: clearly labels both the combined 3 red flags and the `25%`/`50%` `refusal_share` cut-points as **exploratory**, and defines `refusal_share = prev_refused_cnt / prev_app_cnt` (denominator includes `Approved`, `Refused`, `Canceled`, and `Unused offer`).
  3. Ran `prev_app_status × inst_history_status`, `refusal_share` split-half robustness (two random halves), denominator sensitivity (`approved + refused`), and `complete_history_no_flag` comparison. Re-ran `run_02_applicant_base.py`: **27/27 assertions PASS**.
- **Evidence/Impact:**
  - `any_red_flag` (`n = 6,453`, **`15.79%`**) vs. **`complete_history_no_flag`** (`n = 244,341`, **`7.68%`**, `2.06×`) vs. **`incomplete_history_no_flag`** (`n = 56,717`, **`8.87%`**, incl. `41,011` missing-bureau-only at `10.02%`).
  - `refusal_share` split-half pattern holds tightly (all bands within `0.35 pp` except small `100%` cell `n=219/216` at `0.77 pp`), and denominator sensitivity (`approved + refused`) shows the same pattern.
  - `14,942` of `15,868` `no_installment_history` applicants (`94.2%`) also have `no_previous_application` (`5.82%` default rate).
- **Status:** Active.

### D-22 — `100pct_refused` check, memo caveats, and pandas sample audit
- **Date:** 2026-12-22
- **Step:** Day 2 Step 2.1 audit (`logs/reconciliation_log.md`)
- **What:**
  1. Checked `100pct_refused` vs. `gt50_lt100pct_refused` by `inst_history_status`.
  2. Recorded three memo framing caveats: (a) "no installment history" is mostly "new to Home Credit" (`14,942 / 15,868 = 94.2%`, `5.82%`); do not state a cause (age/product mix untested); (b) do **not** blend `incomplete_history_no_flag` subgroups (`10.02%` missing bureau only vs. `5.58%` missing inst only); (c) split-half checks sampling stability, **not** post-hoc cut-point choice (`25%`/`50%` stay labeled exploratory).
  3. Audited the exact composition of the `200`-applicant raw-CSV pandas check (`8,930` collapsed installments) and documented its exact coverage and two unhit edge cases (`3+`-version rows and the `1` mixed NULL/non-NULL key; float values `dpd`/`inst_amt`/`total_paid` not yet compared).
- **Status:** Active.

### D-23 — Write and run Q1–Q3 analysis (`sql/06_analysis_q1_q4.sql`); record Q4 prerequisite
- **Date:** 2026-12-22
- **Step:** Day 3 (`sql/06_analysis_q1_q4.sql`, `run_06_analysis_q1_q4.py`, `logs/analysis_q1_q3_output.txt`)
- **What:** Implemented and executed 14 commented Q1–Q3 queries following the exact user pattern (`n`, `n_defaults`, `default_rate_pct`, `pct_of_all_defaults`, `small_cell`), leaving a reserved placeholder for Q4.
- **Key caveats recorded:**
  - `100pct_refused` (`n = 435`; within-history `n = 226`, `28` defaults, `12.39%` ± ~4 pp) is **small and unreliable** — do not build claims on its dip below `50–99%` (`16.14%`); lead with the large `25%–100%` refused bands.
  - "New to Home Credit" phrasing: `no_previous_application + no_installment_history` (`n = 14,942`, `5.82%`) carries the low rate, not the missing table (`has_prev + no_inst` = `8.11–9.09%`).
  - Keep **testing the implementation** (pandas re-implementation of the two-step rule) distinct from **validating the rule** (the `99.98%` `inst_amt ≈ total_paid` match).
- **Next prerequisite before Q4:** Extend the pandas raw-CSV check to compare `dpd`, `inst_amt`, and `total_paid` per installment AND add the `19` multi-version mismatches + `1` mixed NULL/non-NULL key, then build `sql/05_installments_agg.sql` and Q4.
- **Status:** Active.

### D-24 — Q1–Q3 precision upgrades, 5-bucket Sensitivity 2, `Q1.6`, pandas float check, and `installments_agg`
- **Date:** 2026-12-22
- **Step:** Day 2.4 / Day 3 (`sql/06_analysis_q1_q4.sql`, `run_05_pandas_dpd_check.py`, `sql/05_installments_agg.sql`, `run_05_installments_agg.py`, `docs/metric_definitions.md`)
- **What:**
  1. Replaced `small_cell` (`COUNT(*) < 100`) with `lift_vs_overall`, `ci95_halfwidth_pp`, and `few_defaults` (`SUM(TARGET) < 100`); fixed `Q3.3` comment (`±3 pp` [`2.94 pp`] for full `n = 435`, `±4 pp` for `n = 226` subgroup).
  2. Found `n_partial_null_no_positive = 96,171` (vs. only `17,275` all-records-verified-zero) — upgraded `Q2.3` Sensitivity 2 and `docs/metric_definitions.md` §3 to a **5-bucket split**.
  3. Added `Q1.6` (`age_band × is_days_employed_placeholder`): age gradient persists steeply among **non-placeholder** applicants (`11.44%` at `20–29` down to **`4.47%`** at `60+`), while young placeholder cells (`20–29`: `13.87%`, `n=137`; `30–39`: `11.75%`, `n=502`) carry `few_defaults = TRUE`.
  4. Passed `run_05_pandas_dpd_check.py`: **9,044** collapsed installments (`200` stratified applicants + all **`19`** 3-version mismatches + **`1`** mixed NULL key) — `0` mismatches on `due_date`, `completion_date`, `inst_amt`, `total_paid` (max diff `1.82e-12`), `dpd`, `is_all_null`, `is_zero_amt`, `is_short_paid`.
  5. Materialized `installments_agg` (`sql/05_installments_agg.sql`, reading from `installments_collapsed`, 7/7 assertions PASS) with all 4 delinquency measures (full + recent-12, primary incl. short-paid + sensitivity excl. short-paid). **No Q4 analysis queries written yet** — awaiting user predictions & Q4.
- **Status:** Active.

### D-25 — Draft pre-run predictions (P1–P6) and `Q4.1`–`Q4.8` in `sql/06_analysis_q1_q4.sql`
- **Date:** 2026-12-22
- **Step:** Day 3 (`sql/06_analysis_q1_q4.sql`)
- **What:** Added pre-run predictions (`P1`–`P6`) and 9 Q4 queries (`Q4.1`–`Q4.8`, incl. `Q4.4b`) matching Q1–Q3's exact column style (`lift_vs_overall`, `ci95_halfwidth_pp`, `few_defaults`) reading from `installments_agg`.
- **Why:** Keeps predictions genuinely pre-run before executing Q4, covering all four delinquency measures, recent-12, side-by-side comparison, incl./excl. short-paid sensitivity, NULL-payment reporting ("both ways"), and segment ranking by `age_band`.
- **Status:** Superseded by D-26.

### D-26 — Full Q1–Q4 execution, prediction scoring, `day_flag × amt_flag` check, age policy, and Q1–Q3 pandas reconciliation
- **Date:** 2026-12-22
- **Step:** Day 3 complete + Day 4 Step 4.1 Q1–Q3 (`sql/06_analysis_q1_q4.sql`, `run_06_analysis_q1_q4.py`, `run_07_reconcile_q1_q3.py`, `docs/metric_definitions.md`, `AGENTS.md`, `docs/trap_register.md`)
- **What:**
  1. Verified `day_flag × amt_flag` 2×2 (`(True, True) = 3,137 / 513`, `(True, False) = 260 / 27`, `(False, True) = 197 / 27`) — matching `540` defaults was **coincidence**, not nested subsets. Added to `docs/trap_register.md`.
  2. Verified `DISTINCT worst_dpd_bucket_*` and `DESCRIBE installments_agg`; replaced all catch-all `ELSE` branches with explicit `WHEN` + `ELSE 'UNEXPECTED'` (asserted `0`) and added `SUM(n)` assertions across all 26 queries.
  3. Locked age policy in `docs/metric_definitions.md` §1 & `AGENTS.md` (US lending compliance flag, not legal advice: descriptive only, *"not proposed as an underwriting rule"*). Added §7.3 (exploratory 5-day grace `DPD > 5`) and §7.4 (`inst_cnt_band`).
  4. Hardened pre-registered predictions (`P4`, `P5_new`, `P7`, `P8`), added `Q4.9` (volume confound) & `Q4.10` (5-day grace), ran all **26 queries** (exit 0, all assertions PASS → `logs/analysis_q1_q4_output.txt`), and scored every prediction **without editing them afterwards**:
     - `P1`: **Partly right** (`31–59` `10.85%` ≈ `60+` `10.49%`, not strictly monotonic at top).
     - `P2`: **Right** (`share_late > 25%` = `12.30%` / `1.52×` / `15.32%` of defaults — beat both `1–30` and `60+`!).
     - `P3`: **Right** (`2+` `60+` events = `14.45%`, `n=1,793` vs. `1` event `9.47%`, `n=6,970`).
     - `P4`: **Right** (`r12 60+` = `2,997`, `13.71%` vs. full `60+` = `8,763`, `10.49%`).
     - `P5_new`: **Partly right strictly** (all substantive buckets shifted `≤ 0.06 pp`, but tiny `no_eligible_installments` `n=11→15` moved `-2.42 pp` on `1` default).
     - `P7`: **Right** (`ever_60plus` rises `0.99%→5.82%` with length; gap persists in all 4 bands, shrinking `+3.86 pp → +1.83 pp`).
     - `P8`: **Right** (`dpd > 5` `>25%` late = `14.65%` [`1.81×`, `n=9,870`] vs. `dpd > 0` `12.30%` [`1.52×`, `n=30,933`]).
  5. Independent raw-CSV pandas reconciliation (`run_07_reconcile_q1_q3.py`): **10/10 headline tables, 35/35 cells matched exactly** (`logs/reconciliation_log.md`).
- **Status:** Active. Ready for Day 4 (charts in `notebooks/analysis.ipynb`, `docs/memo.md`, `README.md`, and `run_all.sh`).

### D-27 — Scoring corrections, `Q4.11`/`Q4.12`, charts, one-page memo, README, and `run_all.sh`
- **Date:** 2026-12-22
- **Step:** Day 4–5 deliverables (`sql/06_analysis_q1_q4.sql`, `build_charts.py`, `docs/charts/*.png`, `notebooks/analysis.ipynb`, `docs/memo.md`, `README.md`, `run_all.sh`)
- **What:**
  1. Corrected prediction scores without editing predictions: **`P5_new`** = **wrong in letter, immaterial in substance** (`no_eligible` `-2.42 pp` on `n=11→15`, 1 default; substantive buckets `≤ 0.06 pp`); **`P8`** = **right, precision-vs-reach trade-off** (`1.81×` / `5.82%` of defaults vs. `1.52×` / `15.32%`; stopped after 1 grace threshold).
  2. Pre-registered `P9` and executed **`Q4.11`** (`share_late > 25%` volume confound — **`P9`: RIGHT**, gap persists and is *largest* in short bands `1–6` `+7.21 pp` and `7–12` `+7.07 pp`) and **`Q4.12`** (refusal × late-share overlap — **28/28 queries PASS**).
  3. Chose the **two-tier behavioral review watchlist** recommendation from `Q4.12`: **Tier 1** (`3_gt25_lt100` AND `late_gt25`: `n=7,212`, `15.63% ± 0.84 pp`, `1.94×`, `4.54%` of defaults) + **Tier 2** (single-signal: total Tier 1+2 = `76,183` / `24.8%`, `36.8%` of defaults at `11.99%`).
  4. Built all **5 charts with 95% CIs** (`build_charts.py` → `docs/charts/`), `notebooks/analysis.ipynb`, one-page `docs/memo.md` (all 6 required limitations), `README.md`, and `run_all.sh`.
- **Status:** Active (ready for clean-checkout rerun + interview rehearsal).

### D-28 — Close Q4 reconciliation gap in `run_07_reconcile_q1_q4.py`
- **Date:** 2026-12-22
- **Step:** Day 4.1 close (`run_07_reconcile_q1_q4.py`, `run_all.sh`, `README.md`, `docs/memo.md`, `notebooks/analysis.ipynb`, `logs/reconciliation_log.md`)
- **What:** Replaced `run_07_reconcile_q1_q3.py` with `run_07_reconcile_q1_q4.py`, which computes the full train-population installment collapse and Q1–Q4 metrics purely in pandas from raw `data/*.csv` (zero DuckDB reads in computation) and verifies:
  - **Part A (Q1–Q3):** 10 tables, **35/35** cells match exactly.
  - **Part B (`05_installments_agg.sql`):** `200` stratified train applicants × `20` columns (all 4 measures, recent-12 `ROW_NUMBER()` + deterministic tie-break, `incl_sp` & `excl_sp`, bucket labels) — **0 mismatches**.
  - **Part C (Q4 headline tables, full `307,511`):** `Q4.1` (6 cells), `Q4.5` (8 measures), `Q4.10` (8 cells), `Q4.12` (12 cells) — **34/34** cells match exactly.
  - **Total:** **69/69 headline cells + 200×20 window check PASS**.
- **How:** Vectorized pandas collapse + mergesort ranking matching SQL tie-break; wired into `run_all.sh`; removed obsolete `run_07_reconcile_q1_q3.py`.
- **Status:** Active.

### D-29 — Chart-by-chart QA fixes, tested age-history check, and `metric_definitions.md` §7.5
- **Date:** 2026-12-22
- **Step:** Day 4 polish (`build_charts.py`, `docs/charts/*.png`, `docs/metric_definitions.md`, `docs/memo.md`, `README.md`)
- **What:**
  1. Added **§7.5** (`Tier 1 / Tier 2` combined watchlist, explicitly **EXPLORATORY / in-sample optimistic** — sits on the same frontier as 3 red flags, `1.94×` / `4.54%` vs. `1.96×` / `4.10%`).
  2. Tested `ever_60+` by `age_band` **within** `inst_cnt_band` (`1–6`, `7–12`, `13–36`, `37+`): older bands do have longer histories (median `28` vs. `18`), **but** `20–29` still shows the lowest `% ever 60+` in **every** band (`37+`: `3.79%` vs. `4.91%–5.29%`) — history length explains only **part** of the flip!
  3. Fixed all 5 charts in `build_charts.py`: Chart 1 (distinct purple labels, max-overdue NULL label, non-additive overlap note), Chart 2 (`"% of all defaults"`), Chart 3 (case-insensitive blue fix for both share-late bars + dominance wording), Chart 4 (`"Mostly aligned"`, tested finding, moved to README appendix), Chart 5 (unified `1–12` / `13–36` / `37+` edges across both panels; notes gap shrinks with length + `P9` pre-registration).
  4. Confirmed `P9` integrity: `P9` was written into `sql/06_analysis_q1_q4.sql` in the edit call **before** `run_06_analysis_q1_q4.py` executed `Q4.11`.
- **Status:** Active.

### D-30 — Union review queue (incl. red flags), split-half, rounding check, `Select-String` audit, and true 1-page memo
- **Date:** 2026-12-22
- **Step:** Day 4/5 final QA (`docs/memo.md`, `docs/metric_definitions.md`, `README.md`, `build_charts.py`, `logs/reconciliation_log.md`)
- **What:**
  1. Recomputed the review queue as the **faithful union** matching the memo wording: `Tier 1` = `(refusal 25–99% AND share_late >25%) OR any_red_flag` (**`13,316`**, `4.33%`, `2,060` def, `15.47% ± 0.61 pp`, `8.30%` reach); `Tier 2` = `(single broad signal) AND NOT Tier 1` (**`66,903`**, `21.76%`, `7,595` def, `11.35% ± 0.24 pp`, `30.59%` reach); **Combined queue** = **`80,219`** (`26.09%`, `9,655` def, `38.89%` reach, `12.04% ± 0.23 pp` vs. `6.67% ± 0.10 pp` rest `227,292`). Gain over random review: **`+12.81 pp`** (`38.89% − 26.09%`).
  2. Verified `+7.21 pp` belongs to **`1–6`** (`15.3584% − 8.1451% = +7.2132 pp`; 1-dp rounding gives `15.4 − 8.1 = 7.3`), whereas `1–12` is `+7.1669 pp` (`15.7 − 8.5 = 7.2`).
  3. Split-half check (`seed=42`, sampling noise only — does not validate cut-point choices): Tier 1 rate `15.62%` vs. `15.32%` (`|Δ| = 0.29 pp`, reach `8.33%` vs. `8.27%`); combined queue rate `11.98%` vs. `12.10%` (`|Δ| = 0.12 pp`, reach `38.40%` vs. `39.39%`, `|Δ| = 0.99 pp`).
  4. Ran `Select-String` on `run_07_reconcile_q1_q4.py`: `duckdb`/`applicant_base`/`installments_agg` **do** match — Section 1 (lines 1–431) runs pure pandas from CSVs with zero DuckDB queries (`import duckdb` line 194 is unused there); Section 2 (line 434+) opens DuckDB read-only solely to compare SQL results. Updated memo wording to match exactly.
  5. Trimmed `docs/memo.md` to a true 1-page rec-first brief (~500–650 words, 2 charts: Chart 1 & Chart 3, 1 number per sentence in Findings, concise trustworthiness block linking to `logs/reconciliation_log.md`), moved supporting tables to `README.md`, and renamed Chart 1's purple `7,212` dot to `"Both broad signals"` (footnoting the `13,316` union).
- **Status:** Active.

### D-31 — Files-per-default metric, Tier 1-first pilot framing, treatment-effect & shared-author caveats, and Chart 1 queue diamonds
- **Date:** 2026-12-23
- **Step:** Day 5 reviewer feedback (`docs/memo.md`, `build_charts.py`, `docs/charts/01_lift_vs_reach.png`, `docs/metric_definitions.md`, `README.md`, `logs/reconciliation_log.md`)
- **What:**
  1. Verified `files reviewed per default found` in DuckDB: Random `12.4`, Rest `15.0`, Tier 2 `8.8`, Combined `8.3`, **Tier 1 `6.5`** (nearly halves review cost per default).
  2. Pivoted `docs/memo.md` recommendation to **pilot Tier 1 first** (`13,316`, `4.3%` of train) as a **pre-disbursement manual verification step** after clearing the base scorecard, holding Tier 2 (`66,903`, `8.8` files/default) for monitoring or later expansion.
  3. Added explicit **no-treatment-effect limitation** (data shows who defaults, not whether review prevents defaults; pilot must hold out a control slice inside Tier 1) and **shared-author independence caveat** (matching SQL and pandas from the same definitions catches coding bugs, not shared definition misreadings).
  4. Plotted **Tier 1 pilot (union)** (`8.30%`, `1.92×`) and **Combined queue (T1+T2)** (`38.89%`, `1.49×`) directly on **Chart 1** as highlighted orange diamonds.
  5. Updated `overpayments` phrasing in memo (`flagged overpayments reduced from 179,407 to 17`, i.e., `179,390` eliminated).
- **Status:** Active.

### D-32 — Remove causal `"because"`, trim Finding 3, add break-even inequality
- **Date:** 2026-12-23
- **Step:** Day 5 final memo polish (`docs/memo.md`, `README.md`)
- **What:** Replaced `"because 94.2% are new to Home Credit"` with non-causal phrasing (`"94.2% of those are new to Home Credit, a group that defaults at 5.82%"`); trimmed Finding 3 to two sentences (moving `repeat 60+` / `last-12 60+` CIs explicitly into `README.md`); added break-even inequality (`cost per file × 6.5 < share of defaults prevented × average loss per default`, naming the 3 missing pilot inputs); noted `6.5 = 1 ÷ 15.47%` is a repackaging of the rate, not an independent finding.
- **Status:** Active.
