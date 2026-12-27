# Metric Definitions

> **Status: LOCKED (signed off 2026-12-22 — Day 1 complete).**
> Per `AGENTS.md`, **never change a locked definition without asking.** All metrics are descriptive and scoped strictly to already-approved applicants in `application_train` (`n = 307,511`).

---

## 1. Study Population & Default Rate

- **Baseline population:** `application_train` (`307,511` rows, 1 row per `SK_ID_CURR`). Every join must assert `COUNT(*) = 307,511`.
- **Timing / causality property:** Every history date field in `bureau`, `previous_application`, and `installments_payments` is stored as negative days relative to the application date (e.g., `DAYS_INSTALMENT`: `-2,922` to `-1`; `DAYS_CREDIT`: `-2,922` to `0`; `DAYS_DECISION`: `-2,922` to `-1`). All history therefore **precedes** the studied loan — supporting phrasing like *"prior behavior is associated with default"* without look-ahead leakage (still associations, never causal).
- **Selection-bias scope:** Every row represents a loan already approved and funded; rejected applicants have no repayment outcome here (no reject inference possible). Every finding is phrased as an association among already-approved applicants.
- **Default indicator:** `TARGET = 1` means default; `TARGET = 0` means non-default (`0` NULLs).
- **Default rate** for any segment `S`:
  `default_rate(S) = COUNT(*) FILTER (WHERE TARGET = 1) / COUNT(*)` within `S`.
  - Baseline overall default rate: **`24,825 / 307,511 = 8.0729%`**.
  - Always report sample size `n` and `n_defaults` beside every rate. Flag small segments (e.g., `n < 100`) as noisy.
- **Protected / regulated attributes:** `CODE_GENDER` and similar protected attributes are **excluded from all recommendations and policy rules**. **Age (`DAYS_BIRTH` / `age_band`) policy decision (2026-12-22):** In US consumer lending, age is generally also a regulated attribute (compliance flag, not legal advice). Therefore, age is reported **strictly as a descriptive portfolio breakdown** — labeled *"not proposed as an underwriting rule"* in the memo — and all stakeholder recommendations are grounded solely in **behavior** (prior refusals, bureau delinquency, installment payment history).

---

## 2. Applicant Demographics, Bands & Placeholder Treatment

### Age (`DAYS_BIRTH`)
- `AGE_YEARS = -DAYS_BIRTH / 365.25` (observed range in `application_train`: `20.50` to `69.07`, `0` NULLs).
- **Age bands (10-year half-open intervals, zero boundary overlap):**
  - `20–29`: `[20, 30)`
  - `30–39`: `[30, 40)`
  - `40–49`: `[40, 50)`
  - `50–59`: `[50, 60)`
  - `60+`: `>= 60`

### Income (`AMT_INCOME_TOTAL`) — Income bands from `QUANTILE_CONT` quintile cut-points (NOT `NTILE(5)`)
- **Labeling caveat (for memo & charts):** Do **not** call these "quintiles" or "equal fifths" — band sizes span **`35,453` to `85,756`** because many applicants share round incomes (e.g., `135,000`, `225,000`). Call them **"income bands from quintile cut-points"**.
- **Why not `NTILE(5)`:** `NTILE(5)` splits ties arbitrarily across adjacent bands.
- **Why quintile cut-points instead of fixed equal-width bins:** Extreme right skew — max `AMT_INCOME_TOTAL = 117,000,000` (`SK_ID_CURR = 114967`, `TARGET = 1`) vs. median `147,150` and p99 `472,500`.
- **Rule:** Compute the four cut-points with `QUANTILE_CONT` across `application_train` (`0` NULLs) and assign bands by threshold so identical incomes always land in the same band.
- **Verified cut-points and resulting counts** (`SUM = 307,511`):

| Band | Threshold Rule | Min | Max | `n_applicants` |
|---|---|---:|---:|---:|
| `B1` | `<= 99,000` (`p20`) | 25,650.0 | 99,000.0 | 63,671 |
| `B2` | `> 99,000 AND <= 135,000` (`p40`) | 99,031.5 | 135,000.0 | 85,756 |
| `B3` | `> 135,000 AND <= 162,000` (`p60`) | 135,256.5 | 162,000.0 | 35,453 |
| `B4` | `> 162,000 AND <= 225,000` (`p80`) | 162,279.0 | 225,000.0 | 75,513 |
| `B5` | `> 225,000` | 225,112.5 | 117,000,000.0 | 47,118 |

*(Unequal band sizes reflect genuine clustering at round incomes `135,000` and `225,000` — documented here and logged in `logs/reconciliation_log.md`.)*

### Employment-Days Placeholder (`DAYS_EMPLOYED`)
- `DAYS_EMPLOYED = 365243` (`55,374` rows, `18.0072%` of train; `2,990` defaults = `5.3996%`, all `Pensioner` [`55,352`] or `Unemployed` [`22`]) is a sentinel placeholder, not ~1,000 years of future employment.
- **Treatment:**
  - `days_employed_clean = CASE WHEN DAYS_EMPLOYED = 365243 THEN NULL ELSE DAYS_EMPLOYED END`
  - `is_days_employed_placeholder = (DAYS_EMPLOYED = 365243)`
  - Keep placeholder rows as their **own named segment** in analysis (never silently drop them or average `365243` into tenure stats).
- Note: `2` rows have `DAYS_EMPLOYED = 0` (`1` default = `50.00%` — tiny sample, note explicitly if segmented).

### Junk / Rare Categoricals (locked)
- `ORGANIZATION_TYPE = 'XNA'` (`55,374` rows): verified **exact 1:1 overlap** with `DAYS_EMPLOYED = 365243` (`55,374` both true, `252,137` both false, `0` mismatches). Keep visible; do not double-interpret as a separate employment anomaly.
- `NAME_FAMILY_STATUS = 'Unknown'` (`2` rows) and rare `NAME_INCOME_TYPE` categories (`Unemployed` `22`, `Student` `18`, `Businessman` `10`, `Maternity leave` `5`): keep visible, do not merge silently, flag small sample sizes (`n < 100`).

---

## 3. External Credit History (`bureau`)

Coverage (computed outward from `application_train` via `EXISTS`, cross-checked against full-table `305,811` distinct `SK_ID_CURR`):
- **With bureau file:** `263,491` train applicants (`7.7301%` default rate, `20,368` defaults).
- **No bureau file:** `44,020` train applicants (`10.1249%` default rate, `4,457` defaults).
- **Non-train bureau IDs (excluded):** `42,320` (`263,491 + 42,320 = 305,811`).

### Primary "Overdue Account" Definition
- **Primary:** **`CREDIT_DAY_OVERDUE > 0`** on a `bureau` row (**currently overdue** at application time; `0` NULLs at record level). Only **`3,397` / `307,511` (`1.10%`)** of train applicants are flagged — **say plainly in the memo that current overdue is rare.**
- **Three-bucket bureau history status (missing ≠ zero; renamed to reflect "currently overdue"):**
  1. `no_bureau_file` — applicant has no row in `bureau` (`n = 44,020`, `4,457` defaults, **`10.1249%`**).
  2. `file_not_currently_overdue` — applicant has >= 1 row in `bureau` and **0** rows with `CREDIT_DAY_OVERDUE > 0` (`n = 260,094`, `19,828` defaults, **`7.6234%`**). **Important:** this bucket includes applicants who were overdue in the past but are not currently overdue.
  3. `file_currently_overdue` — applicant has >= 1 row in `bureau` with `CREDIT_DAY_OVERDUE > 0` (`n = 3,397`, `540` defaults, **`15.8964%`**).
- `COALESCE(..., 0)` is allowed **only** for counts within the `has_bureau_file` population; never convert a missing file into `0`.

### Overdue Account Count Bands (Q2, checked against actual cell sizes)
Verified counts under primary `CREDIT_DAY_OVERDUE > 0` (`SUM = 307,511`, `24,825` defaults):

| Band | `n_applicants` | `n_defaults` | `default_rate_pct` | Cell-size note |
|---|---:|---:|---:|---|
| `no_bureau_file` | 44,020 | 4,457 | 10.1249% | Large |
| `0` (`file_not_currently_overdue`) | 260,094 | 19,828 | 7.6234% | Large (includes past overdue) |
| `1` | 3,177 | 460 | 14.4791% | Adequate |
| `2–3` | 201 | 67 | 33.3333% | Small — interpret cautiously |
| `4+` | 19 | 13 | 68.4211% | **Tiny (`n = 19`) — noisy** |

- **Practical Q2 decision (small-cell caveat):** Do **not** over-read `2–3` (`n = 201`, `33.33%`) or `4+` (`n = 19`, `68.42%`) — those rates are noisy. Report **`2+` collapsed (`n = 220`, `80` defaults, `36.36%`)** as the headline band in charts/memo, and show the `2–3` / `4+` split only in an appendix/footnote labeled as small-sample.

### Sensitivity Definitions (for "definitions change the conclusion")
Compare the primary definition against these two alternatives side by side:
1. **`AMT_CREDIT_SUM_OVERDUE > 0`** — `0` NULLs; flags `3,334` train applicants (`16.1968%` default rate).
2. **`AMT_CREDIT_MAX_OVERDUE > 0`** — historical max overdue amount; **`1,124,488` NULLs at record level (`65.51%`)**. Flags `70,440` train applicants (`9.4960%` default rate).
   - **Critical NULL rule:** A `NULL` in `AMT_CREDIT_MAX_OVERDUE` means **unknown**, **not zero**. Because **`96,171`** applicants have *partial* NULLs with zero positive among non-NULL records (and only **`17,275`** have *all* records verified zero), evaluate Sensitivity 2 as a **5-bucket split** (`no_bureau_file` / `ever_max_overdue_gt0` / `all_null_unknown` [`79,605`] / `partial_null_no_positive` [`96,171`] / `all_records_verified_zero` [`17,275`]).

---

## 4. Previous Applications (`previous_application`)

Coverage (`EXISTS` from `application_train`, cross-checked against `338,857` full-table distinct `SK_ID_CURR`):
- **With previous application:** `291,057` train applicants.
- **No previous application:** `16,454` train applicants (kept as its **own bucket**, never merged with "previous, none refused").
- **Non-train IDs (excluded):** `47,800` (`291,057 + 47,800 = 338,857`).

### Outcome Buckets (Q3, locked)
- Three mutually-exclusive applicant buckets (missing ≠ zero):
  1. `no_previous_application` — applicant has no row in `previous_application` (`n = 16,454`).
  2. `has_prev_no_refusal` — applicant has >= 1 row and `0` rows with `NAME_CONTRACT_STATUS = 'Refused'`.
  3. `has_prev_any_refusal` — applicant has >= 1 row with `NAME_CONTRACT_STATUS = 'Refused'`.
- Track counts separately for `Approved`, `Refused`, `Canceled`, and `Unused offer`.
- **Date placeholders:** `365243` appears in `DAYS_FIRST_DRAWING` (`934,444`), `DAYS_TERMINATION` (`225,913`), `DAYS_LAST_DUE` (`211,221`), `DAYS_LAST_DUE_1ST_VERSION` (`93,864`), and `DAYS_FIRST_DUE` (`40,645`). Set to `NULL` with flag if any of these columns are used.
- **Junk codes:** `CODE_REJECT_REASON = 'XAP'` (`1,353,093`, not applicable) and `'XNA'` (`5,244`); `NAME_CONTRACT_TYPE = 'XNA'` (`346`); `NAME_CLIENT_TYPE = 'XNA'` (`1,941`).

---

## 5. Installments & Delinquency (`installments_payments`)

Coverage (`EXISTS` from `application_train`, cross-checked against `339,587` full-table distinct `SK_ID_CURR`):
- **With installment history:** `291,643` train applicants.
- **No installment history:** `15,868` train applicants (kept as its **own category**, never turned into `0` DPD or `0%` late).
- **Non-train IDs (excluded):** `47,944` (`291,643 + 47,944 = 339,587`).

### Unit of Analysis: Version-Aware Collapse to `(SK_ID_PREV, NUM_INSTALMENT_NUMBER)`
One installment = **`(SK_ID_PREV, NUM_INSTALMENT_NUMBER)`** (`13,605,401` raw rows → `12,951,918` versioned rows → **`12,861,994` collapsed installments**), built in **two steps**:

1. **Step 1 — Collapse split payments within each version** (`GROUP BY SK_ID_PREV, NUM_INSTALMENT_NUMBER, NUM_INSTALMENT_VERSION`):
   - `v_due_date = MIN(DAYS_INSTALMENT)`
   - `v_last_pay_date = MAX(DAYS_ENTRY_PAYMENT)`
   - `v_inst_amt = MAX(AMT_INSTALMENT)`
   - `v_total_paid = SUM(AMT_PAYMENT)`
   - `v_null_rows = COUNT(*) FILTER (WHERE DAYS_ENTRY_PAYMENT IS NULL OR AMT_PAYMENT IS NULL)`
2. **Step 2 — Roll up across versions** (`GROUP BY SK_ID_PREV, NUM_INSTALMENT_NUMBER`):
   - `due_date = MIN(v_due_date)`
   - `completion_date = MAX(v_last_pay_date)`
   - `inst_amt = SUM(v_inst_amt)` *(sums split scheduled amounts across distinct versions)*
   - `total_paid`: if `COUNT(*) > 1 AND COUNT(v_total_paid) > 1 AND MAX(v_total_paid) - MIN(v_total_paid) < 0.01 AND MAX(v_last_pay_date) = MIN(v_last_pay_date)`, deduplicate to `MAX(v_total_paid)`; otherwise `SUM(v_total_paid)`.
   - `n_null_rows = SUM(v_null_rows)`, `n_non_null_versions = COUNT(*) FILTER (WHERE v_total_paid IS NOT NULL)`.

**Why (verified by `D-15`):** In **`89,593` of `89,594` (`99.9989%`)** same-payment multi-version pairs, Home Credit split **`AMT_INSTALMENT`** across two schedule versions (`amt_old + amt_new = single payment`) while **repeating the single `AMT_PAYMENT`** on both rows.
- Keeping `NUM_INSTALMENT_VERSION` in the unit double-counted `~89.6k` events and created **`179,407` fake "overpaid" installments**.
- Naive `(SK_ID_PREV, NUM_INSTALMENT_NUMBER)` with `SUM(AMT_PAYMENT)` and `MAX(AMT_INSTALMENT)` doubled the cash paid and dropped half the scheduled amount.

**Validation check (2026-12-22):**
- Across all `89,897` multi-version installments (`15` contain a NULL row): **`89,863` / `89,882` non-NULL (`99.9789%`)** match `|inst_amt - total_paid| < 0.01` (`99.9622%` of all `89,897`). Only **`19`** non-NULL multi-version installments (`0.021%`, `3` underpaid / `16` overpaid) mismatch — sample rows show 3-version installments where the simple `MAX - MIN < 0.01` check did not trigger deduplication (noted in `docs/trap_register.md`; negligible impact on `12.86M` installments).
- Recomputed `n_overpaid` dropped from **`179,407`** (versioned unit) to **`17`** (collapsed unit — **99.99% were double-count artifacts!**).

### DPD Definition
- `DPD = completion_date - due_date` (positive = paid after due date).
- **On time:** `DPD <= 0`.
- **Late:** `DPD > 0`.

### Special-Case Handling Rules (recomputed on validated collapsed unit `12,861,994`)
| Case | Verified Count (new collapsed unit) | Old Versioned Unit | Rule |
|---|---:|---:|---|
| **NULL payments — all NULL** (`n_non_null_versions = 0`) | `2,890` | `2,905` *(+ `1` mixed NULL/non-NULL key = `2,891` with any NULL row)* | **Cannot compute numeric DPD (never convert to `0`).** Default-rate check proved these **`1,075` train applicants default at `18.1395%`** (vs. `8.1499%` for `history_no_null_inst` — **more than 2.2×!**). Keep **`has_null_payment_flag`** and count `n_no_payment_recorded`, and **report both ways** (with and without flagging/separating this group) rather than silently excluding it. |
| **Zero-amount installments** (`inst_amt = 0`) | `264` | `266` (`290` raw rows) | **Exclude from share-late denominator** (nothing was due). Count separately as `n_zero_amt_inst`. |
| **Overpaid installments** (no NULLs, `inst_amt > 0`, `total_paid > inst_amt + 0.01`) | **`17`** | `179,407` (`179,397` raw rows) | Confirmed double-count artifact on old unit; keep in DPD normally (`16` are 3-version edge cases). |
| **Short-paid installments** (no NULLs, `inst_amt > 0`, `total_paid < inst_amt - 0.01`) | `2,934` (`607` also `DPD > 0`; `72` also `DPD >= 60`) | `2,934` | **Flag as `is_short_paid`.** Default-rate check proved these borrowers are **nearly 2x riskier** (`15.68%` vs. `8.12%` — see below), so **do NOT silently drop them**: **include them in DPD measures (flagged) AND report a sensitivity check excluding them ("both ways").** |

**Short-paid applicant default rate check (`application_train`, `SUM = 307,511`):**
| `short_paid_status` | `n_applicants` | `n_defaults` | `default_rate_pct` |
|---|---:|---:|---:|
| `history_has_short_paid` (`>= 1` short-paid) | 2,488 | 390 | **15.6752%** |
| `history_no_short_paid` | 289,155 | 23,486 | **8.1223%** |
| `no_installment_history` | 15,868 | 949 | **5.9806%** |

**NULL-payment applicant default rate check (`application_train`, `SUM = 307,511`):**
| `null_pay_status` | `n_applicants` | `n_defaults` | `default_rate_pct` |
|---|---:|---:|---:|
| `history_has_all_null_inst` (`>= 1` all-NULL inst) | 1,075 | 195 | **18.1395%** |
| `history_no_null_inst` | 290,568 | 23,681 | **8.1499%** |
| `no_installment_history` | 15,868 | 949 | **5.9806%** |

*(Zero applicants fell into `history_only_mixed_null_inst`. Because every `DAYS_INSTALMENT` precedes the application date [`-2,922` to `-1`], "no payment recorded" is associated with sharply elevated default risk — `18.14%` vs. `8.15%`. Do not silently exclude it.)*

> **Cross-table "no history" caveat (do NOT generalize in the memo):** `no_installment_history` has the **lowest** default rate (`5.9806%`, `n = 15,868`), while `no_bureau_file` has a **higher** default rate (`10.1249%`, `n = 44,020`) than `has_bureau_file` (`7.7301%`, `n = 263,491`). **"No history" does not mean "risky" everywhere** — do not claim that in the memo, and do not speculate on *why* until investigated.

### DPD Buckets
| Bucket | Rule |
|---|---|
| `no_history` | No row in `installments_payments` (`15,868` train applicants) |
| `no_dpd_eligible_installments` | Has rows, but 0 eligible after excluding NULL / zero-amount |
| `on_time` | `DPD <= 0` |
| `1–30` | `DPD BETWEEN 1 AND 30` |
| `31–59` | `DPD BETWEEN 31 AND 59` |
| `60+` | `DPD >= 60` *(aligned with "count of 60+ DPD events")* |

### Four Delinquency Measures (Q4 — Definition Sensitivity)
Computed per `SK_ID_CURR` over valid installments (no NULL payment row, `inst_amt > 0`), **primary = including short-paid installments (flagged)**, **sensitivity = excluding short-paid installments**:
1. **Worst-ever DPD:** `MAX(DPD)`.
2. **Count of 60+ DPD events:** `COUNT(*) FILTER (WHERE DPD >= 60)`.
3. **Share of installments paid late:** `COUNT(*) FILTER (WHERE DPD > 0) / COUNT(*)`.
4. **Recent-`N` window (`N = 12`, judgment call):** Same three measures over each applicant's **last 12 eligible installments ordered by `due_date DESC`** (deterministic tie-break: `SK_ID_PREV DESC, NUM_INSTALMENT_NUMBER DESC`).
   - **Why `N = 12` (judgment call):** Approximates one year of monthly repayment behavior — recent enough to drop stale early-history slips, wide enough to avoid hinging on a single payment. If fewer than 12 eligible installments exist, use all available and record `n_recent_inst_used`.

---

## 6. Sign-Off Checklist (LOCKED 2026-12-22)

- [x] Bureau `file_not_currently_overdue` renamed; count bands checked (`2+` headline `n = 220`, `36.36%`; `2–3` `n = 201` and `4+` `n = 19` flagged noisy / footnote only).
- [x] Short-paid default rate verified (`15.68%` vs. `8.12%`); included in DPD (flagged) with sensitivity check excluding them.
- [x] NULL-payment default rate verified (`18.14%`, `n = 1,075` vs. `8.15%`, `n = 290,568`); kept flagged (`has_null_payment_flag`, `n_no_payment_recorded`) and reported both ways (never converted to `0`).
- [x] Income bands from `QUANTILE_CONT` quintile cut-points logged (`99k / 135k / 162k / 225k`; labeled **"income bands from quintile cut-points"**, not equal fifths; sizes `35,453`–`85,756`).
- [x] Cross-table "no history" caveat recorded (`no_installment_history = 5.98%` vs. `no_bureau_file = 10.12%`; do not say "no history = risky" and do not guess why before checking).
- [x] Installment unit updated to version-aware `(SK_ID_PREV, NUM_INSTALMENT_NUMBER)` collapse and validated (`99.98%` non-NULL multi-version match; `overpaid` `179,407` → `17`).
- [x] `AMT_CREDIT_MAX_OVERDUE` 4th `unknown` bucket (`n = 79,605` all-NULL), `60+` boundary (`DPD >= 60`; buckets `on_time`, `1–30`, `31–59`, `60+`), `N = 12` recent-N window (judgment call), 10-year half-open age bands (`[20,30)` … `>=60`), and `DAYS_EMPLOYED = 365243` → `NULL` + flag + own segment all locked.

---

## 7. Exploratory / Post-Lock Additions *(clearly labeled — NOT part of original §1–§6 lock)*

Added after inspecting Day 2 `applicant_base` outputs (`D-20` / `D-21`). Treat as **exploratory** in the memo and charts.

### 7.1 Combined 3 Red Flags (`red_flag_status` — EXPLORATORY)
Combines the three narrow high-rate indicators observed in §3 & §5:
1. `bureau_curr_overdue_cnt > 0` (`n = 3,397`)
2. `inst_short_paid_cnt > 0` (`n = 2,488`)
3. `inst_no_payment_cnt > 0` (`n = 1,075`)

- **Clean comparison rule:** Do **not** compare `any_red_flag` solely against `has_any_red_flag = FALSE`, because `COALESCE(..., FALSE)` pools **`44,020` no-bureau-file applicants (`10.12%` default rate)** and `15,868` no-installment-history applicants into the comparison group. Use **`red_flag_status`** (three mutually-exclusive buckets):
  - `any_red_flag`: at least one of the three known flags is `TRUE`.
  - `complete_history_no_flag`: has **both** a `bureau` record and `installments_payments` history, and **0** flags.
  - `incomplete_history_no_flag`: missing `bureau` and/or `installments_payments` history, and **0** observed flags on whichever history exists.
- Always report `complete_history_no_flag` alongside the pooled `FALSE` comparison.

### 7.2 Refusal Share (`refusal_share` — EXPLORATORY cut-points)
- **Exact definition:**
  - `refusal_share = prev_refused_cnt / prev_app_cnt` (computed **only** where `prev_app_cnt > 0`; `no_previous_application` stays a separate bucket).
  - **Denominator includes ALL previous applications:** `Approved` + `Refused` + `Canceled` + `Unused offer`. *(Sensitivity alternative: `prev_refused_cnt / (prev_approved_cnt + prev_refused_cnt)` — reported in `D-21` checks for transparency.)*
- **Cut-points (`0%`, `(0%, 25%]`, `(25%, 50%]`, `(50%, 100%)`, `100%`) are EXPLORATORY:** chosen **after** looking at the data. Validate pattern stability via a split-half check (two random halves of `application_train`).

### 7.3 Five-Day Grace Period (`DPD > 5` — EXPLORATORY, pre-registered before Q4)
- **Locked rule unchanged:** §5 still defines late as `DPD > 0`.
- **Exploratory alternative:** Because `155,044 / 291,632` eligible applicants (`53.2%`) were late at least once under `DPD > 0`, define `is_late_dpd5 = (dpd > 5)` as a **separate exploratory sensitivity** computed directly from `installments_collapsed` in `Q4.10` (`share_late_dpd5` with the same `0%`, `(0%, 10%]`, `(10%, 25%]`, `> 25%` bands).

### 7.4 Installment-Volume Bands (pre-specified for `Q4.9` confound check)
- `inst_cnt_band` over `n_elig_incl_sp` (arbitrary pre-specified cut-points): `1–12`, `13–36`, `37–100`, `100+` (and unified `1–12`, `13–36`, `37+` in Chart 5 so `Q4.9` and `Q4.11` share identical edges with `≥ 110` defaults in every cell). Controls for the mechanical fact that longer installment histories create more opportunities to record at least one `60+` DPD slip.

### 7.5 Combined Two-Tier Review Queue — Faithful Union Including Red Flags (EXPLORATORY)
- **Construct (updated in `D-30` to match the memo definition identically):** Combines `refusal_share ∈ (25%, 100%)` (§7.2, exploratory cut-points), `share_late_incl_sp > 25%` (§5, judgment-call cut-point), and `red_flag_status = 'any_red_flag'` (§7.1):
  - **Tier 1 (priority pilot — union):** `(both broad signals) OR (any of the 3 red flags)` (`n = 13,316`, `4.33%` of train, `2,060` defaults, `15.47% ± 0.61 pp`, `1.92×` lift, `8.30%` of defaults, `+3.97 pp` over random, **`6.5` files reviewed per default** vs. `12.4` random). Components: `349` both-broad + red flag (`24.64%`), `6,863` both-broad only (`15.17%`), `2,068` single-broad + red flag (`19.97%`), `4,036` red-flag only outside both broad signals (`12.88%`). *(Note: the two-signal-only intersection plotted separately in Chart 1 is `349 + 6,863 = 7,212`, `15.63% ± 0.84 pp`, `1.94×`, `4.54%` of defaults — same frontier as the 3 red flags [`6,453`, `15.79%`, `1.96×`, `4.10%`].)*
  - **Tier 2 (monitoring / later expansion — single broad signal, no red flag):** `(refusal 25–99% OR share late >25%) AND NOT Tier 1` (`n = 66,903`, `21.76%` of train, `7,595` defaults, `11.35% ± 0.24 pp`, `1.41×` lift, `30.59%` of defaults, `+8.84 pp` over random, **`8.8` files/default**). Sub-cells: `43,979` refusal-only non-late (`11.55%`), `172` refusal-only no-eligible (`8.72%`), `18,126` zero-refusal late-only (`11.16%`), `4,432` other-refusal late-only (`10.33%`), `194` no-prior-app late-only (`10.31%`).
  - **Combined Queue (Tier 1 + Tier 2, expansion ceiling):** `n = 80,219` (`26.09%` of train), `9,655` defaults (`38.89%` of defaults), `12.04% ± 0.23 pp` (`1.49×` lift, **`+12.81 pp` gain over random review**, **`8.3` files/default**), vs. **Rest of train** `n = 227,292` (`73.91%`), `15,170` defaults (`61.11%`), `6.67% ± 0.10 pp` (**`15.0` files/default**).
- **Optimism, split-half & treatment-effect caveat:** Because Tier 1 merges post-hoc/exploratory thresholds on the full sample, treat rates as in-sample and optimistic. On two random halves (`seed=42`, sampling-noise check only — does **not** validate cut-point choice): Tier 1 rate `15.62%` vs. `15.32%` (`|Δ| = 0.29 pp`; reach `8.33%` vs. `8.27%`), combined queue rate `11.98%` vs. `12.10%` (`|Δ| = 0.12 pp`; reach `38.40%` vs. `39.39%`, `|Δ| = 0.99 pp`). **No treatment effect:** the data shows who defaults, not whether manual review prevents defaults.
