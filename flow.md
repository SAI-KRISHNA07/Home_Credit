# Project Logic & Decision Flow

Visualizes how the repository's pipeline, data-quality checks, and decisions flow from raw CSVs to the final memo. Update this file whenever a new step is executed or a branching decision is locked.

> **Legend:** `done` = executed and verified · `next` = immediate next step · `planned` = scheduled in playbook · `open` = awaiting definition decision

---

## 1. End-to-End Execution Flow

```mermaid
flowchart TD
    S0["Scope & Rules (done)<br/>D-01: Descriptive SQL + pandas only<br/>D-02: 4 tables only"]
    S11["Step 1.1: Data Load (done)<br/>sql/00_load.sql via run_00_load.py<br/>Baseline: 307,511 rows logged"]
    S12["Step 1.2: Profiling (done)<br/>sql/01_profile.sql via run_01_profile.py<br/>23 queries -> logs/profile_output.txt"]
    S13["Steps 1.3-1.5: Docs Before Analysis (done)<br/>data_dictionary.md (done)<br/>metric_definitions.md (LOCKED)<br/>trap_register.md (done)"]
    S2["Day 2: One-Row-Per-Applicant Tables (in progress)<br/>02_applicant_base + installments_collapsed (done, 26/26 PASS)<br/>200/200 raw-CSV pandas check PASS<br/>Next: 03_bureau_agg / 04_prev_app_agg / 05_installments_agg"]
    S3["Day 3: SQL Analysis Q1-Q4 (done)<br/>26 queries PASS -> analysis_q1_q4_output.txt<br/>Predictions scored honestly (P1-P8)"]
    S4["Day 4: Reconcile, Chart, Memo (done)<br/>Q1-Q4 pandas CSV: 69/69 + 200x20 PASS<br/>Inst floats: 9,044 PASS | 5 CI charts + memo.md"]
    S5["Day 5: Package & Rehearse (ready)<br/>README.md + run_all.sh written<br/>Next: clean rerun + aloud rehearsal"]

    S0 --> S11 --> S12 --> S13 --> S2 --> S3 --> S4 --> S5
```

---

## 2. How Step 1.2 Profiling Feeds Step 1.3–1.5 Definitions

Each profiling query in `sql/01_profile.sql` directly feeds a design choice that must be locked in `docs/metric_definitions.md` and `docs/trap_register.md` **before** building Day 2 aggregate tables:

```mermaid
flowchart LR
    P1["Q1.1 & Q1.2: Keys & Overlap<br/>44,020 no bureau file<br/>16,454 no prev app<br/>15,868 no installments<br/>42k-48k child-only test IDs"]
    P2["Q2.3 & Q2.4: DAYS_EMPLOYED<br/>55,374 rows = 365243 (5.40% default)<br/>All Pensioner (55,352) / Unemployed (22)<br/>vs 8.66% normal negative"]
    P3["Q2.2, Q2.5, Q2.6, Q2.7: Ranges & Junk<br/>Income max 117M vs p99 472.5k<br/>CODE_GENDER XNA = 4 (excluded)<br/>FAMILY_STATUS Unknown = 2<br/>ORG_TYPE XNA = 55,374"]
    P4["Q3.1-Q3.4: Bureau Overdue Signals<br/>CREDIT_DAY_OVERDUE > 0: 3,397 apps<br/>AMT_CREDIT_SUM_OVERDUE > 0: 3,334 apps<br/>AMT_CREDIT_MAX_OVERDUE > 0: 70,440 apps<br/>(65.51% NULL at record level)"]
    P5["Q4.1-Q4.3: Previous Applications<br/>365243 in 5 date cols (up to 934,444)<br/>XAP/XNA in reject/client/contract"]
    P6["Q5.1-Q5.6: Installments & Fan-out<br/>730,634 dup keys: 640,503 split payments<br/>89,897 version diffs; 303 due-date diffs<br/>2,905 NULL pay dates; max 372 rows/app"]

    D1["Three-Bucket Missing Logic<br/>Keep 'no history' separate from '0'<br/>Inner/left filter implicitly drops test IDs"]
    D2["Placeholder Rule (D-09)<br/>Set 365243 to NULL + flag column<br/>Show impact in Day 4 chart"]
    D3["Band & Category Rules (D-09)<br/>Quantile/fixed income bands<br/>Document rare & junk categories<br/>Exclude protected attributes"]
    D4["Overdue Account Definition (D-09 open)<br/>Current DPD vs historical max overdue<br/>Huge shift: 1.3% vs 26.7% of file holders"]
    D5["Prev-App Cleaning Rule (D-09 open)<br/>Null out 365243 in date cols if used<br/>Keep 'no prev app' bucket separate"]
    D6["Installment DPD Rule (D-09 open)<br/>Collapse split payments vs row-level<br/>Define unpaid/zero-amt & recent-N<br/>Aggregate to 1 row/app before join"]

    P1 --> D1
    P2 --> D2
    P3 --> D3
    P4 --> D4
    P5 --> D5
    P6 --> D6
```

---

## 3. Data Integrity Gateways (Baseline Assertions)

Every transformation must pass these gates and append results to `logs/reconciliation_log.md`:

1. **Load gate (`sql/00_load.sql`, done):**
   - `application_train` = `307,511` rows, `0` duplicate `SK_ID_CURR` -> **locked baseline**.
2. **Profile gate (`sql/01_profile.sql`, done):**
   - Read-only verification matches all four load row counts.
   - All anomalies quantified in `logs/profile_output.txt` (zero silent drops, zero fabricated column names).
   - Fixed parser bug (`D-05`) so SQL comments containing `;` never break execution.
3. **Definition gate (`docs/metric_definitions.md`, next):**
   - Lock open `D-09` decisions before inspecting segment-level default rates.
4. **Join gates (`02`–`05`, planned):**
   - Aggregate each child table to 1 row per `SK_ID_CURR` in a CTE first.
   - `LEFT JOIN` to `application_train` baseline.
   - **Assert `COUNT(*) = 307,511` after every join.**
5. **Reconciliation gate (`07_reconciliation.sql` + `analysis.ipynb`, planned):**
   - Recompute every headline metric independently in pandas from raw CSVs.
   - Resolve and log any mismatch before writing `docs/memo.md`.

---

## 4. Open Decision Branches (`D-09`)

| Decision point | Option A | Option B | What depends on it |
|---|---|---|---|
| Bureau "overdue account" (`Q3.3`) | `CREDIT_DAY_OVERDUE > 0` (current, 0% NULL, 3,397 apps) | `AMT_CREDIT_MAX_OVERDUE > 0` (ever overdue, 65.51% NULL, 70,440 apps) — or report both | Q2 three-bucket split & default-rate gap |
| Installments dup keys (`Q5.2`) | Aggregate to `(SK_ID_PREV, NUM_INSTALMENT_NUMBER)` (collapses 640,503 split payments) | Keep row-level payments (exposes tiny early partial payments separately) | Q4 DPD buckets, late share, event counts |
| Unpaid / zero installments (`Q5.5`) | Flag separately (2,905 NULL pay date; 290 zero `AMT_INSTALMENT`) | Exclude from DPD denominator and document count | Q4 denominators & late share |
| Recent-N window (`Q4`) | Last `N = 6` or `12` installments by `DAYS_INSTALMENT` | Another `N` (justify in `metric_definitions.md`) | Q4 recency sensitivity table |
| Income bands (`Q2.5`) | Quantiles (e.g., quartiles/quintiles — immune to 117M outlier) | Fixed rounded cutoffs with top-coded open band | Q1 segment counts & default rates |

---

## 5. Change Log

- **2026-12-21:** Created `flow.md` after completing Step 1.2 (`sql/01_profile.sql`, `run_01_profile.py`, `logs/profile_output.txt`, `logs/reconciliation_log.md`). Next update: after locking Steps 1.3–1.5 (`docs/data_dictionary.md`, `docs/metric_definitions.md`, `docs/trap_register.md`).
- **2026-12-22:** Re-verified `bureau` coverage via `EXISTS` / `NOT EXISTS` (`263,491` with, `44,020` without; `42,320` non-train), logged `D-10`, appended the correction note to `logs/reconciliation_log.md`, added the study-population-outward rule to `AGENTS.md`, and added the first entry to `docs/trap_register.md`.
- **2026-12-22:** Logged `D-11`: recorded raw `TARGET` rates for `with_bureau` (`7.7301%`, `n=263,491`) vs. `without_bureau` (`10.1249%`, `n=44,020`) with no interpretation yet, and verified `EXISTS` coverage for `previous_application` (`291,057` with / `16,454` without) and `installments_payments` (`291,643` with / `15,868` without) in `logs/reconciliation_log.md`.
- **2026-12-22:** Logged `D-12`: completed mutually-exclusive `installments_payments` duplicate-key and NULL-payment diagnostic (`0` exact copies, `640,737` same-version split/diff-payment, `89,882` version-change, `15` NULL-containing groups; `2,905` NULL rows across `1,075` train applicants). Paused before Day 2 SQL pending user-authored `docs/metric_definitions.md`.
- **2026-12-22:** Logged `D-13`: fixed `sql/01_profile.sql` (`Q3.2` NULL visibility, `Q3.3` default rates per bucket/signal, `Q5.5` collapsed to versioned installment level — `n_underpaid_inst = 2,934` vs. misleading row-level `1,295,493`). Re-ran `run_01_profile.py`; still paused pending user-authored `docs/metric_definitions.md`.
- **2026-12-22:** Logged `D-14`: drafted `docs/metric_definitions.md` from the user's rules and verified profiling counts (pending review checklist sign-off before Day 2 SQL). Supersedes `D-09`.
- **2026-12-22:** Logged `D-15`: proved `89,593 / 89,594` `matches_neither` multi-version installment pairs split `AMT_INSTALMENT` (`amt_old + amt_new = paid_old`) while repeating `AMT_PAYMENT` on both rows (`ver_old_is_0 = 0`). Pending user approval to revise `docs/metric_definitions.md` §5 unit of analysis.
- **2026-12-22:** Logged `D-16`: applied 3 definition fixes (`file_not_currently_overdue`, short-paid default rate `15.68%` → include flagged + sensitivity, `QUANTILE_CONT` income cut-points), updated §5 to version-aware `(SK_ID_PREV, NUM_INSTALMENT_NUMBER)` collapse, added 5 traps to `docs/trap_register.md`, and validated in DuckDB (`99.98%` non-NULL match; `overpaid` `179,407` → `17`).
- **2026-12-22:** Logged `D-17`: synced `Q5.5` in `sql/01_profile.sql` to the `D-16` version-aware collapse and re-ran `run_01_profile.py` (`logs/profile_output.txt` now matches `docs/metric_definitions.md` §5 identically).
- **2026-12-22:** Logged `D-18`: applied 3 caveats, signed off & **LOCKED** `docs/metric_definitions.md`, wrote `docs/data_dictionary.md`, and expanded `docs/trap_register.md`. **Day 1 complete; ready for Day 2 (`02_applicant_base.sql`–`05_installments_agg.sql`).**
- **2026-12-22:** Logged `D-19`: verified NULL-payment default rate (`18.14%`, `n=1,075` → flag & report both ways), cleaned doc draft labels and verified `version = 0` = `Revolving loans` in DuckDB, built `applicant_base` via `sql/02_applicant_base.sql` + `run_02_applicant_base.py` (**22/22 assertions PASS**), confirmed exact `1:1` `XNA`/`365243` overlap (`55,374`), and cross-tabbed `no_installment_history × NAME_CONTRACT_TYPE`.
- **2026-12-22:** Logged `D-20`: materialized `installments_collapsed` (`12,861,994` rows), asserted `SK_ID_PREV`→1 applicant (`0` violations), passed **`200/200` raw-CSV pandas cross-check** (**26/26 PASS**), clarified `version = 0` (*"among matched rows"*) in `docs/data_dictionary.md`, and completed Checks C (refusal volume/share), B (mix explains `8.72%`), and E (3-flag union = `6,453` applicants, `15.79%`, `4.10%` of defaults).
- **2026-12-22:** Logged `D-21`: added history-aware `red_flag_status` (`complete_history_no_flag = 244,341` at `7.68%` vs. `any_red_flag = 6,453` at `15.79%` vs. `incomplete_history_no_flag = 56,717` at `8.87%`), fixed header comment, added **§7 Exploratory Additions** to `docs/metric_definitions.md`, ran `prev × inst` cross-tab and `refusal_share` split-half + denominator sensitivity checks (**27/27 PASS**).
- **2026-12-22:** Logged `D-22`: checked `100pct_refused × inst_history_status` (`209 / 435` = `48.0%` have no installment history, `9.57%`), recorded memo framing caveats (split-half ≠ cut-point validation; don't blend `incomplete_history_no_flag`), and audited the `200`-applicant pandas check (`59` multi-ver, `38` short-paid, `42` NULL-pay, `17` zero-amt, `73` plain; `0` `3+`-ver and `0` mixed NULL keys).
- **2026-12-22:** Logged `D-23`: wrote and ran `sql/06_analysis_q1_q4.sql` (Q1–Q3, 14 queries) via `run_06_analysis_q1_q4.py` -> `logs/analysis_q1_q3_output.txt`. Recorded `100pct_refused` reliability footnote, "new to Home Credit" wording, and Q4 pandas-float prerequisite (`dpd`/`inst_amt`/`total_paid` + `19` mismatches + `1` mixed NULL key).
- **2026-12-22:** Logged `D-24`: upgraded Q1–Q3 with `lift_vs_overall`, `ci95_halfwidth_pp`, `few_defaults`; split `Q2.3` Sens. 2 into **5 buckets** (`96,171` partial-NULL vs. `17,275` verified zero); added `Q1.6` (age gradient holds without pensioners: `11.44%` → `4.47%`); passed **`9,044`-installment raw-CSV pandas float + edge-case check (`0` mismatches)**; built `installments_agg` (7/7 PASS). Paused before Q4 for user predictions & queries.
- **2026-12-22:** Logged `D-25`: wrote pre-run predictions (`P1`–`P6`) and `Q4.1`–`Q4.8` in `sql/06_analysis_q1_q4.sql` (not yet executed so predictions stay genuinely pre-run).
- **2026-12-22:** Logged `D-26`: caught `day_flag × amt_flag` `27`/`27` coincidence; locked age policy (description-only); hardened & ran all **26 Q1–Q4 queries** (all `SUM(n)` and `UNEXPECTED=0` assertions PASS → `logs/analysis_q1_q4_output.txt`); scored `P1`–`P8` honestly (`P2`/`P3`/`P4`/`P7`/`P8` right, `P1`/`P5_new` partly right); passed **35/35** raw-CSV pandas Q1–Q3 reconciliation (`run_07_reconcile_q1_q3.py`). Ready for Day 4 charts + memo.
- **2026-12-22:** Logged `D-27`: corrected `P5_new` (*wrong in letter, immaterial in substance*) & `P8` (*precision-vs-reach trade-off*); ran `Q4.11` (`P9` RIGHT) & `Q4.12` (28/28 PASS); built 5 CI charts (`docs/charts/`), `notebooks/analysis.ipynb`, one-page `docs/memo.md` (two-tier behavioral watchlist), `README.md`, and `run_all.sh`.
- **2026-12-22:** Logged `D-28`: integrated Q4 reconciliation into `run_07_reconcile_q1_q4.py` (deleted `q1_q3`), passed **69/69** full-population Q1–Q4 headline cells + **200×20** `05_installments_agg.sql` window/tie-break check from raw CSVs, and wired into `run_all.sh` / `README.md` / `docs/memo.md` / `notebooks/analysis.ipynb`.
- **2026-12-22:** Logged `D-29`: applied all chart-by-chart QA fixes (`build_charts.py` + 5 PNGs), added `metric_definitions.md` §7.5 (exploratory Tier 1/2), tested `ever_60+` by age within history-length bands (`20–29` still lowest in every band!), moved Chart 4 out of memo body into README appendix, and unified Chart 5 band edges (`1–12` / `13–36` / `37+`).
- **2026-12-22:** Logged `D-30`: recomputed review queue as faithful union incl. 3 red flags (`Tier 1 = 13,316`, `Tier 2 = 66,903`, `Combined = 80,219` / `26.09%` / `38.89%` reach / `+12.81 pp` over random), confirmed `1–6` `+7.2132 pp` rounding, ran full-queue split-half check (`|Δ|` `0.12 pp` rate / `0.99 pp` reach on combined queue), audited `run_07_reconcile_q1_q4.py` via `Select-String` (Section 1 pure pandas, Section 2 read-only compare), trimmed `docs/memo.md` to true 1 page (rec-first, Charts 1 & 3), synced `README.md` / `metric_definitions.md` §7.5 / Chart 1 label.
- **2026-12-23:** Logged `D-31`: verified `files per default` (`Tier 1: 6.5`, `Combined: 8.3`, `Tier 2: 8.8`, `Random: 12.4`, `Rest: 15.0`), pivoted memo to pilot Tier 1 first (pre-disbursement manual verification) with Tier 2 as monitoring/expansion, added no-treatment-effect and shared-author caveats, and plotted Tier 1 union + Combined queue diamonds directly on Chart 1.
- **2026-12-23:** Logged `D-32`: removed causal `"because"` in memo Finding 2, trimmed Finding 3 to 2 sentences (repeat/last-12 CIs preserved in `README.md`), added break-even inequality (`cost × 6.5 < share prevented × avg loss`) naming the 3 pilot inputs, and noted `6.5 = 1 ÷ 15.47%` is not an independent finding.
