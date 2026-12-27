# Home Credit Portfolio Health Analysis

Descriptive retail-finance portfolio-health analysis of the Kaggle **Home Credit Default Risk** dataset using **DuckDB SQL** and **pandas**. No predictive modeling (no XGBoost/AUC) — built to demonstrate SQL rigor, metric-definition discipline, reconciliation, data-trap diagnosis, and stakeholder communication.

- **Headline deliverable:** One-page stakeholder memo in [`docs/memo.md`](docs/memo.md)
- **Full decision & audit trail:** [`decisions.md`](decisions.md) · [`flow.md`](flow.md) · [`logs/reconciliation_log.md`](logs/reconciliation_log.md)

---

## Business Question

Among already-approved applicants (`application_train`, `n = 307,511`, `24,825` defaults = **8.07%**), which verifiable prior-behavior signals separate higher default rates from baseline — and how sharply do definitions and missing-data choices change the answer?

---

## Tables Used (Scope Guard)

Loaded into local `home_credit.duckdb` from `data/*.csv` (gitignored):
- `application_train` (`307,511` rows — baseline, 1 row per `SK_ID_CURR`)
- `bureau` (`1,716,428` rows — external credit history)
- `previous_application` (`1,670,214` rows — prior Home Credit applications)
- `installments_payments` (`13,605,401` raw rows → `12,861,994` canonical collapsed installments)

*Excluded by design:* `bureau_balance` (~27M rows), `credit_card_balance`, and `POS_CASH_balance`.

---

## Key Findings *(associations among already-approved applicants only, not causes)*

1. **Pilot Tier 1 first (6.5 files per default vs. 12.4 random); keep Tier 2 for monitoring/later expansion:** Prior refusal share `(25%, 100%)` AND chronic lateness `share_late > 25%` (`n = 7,212`, `15.63% ± 0.84 pp`, `1.94×`, `4.54%` of defaults) sits on the same frontier as the 3 red flags (`n = 6,453`, `15.79% ± 0.89 pp`, `1.96×`, `4.10%` of defaults). Their **union (Tier 1 pilot)** covers **`13,316` (`4.33%` of train)** at **`15.47% ± 0.61 pp`** (`8.30%` of defaults, **`6.5` files/default**). Single-broad **Tier 2** without red flags (`66,903`, `21.76%`, `11.35% ± 0.24 pp`, `30.59%`, `8.8` files/default) expands the **combined queue** to **`80,219` (`26.09%`)** and **`9,655 / 24,825` (`38.89%`)** defaults at `12.04% ± 0.23 pp` (`8.3` files/default; **`+12.81 pp`** over random; vs. `6.67% ± 0.10 pp` / `15.0` files/default for the other `227,292`). *No treatment effect:* the data shows who defaults, not whether review prevents defaults.
2. **Narrow red flags miss ~96% of defaults & overlap heavily:** Bureau currently overdue (`3,397`, `15.90%`), short-paid installments (`2,488`, `15.68%`), and all-NULL payment installments (`1,075`, `18.14%`) combine to **`6,453` (`2.10%`, `15.79%`, `2.06×` vs. `complete_history_no_flag` `7.68%`)**, capturing only **`4.10%` of defaults** (`454 / 1,075` = `42.2%` of NULL-payment applicants are also short-paid).
3. **Definitions & missingness flip conclusions:** Current bureau overdue is rare (`1.1%`; `2.18%` of defaults) vs. historical max overdue (`22.9%`; `26.94%` of defaults; `65.5%` of records NULL and excluded from `> 0`; applicant-level: `79,605` all-NULL at `7.47%`, `96,171` partial-NULL at `6.70%`, `17,275` verified zero at `7.50%`). Chronic lateness (`share_late > 25%`, `12.30% ± 0.37 pp`, `15.32%` of defaults) **dominates** worst-ever `60+` (`10.49% ± 0.64 pp`, `3.70%`) and `30+` (`10.68% ± 0.44 pp`, `8.15%`) on both rate and reach; repeat `60+` (`1,793`, `14.45% ± 1.63 pp`) and last-12 `60+` (`2,997`, `13.71% ± 1.23 pp`) overlap share-late's CI, so strictly higher precision is not claimed. `no_bureau_file` (`44,020`, `10.12%`) sits above average, while `no_installment_history` (`15,868`, `5.98%`) sits below (`94.2%` = `14,942` are new to Home Credit, a group that defaults at `5.82%`).

**Supporting detail moved out of the one-page memo (`D-30`):**
- **Tier 1 union sub-cells (`sum = 13,316 / 2,060`):** both broad + red flag `349` (`86`, `24.64%`), both broad only `6,863` (`1,041`, `15.17%`), single broad + red flag `2,068` (`413`, `19.97%`), red flag only outside broad `4,036` (`520`, `12.88%`).
- **Tier 2 sub-cells (`sum = 66,903 / 7,595`):** refusal-only non-late `43,979` (`5,079`, `11.55%`), refusal-only no-eligible `172` (`15`, `8.72%`), zero-refusal late-only `18,126` (`2,023`, `11.16%`), other-refusal late-only `4,432` (`458`, `10.33%`), no-prior-app late-only `194` (`20`, `10.31%`).
- **Split-half stability (`seed=42`, sampling noise only — not cut-point validation):** Tier 1 rate `15.62%` vs. `15.32%` (`|Δ| = 0.29 pp`; reach `8.33%` vs. `8.27%`), Tier 2 `11.25%` vs. `11.45%` (`|Δ| = 0.21 pp`; reach `30.08%` vs. `31.12%`), Combined Queue `11.98%` vs. `12.10%` (`|Δ| = 0.12 pp`; reach `38.40%` vs. `39.39%`, `|Δ| = 0.99 pp`), Rest `6.79%` vs. `6.55%` (`|Δ| = 0.24 pp`).
- **Exact `share_late > 25%` band gaps (resolving 1-dp rounding):** `1–6`: `15.3584% − 8.1451% = +7.2132 pp` (rounds to `15.4%` vs `8.1%`); `7–12`: `15.8018% − 8.7300% = +7.0718 pp`; `1–12`: `15.6882% − 8.5213% = +7.1669 pp`; `13–36`: `+4.5235 pp`; `37+`: `+2.4880 pp`.
- **Reconciliation independence (`run_07_reconcile_q1_q4.py`):** Section 1 (lines 1–431) runs pure pandas from `data/*.csv` with zero DuckDB queries (`import duckdb` appears on line 194 but is unused until Section 2, line 434, which opens DuckDB read-only solely to compare SQL tables against Section 1). Matches `69/69` Q1–Q4 headline cells + `200×20` window values; `run_05_pandas_dpd_check.py` matches `9,044` collapsed installments (`max_abs_diff = 1.82e-12`). *Shared-author caveat:* both implementations were written from the same definitions, so matching catches coding errors, not a shared misreading of a definition.

---

## Charts

Generated by [`build_charts.py`](build_charts.py) and embedded in [`notebooks/analysis.ipynb`](notebooks/analysis.ipynb) (all with 95% CIs). The one-page memo embeds **Chart 1** and **Chart 3**; the rest live here as supporting evidence.

**Included in [`docs/memo.md`](docs/memo.md):**
- `docs/charts/01_lift_vs_reach.png` — Precision (lift) vs. reach across candidate signals **plus proposed Tier 1 pilot & combined queue diamonds** (signals overlap; reach is non-additive)
- `docs/charts/03_q45_definition_comparison.png` — Q4.5 delinquency definitions: default rate vs. reach (blue = both chronic share-late definitions)

**Supporting evidence (README only):**
- `docs/charts/02_refusal_share_bands.png` — Prior refusal share bands (exploratory `25%`/`50%` cut-points)
- `docs/charts/05_volume_confound_gap.png` — History-length volume confound (unified `1–12`, `13–36`, `37+` bands in both panels; both gaps shrink with length)

**Robustness appendix (moved out of memo body — age is descriptive only, *not proposed as an underwriting rule*):**
- `docs/charts/04_age_ranking_flip.png` — Older bands show lower default rates (`4.90%` vs. `11.72%`) yet higher `% ever 60+` (`3.39%–3.42%` vs. `1.96%`), while `share_late > 25%` is mostly aligned (`30–39` highest at `11.78%`, `60+` lowest at `9.70%`). *Tested hypothesis:* older bands do have longer histories (median `28` vs. `18` installments), **but** `20–29` still shows the lowest `% ever 60+` *within every single history-length band* (`1–6`: `0.47%` vs. `0.87%`; `7–12`: `0.69%` vs. `1.31%–1.58%`; `13–36`: `2.30%` vs. `3.36%`; `37+`: `3.79%` vs. `4.91%–5.29%`) — so history length explains only **part** of the flip.

---

## Data Traps Caught & Documented ([`docs/trap_register.md`](docs/trap_register.md))

| Trap | Evidence / Fix |
|---|---|
| Multi-version installment double-count | `89,593 / 89,594` pairs split `AMT_INSTALMENT` while repeating `AMT_PAYMENT`; two-step version-aware collapse cut fake `overpaid` from **`179,407 → 17`** (`99.98%` match). |
| Split-payment row-level "underpaid" illusion | Raw rows showed `1,295,493` "underpaid" vs. **`2,934`** true short-paid collapsed installments (`15.68%` default rate — kept flagged). |
| Silently dropping NULL payments | `2,890` all-NULL collapsed installments across **`1,075` train applicants** default at **`18.14%`** (kept flagged, never converted to `0`). |
| Wrong coverage subtraction (`~1,700`) | `bureau` holds `42,320` non-train IDs; true `no_bureau_file` count is **`44,020`** (`10.12%` default rate), not `1,700`. |
| Matching marginals ≠ nested subsets | `CREDIT_DAY_OVERDUE > 0` (`3,397`) and `AMT_CREDIT_SUM_OVERDUE > 0` (`3,334`) both have `540` defaults because off-diagonals happen to hold `27` defaults each. |
| `DAYS_EMPLOYED = 365243` & `ORGANIZATION_TYPE = 'XNA'` | Exact 1:1 overlap (`55,374` rows, `5.40%` default rate); set to `NULL` + flag + own segment. |
| `NTILE(5)` tie-splitting | Income bands use `QUANTILE_CONT` cut-points (`99k / 135k / 162k / 225k`), labeled *"income bands from quintile cut-points"* (`35,453`–`85,756`). |
| Regulated attributes & selection bias | Gender excluded; age reported descriptively only (*not proposed as an underwriting rule*); all claims scoped to approved loans. |

---

## How to Rerun (One Command)

Place the four Kaggle CSVs in `data/` (`application_train.csv`, `bureau.csv`, `previous_application.csv`, `installments_payments.csv`), install `duckdb`, `pandas`, `matplotlib`, and run:

```bash
bash run_all.sh
```

On Windows PowerShell without Bash, run the exact sequence directly:
```powershell
python run_00_load.py
python run_01_profile.py
python run_02_applicant_base.py
python run_05_pandas_dpd_check.py
python run_05_installments_agg.py
python run_06_analysis_q1_q4.py
python run_07_reconcile_q1_q4.py
python build_charts.py
```

---

## Repo Structure

```text
├── README.md
├── run_all.sh                     # End-to-end rerun script
├── run_00_load.py                 # Load 4 CSVs -> home_credit.duckdb
├── run_01_profile.py              # Profile all 4 tables -> logs/profile_output.txt
├── run_02_applicant_base.py       # Materialize installments_collapsed & applicant_base + assertions + 200-app pandas check
├── run_05_pandas_dpd_check.py     # Per-installment float & edge-case raw-CSV pandas check (9,044 rows)
├── run_05_installments_agg.py     # Materialize installments_agg (4 delinquency measures + recent-12)
├── run_06_analysis_q1_q4.py       # Run all 28 Q1-Q4 queries + SUM(n) & UNEXPECTED=0 checks
├── run_07_reconcile_q1_q4.py      # Independent raw-CSV pandas reconciliation for Q1-Q4 (69/69 cells + 200x20 window check)
├── build_charts.py                # Generate 5 PNG charts w/ 95% CIs -> docs/charts/
├── sql/
│   ├── 00_load.sql
│   ├── 01_profile.sql
│   ├── 02_applicant_base.sql
│   ├── 05_installments_agg.sql
│   └── 06_analysis_q1_q4.sql
├── docs/
│   ├── data_dictionary.md
│   ├── metric_definitions.md      # Locked §1-§6 + exploratory §7
│   ├── trap_register.md
│   ├── memo.md                    # One-page stakeholder memo
│   └── charts/                    # 5 publication-grade PNG charts
├── notebooks/
│   └── analysis.ipynb             # Interactive chart & verification notebook
├── logs/
│   ├── reconciliation_log.md
│   ├── profile_output.txt
│   └── analysis_q1_q4_output.txt
├── decisions.md                   # Complete D-01..D-32 decision log
└── flow.md                        # Pipeline & logic flow diagrams
```
