
## Baseline load (2026-11-19 06:59)

| table | rows | key checked | distinct keys | duplicate keys | distinct SK_ID_CURR |
|---|---:|---|---:|---:|---:|
| application_train | 307511 | SK_ID_CURR | 307511 | 0 | 307511 |
| bureau | 1716428 | SK_ID_BUREAU | 1716428 | 0 | 305811 |
| previous_application | 1670214 | SK_ID_PREV | 1670214 | 0 | 338857 |
| installments_payments | 13605401 | SK_ID_PREV, NUM_INSTALMENT_NUMBER | 12861994 | 730634 | 339587 |

Applicant baseline: 307511 rows (application_train). All join assertions compare against this.

## Profiling check — sql/01_profile.sql (2026-12-21 23:31)

Full query output saved to `logs/profile_output.txt` (23 queries, read-only against `home_credit.duckdb`).

| check | expected | observed | match | notes |
|---|---:|---:|---|---|
| application_train rows | 307511 | 307511 | yes | Baseline intact; 0 duplicate SK_ID_CURR |
| application_train TARGET = 1 | — | 24825 (8.0729%) | baseline | TARGET = 0: 282686 (91.9271%), 0 NULLs |
| bureau rows | 1716428 | 1716428 | yes | 0 dup SK_ID_BUREAU; 263491 match train, 44020 train w/o bureau, 42320 child-only |
| previous_application rows | 1670214 | 1670214 | yes | 0 dup SK_ID_PREV; 291057 match train, 16454 train w/o prev app, 47800 child-only |
| installments_payments rows | 13605401 | 13605401 | yes | 730634 dup (SK_ID_PREV, NUM_INSTALMENT_NUMBER) groups; 291643 match train, 15868 train w/o inst, 47944 child-only |
| DAYS_EMPLOYED = 365243 | — | 55374 (18.0072%) | flagged | 2990 defaults (5.3996%) vs 8.6596% for normal negative rows (n=252135); 55352 Pensioner + 22 Unemployed |
| installments dup key diagnosis | — | 730634 groups | flagged | 640503 groups sum to MAX(AMT_INSTALMENT) (split payments); 89897 differ in version; 303 differ in due date |

## 2026-12-22: Correction, bureau coverage
- Earlier entry claimed ~1,700 train applicants have no bureau file. This was wrong. *(Note: the repo's `2026-12-21` profiling check already recorded the true counts below; no `~1,700` string was found in the repo files, so this entry documents the correction against the naive `307,511 - 305,811 = 1,700` subtraction.)*
- Cause: 305,811 is the distinct applicant count of the WHOLE bureau table, which also includes applicants not in application_train. It is not a train count.
- Correct (checked with EXISTS against application_train):
  - with bureau record: 263,491
  - without bureau record: 44,020
  - total: 307,511 (matches baseline)
- Cross-check: 263,491 + 42,320 = 305,811 (matches).

## 2026-12-22: Bureau presence default rates & remaining table coverage (`EXISTS`)

1. **`TARGET = 1` rate by bureau presence** (baseline `application_train`, `n = 307,511`, no interpretation recorded yet):

| bureau_status | n_applicants | n_defaults | default_rate_pct |
|---|---:|---:|---:|
| with_bureau | 263,491 | 20,368 | 7.7301% |
| without_bureau | 44,020 | 4,457 | 10.1249% |
| **Total (check)** | **307,511** | **24,825** | **8.0729%** |

2. **Coverage counts via `EXISTS` from `application_train`** (with full-table cross-check):

| child_table | train_applicants | with_record | without_record | full_table_distinct | not_in_train | cross-check |
|---|---:|---:|---:|---:|---:|---|
| previous_application | 307,511 | 291,057 | 16,454 | 338,857 | 47,800 | 291,057 + 47,800 = 338,857 (matches) |
| installments_payments | 307,511 | 291,643 | 15,868 | 339,587 | 47,944 | 291,643 + 47,944 = 339,587 (matches) |

## 2026-12-22: `installments_payments` duplicate-key & NULL-payment diagnostic

- Exact identical rows across all 7 columns (incl. NULLs): **0 groups, 0 extra rows**.
- Mutually-exclusive breakdown of all **730,634** duplicate `(SK_ID_PREV, NUM_INSTALMENT_NUMBER)` groups (**1,474,041** rows; **143,781** train applicants across **266,814** `SK_ID_PREV`):

| dup_category | n_groups | n_rows | groups where SUM(AMT_PAYMENT) ≈ MAX(AMT_INSTALMENT) |
|---|---:|---:|---:|
| 2_contains_null_payment_row | 15 | 30 | 0 |
| 3_diff_version_incl_restructure | 89,882 | 180,059 | 0 |
| 4_same_version_split_or_diff_payment | 640,737 | 1,293,952 | 640,503 |
| **Total (check)** | **730,634** | **1,474,041** | **640,503** |

- NULL payment rows (`DAYS_ENTRY_PAYMENT` or `AMT_PAYMENT` IS NULL): **2,905** rows (**100%** have both NULL), covering **1,249** distinct `SK_ID_CURR` (**1,075** in `application_train`):
  - **2,876** alone on a unique `(SK_ID_PREV, NUM_INSTALMENT_NUMBER)` key
  - **28** paired only with another NULL row (14 groups)
  - **1** paired with a non-NULL payment row (1 group)

## 2026-12-22: `sql/01_profile.sql` fixes (`Q3.2`, `Q3.3`, `Q5.5`)

Re-ran `python run_01_profile.py` (read-only; refreshed `logs/profile_output.txt`, 23 queries, exit code 0).

- **`Q3.2`:** Added `n_null`, `pct_null`, and `pct_gt_zero_non_null`. `AMT_CREDIT_MAX_OVERDUE` has `1,124,488` NULLs (`65.51%`, unknown ≠ zero) and `121,290` rows `> 0` (`20.49%` of `591,940` non-NULL rows). `CREDIT_DAY_OVERDUE` and `AMT_CREDIT_SUM_OVERDUE` have `0` NULLs (`4,217` and `4,158` rows `> 0`).
- **`Q3.3`:** Added `n_defaults` and `default_rate_pct` for `file_status` and each bureau overdue signal (plus all-NULL `AMT_CREDIT_MAX_OVERDUE`):
  - `has_bureau_file`: `n = 263,491`, `20,368` defaults (`7.7301%`); `no_bureau_file`: `n = 44,020`, `4,457` defaults (`10.1249%`).
  - Within `has_bureau_file`: `CREDIT_DAY_OVERDUE > 0` (`n = 3,397`, `15.8964%`); `AMT_CREDIT_SUM_OVERDUE > 0` (`n = 3,334`, `16.1968%`); `AMT_CREDIT_MAX_OVERDUE > 0` (`n = 70,440`, `9.4960%`); `AMT_CREDIT_MAX_OVERDUE` all-NULL (`n = 79,605`, `7.4681%`).
- **`Q5.5`:** Removed misleading row-level `n_underpaid_rows` (`1,295,493` rows) and collapsed to `(SK_ID_PREV, NUM_INSTALMENT_NUMBER, NUM_INSTALMENT_VERSION)` (`12,951,918` versioned installments): `n_underpaid_inst = 2,934`, `n_zero_total_paid = 2` (was `1,440` rows), `n_overpaid_inst = 179,407`, `n_late_inst = 1,103,475`, `n_dpd_60plus_inst = 15,835`, `n_inst_with_null_payment = 2,905`, `n_zero_amt_inst = 266`.

## 2026-12-22: Multi-version installment pair mechanism verified

- Self-join of versioned `(SK_ID_PREV, NUM_INSTALMENT_NUMBER, NUM_INSTALMENT_VERSION)` pairs (`a.ver < b.ver`):
  - `version_pairs = 89,951` (slightly > `89,897` multi-version installments because some have 3+ versions).
  - `same_total_paid` (within `0.01`): `89,603`; `same_last_pay_date`: `89,653`; `looks_like_same_payment` (both): **`89,595` (99.60%)**.
- Among the `89,603` `same_total_paid` pairs:
  - `matches_old_only = 7`, `matches_new_only = 0`, `matches_both = 2`, **`matches_neither = 89,594` (99.99%)**.
- Among the `89,594` `matches_neither` pairs:
  - **`paid_eq_sum_of_inst_amts` (`|paid_old - (amt_old + amt_new)| < 0.01`) = `89,593` (99.9989%)**.
  - `paid_gt_both_inst_amts = 89,594`, `paid_lt_both_inst_amts = 0`, `ver_old_is_0 = 0` (`ver_1_to_2 = 48,509`, `ver_2_to_3 = 1,545`).
- Confirmed on 5 sample pairs (`SK_ID_PREV = 1000049, 1000081, 1000109, 1000117`): Home Credit splits **`AMT_INSTALMENT`** across the two versions (`amt_old + amt_new = single payment`) while **repeating the single `AMT_PAYMENT`** on both version rows.
- Pending user decision: revise `docs/metric_definitions.md` §5 unit of analysis from versioned installment to `(SK_ID_PREV, NUM_INSTALMENT_NUMBER)` with version-aware amount/payment collapse.

## 2026-12-22: Definition-fix checks & version-aware installment collapse validation

1. **Bureau currently-overdue count bands (`CREDIT_DAY_OVERDUE > 0`, `application_train`, `SUM = 307,511`, `24,825` defaults):**
   - `no_bureau_file`: `n = 44,020`, `4,457` defaults (`10.1249%`)
   - `0` (`file_not_currently_overdue`): `n = 260,094`, `19,828` defaults (`7.6234%`)
   - `1`: `n = 3,177`, `460` defaults (`14.4791%`)
   - `2–3`: `n = 201`, `67` defaults (`33.3333%`)
   - `4+`: `n = 19`, `13` defaults (`68.4211%` — tiny cell)
2. **Income `QUANTILE_CONT` cut-points (`AMT_INCOME_TOTAL`, `SUM = 307,511`):**
   - `p20 = 99,000.0`, `p40 = 135,000.0`, `p60 = 162,000.0`, `p80 = 225,000.0`
   - Band sizes: `Q1 = 63,671` (`<= 99k`), `Q2 = 85,756` (`(99k, 135k]`), `Q3 = 35,453` (`(135k, 162k]`), `Q4 = 75,513` (`(162k, 225k]`), `Q5 = 47,118` (`> 225k`, max `117,000,000`).
3. **Version-aware collapse validation (`(SK_ID_PREV, NUM_INSTALMENT_NUMBER)`, `12,861,994` installments):**
   - Multi-version installments: `89,897` total (`15` with NULL row; `89,882` non-NULL; `89,580` deduplicated same-payment).
   - `|inst_amt - total_paid| < 0.01`: **`89,863 / 89,882` (`99.9789%`)** of non-NULL multi-version installments (`99.9622%` of all `89,897`). Mismatches: `19` (`3` underpaid, `16` overpaid; sample rows are 3-version installments where `MAX - MIN < 0.01` did not trigger).
4. **Recomputed special-case counts (new collapsed unit vs. old versioned unit):**
   - `total_installments`: `12,861,994` (old: `12,951,918`)
   - `n_all_null_no_payment`: `2,890` (`2,891` with any NULL row; old: `2,905`)
   - `n_zero_amt_inst`: `264` (old: `266`) · `n_zero_total_paid`: `2` (old: `2`)
   - `n_short_paid`: `2,934` (old: `2,934`; `607` also `DPD > 0`, `72` also `DPD >= 60`)
   - `n_overpaid`: **`17`** (old: **`179,407`** — 99.99% were double-count artifacts)
   - `n_late_incl_short_paid`: `1,103,353` · `n_late_excl_short_paid`: `1,102,716` · `n_dpd_60plus_incl_short_paid`: `15,835`
5. **Default rate for train applicants with `>= 1` short-paid installment (new collapsed unit, `SUM = 307,511`):**
   - `history_has_short_paid`: `n = 2,488`, `390` defaults (**`15.6752%`**)
   - `history_no_short_paid`: `n = 289,155`, `23,486` defaults (**`8.1223%`**)
   - `no_installment_history`: `n = 15,868`, `949` defaults (**`5.9806%`**)

## 2026-12-22: Sync `sql/01_profile.sql` `Q5.5` to `D-16` collapse & re-run `run_01_profile.py`

- Updated `Q5.5` in `sql/01_profile.sql` to the two-step version-aware collapse on `(SK_ID_PREV, NUM_INSTALMENT_NUMBER)` matching `docs/metric_definitions.md` §5.
- Re-ran `python run_01_profile.py` (read-only; refreshed `logs/profile_output.txt`, 23 queries, exit code 0).
- Verified exact match with `D-16` validation: `total_installments = 12,861,994`, `n_with_any_null_row = 2,891`, `n_all_null_no_payment = 2,890`, `n_zero_amt_inst = 264`, `n_zero_total_paid = 2`, `n_short_paid_inst = 2,934`, `n_overpaid_inst = 17`, `n_late_incl_short_paid = 1,103,353`, `n_dpd_60plus_incl_short_paid = 15,835`, `n_mv_mismatch_non_null = 19`.









## Day 2, Step 2.1 — `sql/02_applicant_base.sql` (2026-12-22 14:53)

| assertion | expected | observed | status |
|---|---:|---:|---|
| join_1_application_train_plus_bureau_agg | 307511 | 307511 | PASS |
| join_2_plus_prev_app_agg | 307511 | 307511 | PASS |
| join_3_plus_installments_agg | 307511 | 307511 | PASS |
| applicant_base_rows | 307511 | 307511 | PASS |
| applicant_base_distinct_SK_ID_CURR | 307511 | 307511 | PASS |
| applicant_base_total_defaults | 24825 | 24825 | PASS |
| days_employed_placeholder_cnt | 55374 | 55374 | PASS |
| bureau:file_currently_overdue | 3397 | 3397 | PASS |
| bureau:file_not_currently_overdue | 260094 | 260094 | PASS |
| bureau:no_bureau_file | 44020 | 44020 | PASS |
| prev:no_previous_application | 16454 | 16454 | PASS |
| inst:has_installment_history | 291643 | 291643 | PASS |
| inst:no_installment_history | 15868 | 15868 | PASS |
| income:B1_le_99k | 63671 | 63671 | PASS |
| income:B2_99k_135k | 85756 | 85756 | PASS |
| income:B3_135k_162k | 35453 | 35453 | PASS |
| income:B4_162k_225k | 75513 | 75513 | PASS |
| income:B5_gt_225k | 47118 | 47118 | PASS |
| age_bands_sum | 307511 | 307511 | PASS |
| flag:has_null_payment | 1075 | 1075 | PASS |
| flag:has_short_paid | 2488 | 2488 | PASS |
| check_XNA_exact_overlap_365243 | 55374 | 55374 | PASS |

**Overall:** ALL ASSERTIONS PASSED.

**Check A (`ORGANIZATION_TYPE = 'XNA'` vs. `DAYS_EMPLOYED = 365243`):** exact 1:1 overlap (`55,374` both true, `252,137` both false, `0` mismatches).

**Check B (`inst_history_status` × `NAME_CONTRACT_TYPE`, approved applicants only):**

| NAME_CONTRACT_TYPE | inst_history_status | n_applicants | pct_of_contract | n_defaults | default_rate_pct |
|---|---|---:|---:|---:|---:|
| Cash loans | has_installment_history | 265276 | 95.34% | 22398 | 8.4433% |
| Cash loans | no_installment_history | 12956 | 4.66% | 823 | 6.3523% |
| Revolving loans | has_installment_history | 26367 | 90.05% | 1478 | 5.6055% |
| Revolving loans | no_installment_history | 2912 | 9.95% | 126 | 4.3269% |


## Day 2, Step 2.1 — `sql/02_applicant_base.sql` (2026-12-22 15:06)

| assertion | expected | observed | status |
|---|---:|---:|---|
| join_1_application_train_plus_bureau_agg | 307511 | 307511 | PASS |
| join_2_plus_prev_app_agg | 307511 | 307511 | PASS |
| join_3_plus_installments_agg | 307511 | 307511 | PASS |
| applicant_base_rows | 307511 | 307511 | PASS |
| applicant_base_distinct_SK_ID_CURR | 307511 | 307511 | PASS |
| applicant_base_total_defaults | 24825 | 24825 | PASS |
| days_employed_placeholder_cnt | 55374 | 55374 | PASS |
| bureau:file_currently_overdue | 3397 | 3397 | PASS |
| bureau:file_not_currently_overdue | 260094 | 260094 | PASS |
| bureau:no_bureau_file | 44020 | 44020 | PASS |
| prev:no_previous_application | 16454 | 16454 | PASS |
| inst:has_installment_history | 291643 | 291643 | PASS |
| inst:no_installment_history | 15868 | 15868 | PASS |
| income:B1_le_99k | 63671 | 63671 | PASS |
| income:B2_99k_135k | 85756 | 85756 | PASS |
| income:B3_135k_162k | 35453 | 35453 | PASS |
| income:B4_162k_225k | 75513 | 75513 | PASS |
| income:B5_gt_225k | 47118 | 47118 | PASS |
| age_bands_sum | 307511 | 307511 | PASS |
| flag:has_null_payment | 1075 | 1075 | PASS |
| flag:has_short_paid | 2488 | 2488 | PASS |
| check_XNA_exact_overlap_365243 | 55374 | 55374 | PASS |

**Overall:** ALL ASSERTIONS PASSED.

**Check A (`ORGANIZATION_TYPE = 'XNA'` vs. `DAYS_EMPLOYED = 365243`):** exact 1:1 overlap (`55,374` both true, `252,137` both false, `0` mismatches).

**Check B (`inst_history_status` × `NAME_CONTRACT_TYPE`, approved applicants only):**

| NAME_CONTRACT_TYPE | inst_history_status | n_applicants | pct_of_contract | n_defaults | default_rate_pct |
|---|---|---:|---:|---:|---:|
| Cash loans | has_installment_history | 265276 | 95.34% | 22398 | 8.4433% |
| Cash loans | no_installment_history | 12956 | 4.66% | 823 | 6.3523% |
| Revolving loans | has_installment_history | 26367 | 90.05% | 1478 | 5.6055% |
| Revolving loans | no_installment_history | 2912 | 9.95% | 126 | 4.3269% |


## Day 2, Step 2.1 (v2, materialized + non-circular pandas check) — `sql/02_applicant_base.sql` (2026-12-22 15:10)

| assertion | expected | observed | status |
|---|---:|---:|---|
| sk_id_prev_multi_applicant_cnt | 0 | 0 | PASS |
| installments_collapsed_rows | 12861994 | 12861994 | PASS |
| installments_collapsed_dup_keys | 0 | 0 | PASS |
| installments_collapsed_mv_mismatch_non_null | 19 | 19 | PASS |
| join_1_application_train_plus_bureau_agg | 307511 | 307511 | PASS |
| join_2_plus_prev_app_agg | 307511 | 307511 | PASS |
| join_3_plus_installments_collapsed_agg | 307511 | 307511 | PASS |
| applicant_base_rows | 307511 | 307511 | PASS |
| applicant_base_distinct_SK_ID_CURR | 307511 | 307511 | PASS |
| applicant_base_total_defaults | 24825 | 24825 | PASS |
| days_employed_placeholder_cnt | 55374 | 55374 | PASS |
| bureau:file_currently_overdue | 3397 | 3397 | PASS |
| bureau:file_not_currently_overdue | 260094 | 260094 | PASS |
| bureau:no_bureau_file | 44020 | 44020 | PASS |
| prev:no_previous_application | 16454 | 16454 | PASS |
| inst:has_installment_history | 291643 | 291643 | PASS |
| inst:no_installment_history | 15868 | 15868 | PASS |
| income:B1_le_99k | 63671 | 63671 | PASS |
| income:B2_99k_135k | 85756 | 85756 | PASS |
| income:B3_135k_162k | 35453 | 35453 | PASS |
| income:B4_162k_225k | 75513 | 75513 | PASS |
| income:B5_gt_225k | 47118 | 47118 | PASS |
| flag:has_null_payment | 1075 | 1075 | PASS |
| flag:has_short_paid | 2488 | 2488 | PASS |
| pandas_raw_csv_200_applicant_check | 200 | 200 | PASS |
| check_XNA_exact_overlap_365243 | 55374 | 55374 | PASS |

**Overall:** ALL ASSERTIONS PASSED.
**Independent raw-CSV pandas cross-check:** 200/200 stratified train applicants matched exactly across all 5 collapsed installment counts (`inst_cnt`, `no_payment_cnt`, `any_null_cnt`, `zero_amt_cnt`, `short_paid_cnt`).
**Contract-mix decomposition (Check B):** pooled gap = `2.2061 pp`, standardized within-type gap = `2.0136 pp`, explained by contract mix = `0.1925 pp` (`8.72%` of gap).

**Check E1 (combined 3 red flags: currently overdue OR short-paid OR all-NULL payment):**

| has_any_red_flag | n_applicants | pct_of_train | n_defaults | default_rate_pct | pct_of_all_defaults |
|---|---:|---:|---:|---:|---:|
| True | 6453 | 2.10% | 1019 | 15.7911% | 4.10% |
| False | 301058 | 97.90% | 23806 | 7.9074% | 95.90% |


## Day 2, Step 2.1 (v2, materialized + non-circular pandas check) — `sql/02_applicant_base.sql` (2026-12-22 15:12)

| assertion | expected | observed | status |
|---|---:|---:|---|
| sk_id_prev_multi_applicant_cnt | 0 | 0 | PASS |
| installments_collapsed_rows | 12861994 | 12861994 | PASS |
| installments_collapsed_dup_keys | 0 | 0 | PASS |
| installments_collapsed_mv_mismatch_non_null | 19 | 19 | PASS |
| join_1_application_train_plus_bureau_agg | 307511 | 307511 | PASS |
| join_2_plus_prev_app_agg | 307511 | 307511 | PASS |
| join_3_plus_installments_collapsed_agg | 307511 | 307511 | PASS |
| applicant_base_rows | 307511 | 307511 | PASS |
| applicant_base_distinct_SK_ID_CURR | 307511 | 307511 | PASS |
| applicant_base_total_defaults | 24825 | 24825 | PASS |
| days_employed_placeholder_cnt | 55374 | 55374 | PASS |
| bureau:file_currently_overdue | 3397 | 3397 | PASS |
| bureau:file_not_currently_overdue | 260094 | 260094 | PASS |
| bureau:no_bureau_file | 44020 | 44020 | PASS |
| prev:no_previous_application | 16454 | 16454 | PASS |
| inst:has_installment_history | 291643 | 291643 | PASS |
| inst:no_installment_history | 15868 | 15868 | PASS |
| income:B1_le_99k | 63671 | 63671 | PASS |
| income:B2_99k_135k | 85756 | 85756 | PASS |
| income:B3_135k_162k | 35453 | 35453 | PASS |
| income:B4_162k_225k | 75513 | 75513 | PASS |
| income:B5_gt_225k | 47118 | 47118 | PASS |
| flag:has_null_payment | 1075 | 1075 | PASS |
| flag:has_short_paid | 2488 | 2488 | PASS |
| pandas_raw_csv_200_applicant_check | 200 | 200 | PASS |
| check_XNA_exact_overlap_365243 | 55374 | 55374 | PASS |

**Overall:** ALL ASSERTIONS PASSED.
**Independent raw-CSV pandas cross-check:** 200/200 stratified train applicants matched exactly across all 5 collapsed installment counts (`inst_cnt`, `no_payment_cnt`, `any_null_cnt`, `zero_amt_cnt`, `short_paid_cnt`).
**Contract-mix decomposition (Check B):** pooled gap = `2.2061 pp`, standardized within-type gap = `2.0136 pp`, explained by contract mix = `0.1925 pp` (`8.72%` of gap).

**Check E1 (combined 3 red flags: currently overdue OR short-paid OR all-NULL payment):**

| has_any_red_flag | n_applicants | pct_of_train | n_defaults | default_rate_pct | pct_of_all_defaults |
|---|---:|---:|---:|---:|---:|
| True | 6453 | 2.10% | 1019 | 15.7911% | 4.10% |
| False | 301058 | 97.90% | 23806 | 7.9074% | 95.90% |


## Day 2, Step 2.1 (v2, materialized + non-circular pandas check) — `sql/02_applicant_base.sql` (2026-12-22 16:50)

| assertion | expected | observed | status |
|---|---:|---:|---|
| sk_id_prev_multi_applicant_cnt | 0 | 0 | PASS |
| installments_collapsed_rows | 12861994 | 12861994 | PASS |
| installments_collapsed_dup_keys | 0 | 0 | PASS |
| installments_collapsed_mv_mismatch_non_null | 19 | 19 | PASS |
| join_1_application_train_plus_bureau_agg | 307511 | 307511 | PASS |
| join_2_plus_prev_app_agg | 307511 | 307511 | PASS |
| join_3_plus_installments_collapsed_agg | 307511 | 307511 | PASS |
| applicant_base_rows | 307511 | 307511 | PASS |
| applicant_base_distinct_SK_ID_CURR | 307511 | 307511 | PASS |
| applicant_base_total_defaults | 24825 | 24825 | PASS |
| days_employed_placeholder_cnt | 55374 | 55374 | PASS |
| bureau:file_currently_overdue | 3397 | 3397 | PASS |
| bureau:file_not_currently_overdue | 260094 | 260094 | PASS |
| bureau:no_bureau_file | 44020 | 44020 | PASS |
| prev:no_previous_application | 16454 | 16454 | PASS |
| inst:has_installment_history | 291643 | 291643 | PASS |
| inst:no_installment_history | 15868 | 15868 | PASS |
| income:B1_le_99k | 63671 | 63671 | PASS |
| income:B2_99k_135k | 85756 | 85756 | PASS |
| income:B3_135k_162k | 35453 | 35453 | PASS |
| income:B4_162k_225k | 75513 | 75513 | PASS |
| income:B5_gt_225k | 47118 | 47118 | PASS |
| flag:has_null_payment | 1075 | 1075 | PASS |
| flag:has_short_paid | 2488 | 2488 | PASS |
| pandas_raw_csv_200_applicant_check | 200 | 200 | PASS |
| check_XNA_exact_overlap_365243 | 55374 | 55374 | PASS |
| red_flag_status_sum | 307511 | 307511 | PASS |

**Overall:** ALL ASSERTIONS PASSED.
**Independent raw-CSV pandas cross-check:** 200/200 stratified train applicants matched exactly across all 5 collapsed installment counts (`inst_cnt`, `no_payment_cnt`, `any_null_cnt`, `zero_amt_cnt`, `short_paid_cnt`).
**Contract-mix decomposition (Check B):** pooled gap = `2.2061 pp`, standardized within-type gap = `2.0136 pp`, explained by contract mix = `0.1925 pp` (`8.72%` of gap).

**Check E1 (combined 3 red flags: currently overdue OR short-paid OR all-NULL payment):**

| has_any_red_flag | n_applicants | pct_of_train | n_defaults | default_rate_pct | pct_of_all_defaults |
|---|---:|---:|---:|---:|---:|
| True | 6453 | 2.10% | 1019 | 15.7911% | 4.10% |
| False | 301058 | 97.90% | 23806 | 7.9074% | 95.90% |


**D-21 additions (2026-12-22):**
- `red_flag_status` (exploratory, history-aware): `any_red_flag` = `6,453` (`15.7911%`, `4.10%` of defaults) · `complete_history_no_flag` = `244,341` (`7.6831%`, `75.62%` of defaults) · `incomplete_history_no_flag` = `56,717` (`8.8739%`, `20.27%` of defaults; breakdown: missing bureau only `41,011` at `10.0193%`, missing inst only `13,326` at `5.5756%`, missing both `2,380` at `7.6050%`).
- `refusal_share` split-half check (all bands within `0.35 pp`, except `100%` cell `n=219/216` at `0.77 pp`): Half A vs. Half B = `6.08/5.83`, `7.04/7.10`, `8.01/8.22`, `11.45/11.21`, `16.30/15.95`, `11.42/10.65`.
- `prev_app_status × inst_history_status`: `14,942` of `15,868` `no_installment_history` applicants (`94.2%`) also have `no_previous_application` (`5.82%` default rate).

## Day 2, Step 2.1 (v2, materialized + non-circular pandas check) — `sql/02_applicant_base.sql` (2026-12-22 16:59)

| assertion | expected | observed | status |
|---|---:|---:|---|
| sk_id_prev_multi_applicant_cnt | 0 | 0 | PASS |
| installments_collapsed_rows | 12861994 | 12861994 | PASS |
| installments_collapsed_dup_keys | 0 | 0 | PASS |
| installments_collapsed_mv_mismatch_non_null | 19 | 19 | PASS |
| join_1_application_train_plus_bureau_agg | 307511 | 307511 | PASS |
| join_2_plus_prev_app_agg | 307511 | 307511 | PASS |
| join_3_plus_installments_collapsed_agg | 307511 | 307511 | PASS |
| applicant_base_rows | 307511 | 307511 | PASS |
| applicant_base_distinct_SK_ID_CURR | 307511 | 307511 | PASS |
| applicant_base_total_defaults | 24825 | 24825 | PASS |
| days_employed_placeholder_cnt | 55374 | 55374 | PASS |
| bureau:file_currently_overdue | 3397 | 3397 | PASS |
| bureau:file_not_currently_overdue | 260094 | 260094 | PASS |
| bureau:no_bureau_file | 44020 | 44020 | PASS |
| prev:no_previous_application | 16454 | 16454 | PASS |
| inst:has_installment_history | 291643 | 291643 | PASS |
| inst:no_installment_history | 15868 | 15868 | PASS |
| income:B1_le_99k | 63671 | 63671 | PASS |
| income:B2_99k_135k | 85756 | 85756 | PASS |
| income:B3_135k_162k | 35453 | 35453 | PASS |
| income:B4_162k_225k | 75513 | 75513 | PASS |
| income:B5_gt_225k | 47118 | 47118 | PASS |
| flag:has_null_payment | 1075 | 1075 | PASS |
| flag:has_short_paid | 2488 | 2488 | PASS |
| pandas_raw_csv_200_applicant_check | 200 | 200 | PASS |
| check_XNA_exact_overlap_365243 | 55374 | 55374 | PASS |
| red_flag_status_sum | 307511 | 307511 | PASS |

**Overall:** ALL ASSERTIONS PASSED.
**Independent raw-CSV pandas cross-check:** 200/200 stratified train applicants matched exactly across all 5 collapsed installment counts (`inst_cnt`, `no_payment_cnt`, `any_null_cnt`, `zero_amt_cnt`, `short_paid_cnt`).
**Contract-mix decomposition (Check B):** pooled gap = `2.2061 pp`, standardized within-type gap = `2.0136 pp`, explained by contract mix = `0.1925 pp` (`8.72%` of gap).

**Check E1 (combined 3 red flags: currently overdue OR short-paid OR all-NULL payment):**

| has_any_red_flag | n_applicants | pct_of_train | n_defaults | default_rate_pct | pct_of_all_defaults |
|---|---:|---:|---:|---:|---:|
| True | 6453 | 2.10% | 1019 | 15.7911% | 4.10% |
| False | 301058 | 97.90% | 23806 | 7.9074% | 95.90% |


## 2026-12-22: `D-22` — `100pct_refused` check & `200`-applicant pandas sample audit

- **`100pct_refused` vs. `gt50_lt100pct_refused` × `inst_history_status`:**
  - `100pct_refused` + `has_installment_history`: `n = 226`, `28` defaults (`12.39%`)
  - `100pct_refused` + `no_installment_history`: `n = 209`, `20` defaults (`9.57%`) — **48.0% of `100pct_refused`**
  - `gt50_lt100pct_refused` + `has_installment_history`: `n = 10,655`, `1,720` defaults (`16.14%`)
  - `gt50_lt100pct_refused` + `no_installment_history`: `n = 68`, `9` defaults (`13.24%`)
- **Audit of `200`-applicant raw-CSV pandas check (`8,930` collapsed installments):**
  - `59` multi-version applicants (`112` 2-version installments, all `112` deduplicated same-payment)
  - `38` short-paid applicants (`38` installments)
  - `42` all-NULL-payment applicants (`63` installments)
  - `17` zero-amount applicants (`109` installments)
  - `73` plain-history-only applicants
  - **Not covered in sample:** `0` with `3+` versions (`0` mismatch rows), `0` with mixed NULL/non-NULL key. Only the 5 per-applicant counts were compared (not `dpd`, `inst_amt`, or `total_paid` floats yet).

## 2026-12-22: Day 3 — Q1–Q3 analysis (`sql/06_analysis_q1_q4.sql`, `D-23`)

- Executed `python run_06_analysis_q1_q4.py` (read-only; 14 queries archived to `logs/analysis_q1_q3_output.txt`, exit code 0).
- Every partition sums to `307,511` applicants and `24,825` defaults (`100.00%`).
- Key highlight from `Q2.3`: `CREDIT_DAY_OVERDUE > 0` (`3,397`, `540` defaults, `15.90%`, `2.18%` of defaults) vs. `AMT_CREDIT_SUM_OVERDUE > 0` (`3,334`, `540` defaults, `16.20%`, `2.18%` of defaults) vs. `AMT_CREDIT_MAX_OVERDUE > 0` (`70,440`, `6,689` defaults, `9.50%`, `26.94%` of defaults; `file_max_overdue_unknown_all_null = 79,605`, `7.47%`; `file_verified_zero_max_overdue = 113,446`, `6.82%`).
- Note on `Q3.3`: `100pct_refused` (`n = 435`, `48` defaults, `11.03%`) footnoted as **small and unreliable** (within-history cell `n = 226`, `28` defaults, `12.39%`, roughly ±4 pp overlaps `16.14%`).
- Next before Q4: extend pandas raw-CSV check to compare `dpd`, `inst_amt`, and `total_paid` floats per installment and explicitly add the `19` multi-version mismatches and `1` mixed NULL/non-NULL key.

## Extended per-installment pandas float & edge-case check (2026-12-22 17:37)

- **Scope:** `9044` collapsed installments (`200` stratified train applicants + all `19` non-NULL 3-version mismatches + `1` mixed NULL/non-NULL key), re-computed in pure pandas from raw `data/installments_payments.csv`.
- **Key mismatches:** `0`
- **Float checks (`tol = 1e-6`):** `due_date`: `0` bad (max diff `0.00e+00`), `completion_date`: `0` bad (max diff `0.00e+00`), `inst_amt`: `0` bad (max diff `0.00e+00`), `total_paid`: `0` bad (max diff `1.82e-12`), `dpd`: `0` bad (max diff `0.00e+00`)
- **Flag checks:** `is_all_null`: `0` bad, `is_zero_amt`: `0` bad, `is_short_paid`: `0` bad
- **Result:** **PASS** *(tests SQL implementation fidelity; rule validity rests on the separate 99.98% `inst_amt ≈ total_paid` check)*.

## Day 2, Step 2.4 — `sql/05_installments_agg.sql` (2026-12-22 17:37)

| assertion | expected | observed | status |
|---|---:|---:|---|
| installments_agg_rows | 307511 | 307511 | PASS |
| installments_agg_distinct_SK_ID_CURR | 307511 | 307511 | PASS |
| installments_agg_total_defaults | 24825 | 24825 | PASS |
| no_history_bucket_count | 15868 | 15868 | PASS |
| no_history_dpd_stays_null | 0 | 0 | PASS |
| worst_dpd_incl_sp_sum | 307511 | 307511 | PASS |
| worst_dpd_excl_sp_sum | 307511 | 307511 | PASS |

- Applicants with history but 0 eligible installments: `incl_short_paid = 11`, `excl_short_paid = 15`.
- **Overall:** ALL ASSERTIONS PASSED. *(Q4 default rates intentionally withheld until user writes predictions & Q4.)*

## Independent raw-CSV pandas vs. DuckDB SQL reconciliation — Q1–Q3 (2026-12-22 18:15)

- **Cut-points check:** `p20=99000.0, p40=135000.0, p60=162000.0, p80=225000.0` (matches `sql/02_applicant_base.sql`).
- **Total cells compared:** `35` across 10 headline tables (`data/*.csv` → pure pandas vs. DuckDB `applicant_base`).
- **Overall result:** **ALL 10 TABLES / 35 CELLS MATCH EXACTLY (PASS)**.

| table | segment | sql_n | pd_n | sql_def | pd_def | sql_rate | pd_rate | match |
|---|---|---:|---:|---:|---:|---:|---:|---|
| Q1.1 overall | overall | 307511 | 307511 | 24825 | 24825 | 8.07% | 8.07% | yes |
| Q1.2 age_band | 20-29 | 45186 | 45186 | 5171 | 5171 | 11.44% | 11.44% | yes |
| Q1.2 age_band | 30-39 | 82331 | 82331 | 7897 | 7897 | 9.59% | 9.59% | yes |
| Q1.2 age_band | 40-49 | 76599 | 76599 | 5853 | 5853 | 7.64% | 7.64% | yes |
| Q1.2 age_band | 50-59 | 68094 | 68094 | 4168 | 4168 | 6.12% | 6.12% | yes |
| Q1.2 age_band | 60+ | 35301 | 35301 | 1736 | 1736 | 4.92% | 4.92% | yes |
| Q1.3 income_band | B1_le_99k | 63671 | 63671 | 5225 | 5225 | 8.21% | 8.21% | yes |
| Q1.3 income_band | B2_99k_135k | 85756 | 85756 | 7365 | 7365 | 8.59% | 8.59% | yes |
| Q1.3 income_band | B3_135k_162k | 35453 | 35453 | 3079 | 3079 | 8.68% | 8.68% | yes |
| Q1.3 income_band | B4_162k_225k | 75513 | 75513 | 6084 | 6084 | 8.06% | 8.06% | yes |
| Q1.3 income_band | B5_gt_225k | 47118 | 47118 | 3072 | 3072 | 6.52% | 6.52% | yes |
| Q1.4 contract_type | Cash loans | 278232 | 278232 | 23221 | 23221 | 8.35% | 8.35% | yes |
| Q1.4 contract_type | Revolving loans | 29279 | 29279 | 1604 | 1604 | 5.48% | 5.48% | yes |
| Q1.5 placeholder | False | 252137 | 252137 | 21835 | 21835 | 8.66% | 8.66% | yes |
| Q1.5 placeholder | True | 55374 | 55374 | 2990 | 2990 | 5.40% | 5.40% | yes |
| Q2.1 bureau_status | file_currently_overdue | 3397 | 3397 | 540 | 540 | 15.90% | 15.90% | yes |
| Q2.1 bureau_status | file_not_currently_overdue | 260094 | 260094 | 19828 | 19828 | 7.62% | 7.62% | yes |
| Q2.1 bureau_status | no_bureau_file | 44020 | 44020 | 4457 | 4457 | 10.12% | 10.12% | yes |
| Q2.3 sens2_5bucket | 1_no_bureau_file | 44020 | 44020 | 4457 | 4457 | 10.12% | 10.12% | yes |
| Q2.3 sens2_5bucket | 2_file_ever_max_overdue_gt0 | 70440 | 70440 | 6689 | 6689 | 9.50% | 9.50% | yes |
| Q2.3 sens2_5bucket | 3_file_all_null_unknown | 79605 | 79605 | 5945 | 5945 | 7.47% | 7.47% | yes |
| Q2.3 sens2_5bucket | 4_file_partial_null_no_positive | 96171 | 96171 | 6439 | 6439 | 6.70% | 6.70% | yes |
| Q2.3 sens2_5bucket | 5_file_all_records_verified_zero | 17275 | 17275 | 1295 | 1295 | 7.50% | 7.50% | yes |
| Q3.1 prev_app_status | has_prev_any_refusal | 100294 | 100294 | 10352 | 10352 | 10.32% | 10.32% | yes |
| Q3.1 prev_app_status | has_prev_no_refusal | 190763 | 190763 | 13493 | 13493 | 7.07% | 7.07% | yes |
| Q3.1 prev_app_status | no_previous_application | 16454 | 16454 | 980 | 980 | 5.96% | 5.96% | yes |
| Q3.3 refusal_share_band | 0_no_prev_app | 16454 | 16454 | 980 | 980 | 5.96% | 5.96% | yes |
| Q3.3 refusal_share_band | 1_0pct_refused | 190763 | 190763 | 13493 | 13493 | 7.07% | 7.07% | yes |
| Q3.3 refusal_share_band | 2_gt0_to_25pct | 47397 | 47397 | 3846 | 3846 | 8.11% | 8.11% | yes |
| Q3.3 refusal_share_band | 3_gt25_to_50pct | 41739 | 41739 | 4729 | 4729 | 11.33% | 11.33% | yes |
| Q3.3 refusal_share_band | 4_gt50_to_lt100pct | 10723 | 10723 | 1729 | 1729 | 16.12% | 16.12% | yes |
| Q3.3 refusal_share_band | 5_100pct_refused_small_unreliable | 435 | 435 | 48 | 48 | 11.03% | 11.03% | yes |
| Q3.5 red_flag_status | any_red_flag | 6453 | 6453 | 1019 | 1019 | 15.79% | 15.79% | yes |
| Q3.5 red_flag_status | complete_history_no_flag | 244341 | 244341 | 18773 | 18773 | 7.68% | 7.68% | yes |
| Q3.5 red_flag_status | incomplete_history_no_flag | 56717 | 56717 | 5033 | 5033 | 8.87% | 8.87% | yes |

## 2026-12-22: `D-27` — Scoring corrections, `Q4.11` & `Q4.12`, charts, memo, README

- **Scoring corrections:** `P5_new` = **wrong in letter, immaterial in substance** (`no_eligible_installments`, `n=11→15`, moved `-2.42 pp`; all substantive buckets `≤ 0.06 pp`). `P8` = **right, precision-vs-reach trade-off** (not strictly "better": `1.81×` / `5.82%` of defaults vs. `1.52×` / `15.32%`; no further grace thresholds tested).
- **`Q4.11` (`share_late > 25%` volume confound, `P9`: RIGHT):** Gap persists in every band — `1–6`: `15.36%` vs. `8.15%` (`+7.21 pp`, `1.90×`); `7–12`: `15.80%` vs. `8.73%` (`+7.07 pp`, `1.96×`); `13–36`: `12.12%` vs. `7.60%` (`+4.52 pp`, `1.50×`); `37+`: `9.57%` vs. `7.08%` (`+2.49 pp`, `1.19×`).
- **`Q4.12` (refusal × late-share overlap, `SUM = 307,511`):**
  - Both (`Tier 1`, `3_gt25_lt100` + `late_gt25`): `n = 7,212`, `1,127` defaults (`15.63% ± 0.84 pp`, `1.94×`, `4.54%` of defaults).
  - Refusal only (`3_gt25_lt100` + `not_late_gt25`): `n = 45,076`, `5,316` defaults (`11.79% ± 0.30 pp`, `1.46×`, `21.41%`).
  - Late only: `1_none_refused` + `late_gt25` (`n = 18,860`, `11.45%`, `8.70%`), `2_other` + `late_gt25` (`n = 4,643`, `10.68%`, `2.00%`), `0_no_prev` + `late_gt25` (`n = 218`, `9.63%`, `0.08%`).
  - Union Tier 1 + Tier 2: **`76,183` applicants (`24.8%`), `9,135 / 24,825` (`36.8%`) of defaults at `11.99%` (`1.49×`)**, vs. neither (`1_none_refused` + `not_late_gt25`): `171,366` at `6.59% ± 0.12 pp` (`0.82×`).
- **`run_07_reconcile_q1_q3.py` independence check:** `Select-String` confirmed all `duckdb` / `applicant_base` references are strictly on the read-only comparison side (lines 235–266); zero DuckDB reads in pandas computation.
- **Deliverables completed:** `build_charts.py` + 5 charts in `docs/charts/`, `notebooks/analysis.ipynb`, `docs/memo.md` (one page), `README.md`, `run_all.sh`.

## Independent raw-CSV pandas vs. DuckDB SQL reconciliation — Q1–Q4 (2026-12-22 19:23)

- **Cut-points check:** `p20=99000.0, p40=135000.0, p60=162000.0, p80=225000.0`.
- **Part A + C headline tables:** `69` cells across `14` Q1–Q4 headline tables (`data/*.csv` → pure pandas vs. DuckDB).
- **Part B `05_installments_agg.sql` check:** `200` stratified applicants × `20` columns (4 measures, recent-12 window + tie-break, incl. & excl. short-paid) — `0` mismatches.
- **Overall result:** **ALL 14 TABLES / 69 CELLS + 200x20 WINDOW CHECK MATCH EXACTLY (PASS)**.

| table | segment | sql_n | pd_n | sql_def | pd_def | sql_rate | pd_rate | match |
|---|---|---:|---:|---:|---:|---:|---:|---|
| Q1.1 overall | overall | 307511 | 307511 | 24825 | 24825 | 8.07% | 8.07% | yes |
| Q1.2 age_band | 20-29 | 45186 | 45186 | 5171 | 5171 | 11.44% | 11.44% | yes |
| Q1.2 age_band | 30-39 | 82331 | 82331 | 7897 | 7897 | 9.59% | 9.59% | yes |
| Q1.2 age_band | 40-49 | 76599 | 76599 | 5853 | 5853 | 7.64% | 7.64% | yes |
| Q1.2 age_band | 50-59 | 68094 | 68094 | 4168 | 4168 | 6.12% | 6.12% | yes |
| Q1.2 age_band | 60+ | 35301 | 35301 | 1736 | 1736 | 4.92% | 4.92% | yes |
| Q1.3 income_band | B1_le_99k | 63671 | 63671 | 5225 | 5225 | 8.21% | 8.21% | yes |
| Q1.3 income_band | B2_99k_135k | 85756 | 85756 | 7365 | 7365 | 8.59% | 8.59% | yes |
| Q1.3 income_band | B3_135k_162k | 35453 | 35453 | 3079 | 3079 | 8.68% | 8.68% | yes |
| Q1.3 income_band | B4_162k_225k | 75513 | 75513 | 6084 | 6084 | 8.06% | 8.06% | yes |
| Q1.3 income_band | B5_gt_225k | 47118 | 47118 | 3072 | 3072 | 6.52% | 6.52% | yes |
| Q1.4 contract_type | Cash loans | 278232 | 278232 | 23221 | 23221 | 8.35% | 8.35% | yes |
| Q1.4 contract_type | Revolving loans | 29279 | 29279 | 1604 | 1604 | 5.48% | 5.48% | yes |
| Q1.5 placeholder | False | 252137 | 252137 | 21835 | 21835 | 8.66% | 8.66% | yes |
| Q1.5 placeholder | True | 55374 | 55374 | 2990 | 2990 | 5.40% | 5.40% | yes |
| Q2.1 bureau_status | file_currently_overdue | 3397 | 3397 | 540 | 540 | 15.90% | 15.90% | yes |
| Q2.1 bureau_status | file_not_currently_overdue | 260094 | 260094 | 19828 | 19828 | 7.62% | 7.62% | yes |
| Q2.1 bureau_status | no_bureau_file | 44020 | 44020 | 4457 | 4457 | 10.12% | 10.12% | yes |
| Q2.3 sens2_5bucket | 1_no_bureau_file | 44020 | 44020 | 4457 | 4457 | 10.12% | 10.12% | yes |
| Q2.3 sens2_5bucket | 2_file_ever_max_overdue_gt0 | 70440 | 70440 | 6689 | 6689 | 9.50% | 9.50% | yes |
| Q2.3 sens2_5bucket | 3_file_all_null_unknown | 79605 | 79605 | 5945 | 5945 | 7.47% | 7.47% | yes |
| Q2.3 sens2_5bucket | 4_file_partial_null_no_positive | 96171 | 96171 | 6439 | 6439 | 6.70% | 6.70% | yes |
| Q2.3 sens2_5bucket | 5_file_all_records_verified_zero | 17275 | 17275 | 1295 | 1295 | 7.50% | 7.50% | yes |
| Q3.1 prev_app_status | has_prev_any_refusal | 100294 | 100294 | 10352 | 10352 | 10.32% | 10.32% | yes |
| Q3.1 prev_app_status | has_prev_no_refusal | 190763 | 190763 | 13493 | 13493 | 7.07% | 7.07% | yes |
| Q3.1 prev_app_status | no_previous_application | 16454 | 16454 | 980 | 980 | 5.96% | 5.96% | yes |
| Q3.3 refusal_share_band | 0_no_prev_app | 16454 | 16454 | 980 | 980 | 5.96% | 5.96% | yes |
| Q3.3 refusal_share_band | 1_0pct_refused | 190763 | 190763 | 13493 | 13493 | 7.07% | 7.07% | yes |
| Q3.3 refusal_share_band | 2_gt0_to_25pct | 47397 | 47397 | 3846 | 3846 | 8.11% | 8.11% | yes |
| Q3.3 refusal_share_band | 3_gt25_to_50pct | 41739 | 41739 | 4729 | 4729 | 11.33% | 11.33% | yes |
| Q3.3 refusal_share_band | 4_gt50_to_lt100pct | 10723 | 10723 | 1729 | 1729 | 16.12% | 16.12% | yes |
| Q3.3 refusal_share_band | 5_100pct_refused_small_unreliable | 435 | 435 | 48 | 48 | 11.03% | 11.03% | yes |
| Q3.5 red_flag_status | any_red_flag | 6453 | 6453 | 1019 | 1019 | 15.79% | 15.79% | yes |
| Q3.5 red_flag_status | complete_history_no_flag | 244341 | 244341 | 18773 | 18773 | 7.68% | 7.68% | yes |
| Q3.5 red_flag_status | incomplete_history_no_flag | 56717 | 56717 | 5033 | 5033 | 8.87% | 8.87% | yes |
| Q4.1 worst_dpd_incl_sp | 1-30 | 136113 | 136113 | 12561 | 12561 | 9.23% | 9.23% | yes |
| Q4.1 worst_dpd_incl_sp | 31-59 | 10168 | 10168 | 1103 | 1103 | 10.85% | 10.85% | yes |
| Q4.1 worst_dpd_incl_sp | 60+ | 8763 | 8763 | 919 | 919 | 10.49% | 10.49% | yes |
| Q4.1 worst_dpd_incl_sp | no_eligible_installments | 11 | 11 | 1 | 1 | 9.09% | 9.09% | yes |
| Q4.1 worst_dpd_incl_sp | no_history | 15868 | 15868 | 949 | 949 | 5.98% | 5.98% | yes |
| Q4.1 worst_dpd_incl_sp | on_time | 136588 | 136588 | 9292 | 9292 | 6.80% | 6.80% | yes |
| Q4.5 8_measures | 1_ever_any_late | 155044 | 155044 | 14583 | 14583 | 9.41% | 9.41% | yes |
| Q4.5 8_measures | 2_ever_30plus | 18931 | 18931 | 2022 | 2022 | 10.68% | 10.68% | yes |
| Q4.5 8_measures | 3_ever_60plus | 8763 | 8763 | 919 | 919 | 10.49% | 10.49% | yes |
| Q4.5 8_measures | 4_ever_60plus_repeat | 1793 | 1793 | 259 | 259 | 14.45% | 14.45% | yes |
| Q4.5 8_measures | 5_share_late_gt25pct | 30933 | 30933 | 3804 | 3804 | 12.30% | 12.30% | yes |
| Q4.5 8_measures | 6_r12_any_late | 96734 | 96734 | 10685 | 10685 | 11.05% | 11.05% | yes |
| Q4.5 8_measures | 7_r12_60plus | 2997 | 2997 | 411 | 411 | 13.71% | 13.71% | yes |
| Q4.5 8_measures | 8_r12_share_late_gt25pct | 30363 | 30363 | 3975 | 3975 | 13.09% | 13.09% | yes |
| Q4.10 dpd0_vs_dpd5 | dpd0|1_0pct_late | 136588 | 136588 | 9292 | 9292 | 6.80% | 6.80% | yes |
| Q4.10 dpd0_vs_dpd5 | dpd0|2_gt0_to_10pct | 75203 | 75203 | 5919 | 5919 | 7.87% | 7.87% | yes |
| Q4.10 dpd0_vs_dpd5 | dpd0|3_gt10_to_25pct | 48908 | 48908 | 4860 | 4860 | 9.94% | 9.94% | yes |
| Q4.10 dpd0_vs_dpd5 | dpd0|4_gt25pct_late | 30933 | 30933 | 3804 | 3804 | 12.30% | 12.30% | yes |
| Q4.10 dpd0_vs_dpd5 | dpd5|1_0pct_late | 195656 | 195656 | 14386 | 14386 | 7.35% | 7.35% | yes |
| Q4.10 dpd0_vs_dpd5 | dpd5|2_gt0_to_10pct | 64559 | 64559 | 5666 | 5666 | 8.78% | 8.78% | yes |
| Q4.10 dpd0_vs_dpd5 | dpd5|3_gt10_to_25pct | 21547 | 21547 | 2377 | 2377 | 11.03% | 11.03% | yes |
| Q4.10 dpd0_vs_dpd5 | dpd5|4_gt25pct_late | 9870 | 9870 | 1446 | 1446 | 14.65% | 14.65% | yes |
| Q4.12 refusal_x_late | 0_no_prev|late_gt25 | 218 | 218 | 21 | 21 | 9.63% | 9.63% | yes |
| Q4.12 refusal_x_late | 0_no_prev|no_eligible | 14944 | 14944 | 870 | 870 | 5.82% | 5.82% | yes |
| Q4.12 refusal_x_late | 0_no_prev|not_late_gt25 | 1292 | 1292 | 89 | 89 | 6.89% | 6.89% | yes |
| Q4.12 refusal_x_late | 1_none_refused|late_gt25 | 18860 | 18860 | 2160 | 2160 | 11.45% | 11.45% | yes |
| Q4.12 refusal_x_late | 1_none_refused|no_eligible | 537 | 537 | 44 | 44 | 8.19% | 8.19% | yes |
| Q4.12 refusal_x_late | 1_none_refused|not_late_gt25 | 171366 | 171366 | 11289 | 11289 | 6.59% | 6.59% | yes |
| Q4.12 refusal_x_late | 2_other|late_gt25 | 4643 | 4643 | 496 | 496 | 10.68% | 10.68% | yes |
| Q4.12 refusal_x_late | 2_other|no_eligible | 224 | 224 | 21 | 21 | 9.38% | 9.38% | yes |
| Q4.12 refusal_x_late | 2_other|not_late_gt25 | 42965 | 42965 | 3377 | 3377 | 7.86% | 7.86% | yes |
| Q4.12 refusal_x_late | 3_gt25_lt100|late_gt25 | 7212 | 7212 | 1127 | 1127 | 15.63% | 15.63% | yes |
| Q4.12 refusal_x_late | 3_gt25_lt100|no_eligible | 174 | 174 | 15 | 15 | 8.62% | 8.62% | yes |
| Q4.12 refusal_x_late | 3_gt25_lt100|not_late_gt25 | 45076 | 45076 | 5316 | 5316 | 11.79% | 11.79% | yes |

## Independent raw-CSV pandas vs. DuckDB SQL reconciliation — Q1–Q4 (2026-12-22 19:35)

- **Cut-points check:** `p20=99000.0, p40=135000.0, p60=162000.0, p80=225000.0`.
- **Part A + C headline tables:** `69` cells across `14` Q1–Q4 headline tables (`data/*.csv` → pure pandas vs. DuckDB).
- **Part B `05_installments_agg.sql` check:** `200` stratified applicants × `20` columns (4 measures, recent-12 window + tie-break, incl. & excl. short-paid) — `0` mismatches.
- **Overall result:** **ALL 14 TABLES / 69 CELLS + 200x20 WINDOW CHECK MATCH EXACTLY (PASS)**.

| table | segment | sql_n | pd_n | sql_def | pd_def | sql_rate | pd_rate | match |
|---|---|---:|---:|---:|---:|---:|---:|---|
| Q1.1 overall | overall | 307511 | 307511 | 24825 | 24825 | 8.07% | 8.07% | yes |
| Q1.2 age_band | 20-29 | 45186 | 45186 | 5171 | 5171 | 11.44% | 11.44% | yes |
| Q1.2 age_band | 30-39 | 82331 | 82331 | 7897 | 7897 | 9.59% | 9.59% | yes |
| Q1.2 age_band | 40-49 | 76599 | 76599 | 5853 | 5853 | 7.64% | 7.64% | yes |
| Q1.2 age_band | 50-59 | 68094 | 68094 | 4168 | 4168 | 6.12% | 6.12% | yes |
| Q1.2 age_band | 60+ | 35301 | 35301 | 1736 | 1736 | 4.92% | 4.92% | yes |
| Q1.3 income_band | B1_le_99k | 63671 | 63671 | 5225 | 5225 | 8.21% | 8.21% | yes |
| Q1.3 income_band | B2_99k_135k | 85756 | 85756 | 7365 | 7365 | 8.59% | 8.59% | yes |
| Q1.3 income_band | B3_135k_162k | 35453 | 35453 | 3079 | 3079 | 8.68% | 8.68% | yes |
| Q1.3 income_band | B4_162k_225k | 75513 | 75513 | 6084 | 6084 | 8.06% | 8.06% | yes |
| Q1.3 income_band | B5_gt_225k | 47118 | 47118 | 3072 | 3072 | 6.52% | 6.52% | yes |
| Q1.4 contract_type | Cash loans | 278232 | 278232 | 23221 | 23221 | 8.35% | 8.35% | yes |
| Q1.4 contract_type | Revolving loans | 29279 | 29279 | 1604 | 1604 | 5.48% | 5.48% | yes |
| Q1.5 placeholder | False | 252137 | 252137 | 21835 | 21835 | 8.66% | 8.66% | yes |
| Q1.5 placeholder | True | 55374 | 55374 | 2990 | 2990 | 5.40% | 5.40% | yes |
| Q2.1 bureau_status | file_currently_overdue | 3397 | 3397 | 540 | 540 | 15.90% | 15.90% | yes |
| Q2.1 bureau_status | file_not_currently_overdue | 260094 | 260094 | 19828 | 19828 | 7.62% | 7.62% | yes |
| Q2.1 bureau_status | no_bureau_file | 44020 | 44020 | 4457 | 4457 | 10.12% | 10.12% | yes |
| Q2.3 sens2_5bucket | 1_no_bureau_file | 44020 | 44020 | 4457 | 4457 | 10.12% | 10.12% | yes |
| Q2.3 sens2_5bucket | 2_file_ever_max_overdue_gt0 | 70440 | 70440 | 6689 | 6689 | 9.50% | 9.50% | yes |
| Q2.3 sens2_5bucket | 3_file_all_null_unknown | 79605 | 79605 | 5945 | 5945 | 7.47% | 7.47% | yes |
| Q2.3 sens2_5bucket | 4_file_partial_null_no_positive | 96171 | 96171 | 6439 | 6439 | 6.70% | 6.70% | yes |
| Q2.3 sens2_5bucket | 5_file_all_records_verified_zero | 17275 | 17275 | 1295 | 1295 | 7.50% | 7.50% | yes |
| Q3.1 prev_app_status | has_prev_any_refusal | 100294 | 100294 | 10352 | 10352 | 10.32% | 10.32% | yes |
| Q3.1 prev_app_status | has_prev_no_refusal | 190763 | 190763 | 13493 | 13493 | 7.07% | 7.07% | yes |
| Q3.1 prev_app_status | no_previous_application | 16454 | 16454 | 980 | 980 | 5.96% | 5.96% | yes |
| Q3.3 refusal_share_band | 0_no_prev_app | 16454 | 16454 | 980 | 980 | 5.96% | 5.96% | yes |
| Q3.3 refusal_share_band | 1_0pct_refused | 190763 | 190763 | 13493 | 13493 | 7.07% | 7.07% | yes |
| Q3.3 refusal_share_band | 2_gt0_to_25pct | 47397 | 47397 | 3846 | 3846 | 8.11% | 8.11% | yes |
| Q3.3 refusal_share_band | 3_gt25_to_50pct | 41739 | 41739 | 4729 | 4729 | 11.33% | 11.33% | yes |
| Q3.3 refusal_share_band | 4_gt50_to_lt100pct | 10723 | 10723 | 1729 | 1729 | 16.12% | 16.12% | yes |
| Q3.3 refusal_share_band | 5_100pct_refused_small_unreliable | 435 | 435 | 48 | 48 | 11.03% | 11.03% | yes |
| Q3.5 red_flag_status | any_red_flag | 6453 | 6453 | 1019 | 1019 | 15.79% | 15.79% | yes |
| Q3.5 red_flag_status | complete_history_no_flag | 244341 | 244341 | 18773 | 18773 | 7.68% | 7.68% | yes |
| Q3.5 red_flag_status | incomplete_history_no_flag | 56717 | 56717 | 5033 | 5033 | 8.87% | 8.87% | yes |
| Q4.1 worst_dpd_incl_sp | 1-30 | 136113 | 136113 | 12561 | 12561 | 9.23% | 9.23% | yes |
| Q4.1 worst_dpd_incl_sp | 31-59 | 10168 | 10168 | 1103 | 1103 | 10.85% | 10.85% | yes |
| Q4.1 worst_dpd_incl_sp | 60+ | 8763 | 8763 | 919 | 919 | 10.49% | 10.49% | yes |
| Q4.1 worst_dpd_incl_sp | no_eligible_installments | 11 | 11 | 1 | 1 | 9.09% | 9.09% | yes |
| Q4.1 worst_dpd_incl_sp | no_history | 15868 | 15868 | 949 | 949 | 5.98% | 5.98% | yes |
| Q4.1 worst_dpd_incl_sp | on_time | 136588 | 136588 | 9292 | 9292 | 6.80% | 6.80% | yes |
| Q4.5 8_measures | 1_ever_any_late | 155044 | 155044 | 14583 | 14583 | 9.41% | 9.41% | yes |
| Q4.5 8_measures | 2_ever_30plus | 18931 | 18931 | 2022 | 2022 | 10.68% | 10.68% | yes |
| Q4.5 8_measures | 3_ever_60plus | 8763 | 8763 | 919 | 919 | 10.49% | 10.49% | yes |
| Q4.5 8_measures | 4_ever_60plus_repeat | 1793 | 1793 | 259 | 259 | 14.45% | 14.45% | yes |
| Q4.5 8_measures | 5_share_late_gt25pct | 30933 | 30933 | 3804 | 3804 | 12.30% | 12.30% | yes |
| Q4.5 8_measures | 6_r12_any_late | 96734 | 96734 | 10685 | 10685 | 11.05% | 11.05% | yes |
| Q4.5 8_measures | 7_r12_60plus | 2997 | 2997 | 411 | 411 | 13.71% | 13.71% | yes |
| Q4.5 8_measures | 8_r12_share_late_gt25pct | 30363 | 30363 | 3975 | 3975 | 13.09% | 13.09% | yes |
| Q4.10 dpd0_vs_dpd5 | dpd0|1_0pct_late | 136588 | 136588 | 9292 | 9292 | 6.80% | 6.80% | yes |
| Q4.10 dpd0_vs_dpd5 | dpd0|2_gt0_to_10pct | 75203 | 75203 | 5919 | 5919 | 7.87% | 7.87% | yes |
| Q4.10 dpd0_vs_dpd5 | dpd0|3_gt10_to_25pct | 48908 | 48908 | 4860 | 4860 | 9.94% | 9.94% | yes |
| Q4.10 dpd0_vs_dpd5 | dpd0|4_gt25pct_late | 30933 | 30933 | 3804 | 3804 | 12.30% | 12.30% | yes |
| Q4.10 dpd0_vs_dpd5 | dpd5|1_0pct_late | 195656 | 195656 | 14386 | 14386 | 7.35% | 7.35% | yes |
| Q4.10 dpd0_vs_dpd5 | dpd5|2_gt0_to_10pct | 64559 | 64559 | 5666 | 5666 | 8.78% | 8.78% | yes |
| Q4.10 dpd0_vs_dpd5 | dpd5|3_gt10_to_25pct | 21547 | 21547 | 2377 | 2377 | 11.03% | 11.03% | yes |
| Q4.10 dpd0_vs_dpd5 | dpd5|4_gt25pct_late | 9870 | 9870 | 1446 | 1446 | 14.65% | 14.65% | yes |
| Q4.12 refusal_x_late | 0_no_prev|late_gt25 | 218 | 218 | 21 | 21 | 9.63% | 9.63% | yes |
| Q4.12 refusal_x_late | 0_no_prev|no_eligible | 14944 | 14944 | 870 | 870 | 5.82% | 5.82% | yes |
| Q4.12 refusal_x_late | 0_no_prev|not_late_gt25 | 1292 | 1292 | 89 | 89 | 6.89% | 6.89% | yes |
| Q4.12 refusal_x_late | 1_none_refused|late_gt25 | 18860 | 18860 | 2160 | 2160 | 11.45% | 11.45% | yes |
| Q4.12 refusal_x_late | 1_none_refused|no_eligible | 537 | 537 | 44 | 44 | 8.19% | 8.19% | yes |
| Q4.12 refusal_x_late | 1_none_refused|not_late_gt25 | 171366 | 171366 | 11289 | 11289 | 6.59% | 6.59% | yes |
| Q4.12 refusal_x_late | 2_other|late_gt25 | 4643 | 4643 | 496 | 496 | 10.68% | 10.68% | yes |
| Q4.12 refusal_x_late | 2_other|no_eligible | 224 | 224 | 21 | 21 | 9.38% | 9.38% | yes |
| Q4.12 refusal_x_late | 2_other|not_late_gt25 | 42965 | 42965 | 3377 | 3377 | 7.86% | 7.86% | yes |
| Q4.12 refusal_x_late | 3_gt25_lt100|late_gt25 | 7212 | 7212 | 1127 | 1127 | 15.63% | 15.63% | yes |
| Q4.12 refusal_x_late | 3_gt25_lt100|no_eligible | 174 | 174 | 15 | 15 | 8.62% | 8.62% | yes |
| Q4.12 refusal_x_late | 3_gt25_lt100|not_late_gt25 | 45076 | 45076 | 5316 | 5316 | 11.79% | 11.79% | yes |

## 2026-12-22: Union review queue (incl. red flags), rounding check, split-half, and `run_07` `Select-String` audit (`D-30`)
- **Union queue (`SUM(n) = 307,511`, `SUM(TARGET) = 24,825`):**
  - `Tier 1` (`(refusal 25–99% AND share_late >25%) OR any_red_flag`): `13,316` (`4.33%`), `2,060` def (`8.30%`), `15.47% ± 0.61 pp`, `1.92×`, `+3.97 pp` vs random. Sub-cells: `349` both+rf (`24.64%`), `6,863` both only (`15.17%`), `2,068` single+rf (`19.97%`), `4,036` rf-only outside broad (`12.88%`).
  - `Tier 2` (`single broad signal, no red flag`): `66,903` (`21.76%`), `7,595` def (`30.59%`), `11.35% ± 0.24 pp`, `1.41×`, `+8.84 pp` vs random. Sub-cells: `43,979` + `172` + `18,126` + `4,432` + `194`.
  - `Combined queue` (`T1 + T2`): `80,219` (`26.09%`), `9,655` def (`38.89%`), `12.04% ± 0.23 pp`, `1.49×`, **`+12.81 pp` vs random**.
  - `Rest of train`: `227,292` (`73.91%`), `15,170` def (`61.11%`), `6.67% ± 0.10 pp`.
- **Band rounding check (`share_late > 25%`):** `1–6` = `15.3584% − 8.1451% = +7.2132 pp` (rounds to `15.4%` vs `8.1%`); `1–12` = `15.6882% − 8.5213% = +7.1669 pp`.
- **Split-half check (`seed=42`, sampling noise only):** Tier 1 `15.62%` vs `15.32%` (`|Δ|=0.29 pp`, reach `8.33%` vs `8.27%`); Tier 2 `11.25%` vs `11.45%` (`|Δ|=0.21 pp`, reach `30.08%` vs `31.12%`); Combined `11.98%` vs `12.10%` (`|Δ|=0.12 pp`, reach `38.40%` vs `39.39%`, `|Δ|=0.99 pp`).
- **`Select-String` on `run_07_reconcile_q1_q4.py`:** Matches `duckdb`/`applicant_base`/`installments_agg` in Section 2 (comparison queries, line 434+) and unused `import duckdb` (line 194) / `DB_PATH` (line 28); Section 1 (lines 1–431) performs zero DuckDB queries.

## 2026-12-23: Files reviewed per default found (`D-31`)
- `Random (all train)`: `307,511 / 24,825 = 12.39` (`12.4` files/default)
- `Rest of train`: `227,292 / 15,170 = 14.98` (`15.0` files/default)
- `Tier 2 (single broad, no red flag)`: `66,903 / 7,595 = 8.81` (`8.8` files/default)
- `Combined queue (T1 + T2)`: `80,219 / 9,655 = 8.31` (`8.3` files/default)
- `Tier 1 pilot (union)`: `13,316 / 2,060 = 6.46` (`6.5` files/default)
- Note: `overpaid` old -> new: `179,407 -> 17` (`179,390` eliminated); `DAYS_EMPLOYED = 365243`: `55,374 / 307,511 = 18.01%`.
