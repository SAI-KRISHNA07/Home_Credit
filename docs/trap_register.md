### Counting coverage against the wrong total
- Trap: a history table covers applicants outside the study population, so "table total minus train total" does not give the number missing from train.
- Caught by: recomputing from application_train with EXISTS, then reconciling to the full-table count.
- Fix: always count from the study population outward.
- Example (`bureau`, verified 2026-12-22): `263,491` train with bureau + `44,020` train without bureau = `307,511` baseline; cross-check `263,491` + `42,320` non-train bureau IDs = `305,811` distinct `SK_ID_CURR` in `bureau` (so `307,511 - 305,811 = 1,700` is wrong).

### Multi-version installment rows double-count payments (and fabricate "overpayments")
- Trap: in `installments_payments`, `89,897` `(SK_ID_PREV, NUM_INSTALMENT_NUMBER)` keys span multiple `NUM_INSTALMENT_VERSION` rows. In `89,593` of `89,594` same-payment pairs (`99.9989%`), Home Credit splits **`AMT_INSTALMENT`** across versions (`amt_old + amt_new = single payment`) while **repeating the single `AMT_PAYMENT`** on both rows. Both naive rollups fail:
  - Grouping by `(SK_ID_PREV, NUM_INSTALMENT_NUMBER, NUM_INSTALMENT_VERSION)` double-counts `~89.6k` events and produced **`179,407` fake "overpaid" installments**.
  - Grouping by `(SK_ID_PREV, NUM_INSTALMENT_NUMBER)` with naive `SUM(AMT_PAYMENT)` and `MAX(AMT_INSTALMENT)` doubles cash paid and drops part of the scheduled amount.
- Caught by: self-joining versioned pairs on `(SK_ID_PREV, NUM_INSTALMENT_NUMBER)` with `a.ver < b.ver` and checking `|paid_old - (amt_old + amt_new)| < 0.01`, then inspecting concrete sample rows (`SK_ID_PREV = 1000049, 1000081, 1000109, 1000117`).
- Fix: two-step version-aware collapse to `(SK_ID_PREV, NUM_INSTALMENT_NUMBER)` — collapse split payments *within* each version first, then `SUM(v_inst_amt)` across versions while deduplicating identical cross-version `(v_last_pay_date, v_total_paid)` payments to `MAX(v_total_paid)`.
- Validation (2026-12-22): `89,863 / 89,882` non-NULL multi-version installments (`99.9789%`) match `|inst_amt - total_paid| < 0.01` (`99.9622%` of all `89,897` incl. `15` NULL cases). Recomputed `n_overpaid` dropped from **`179,407` → `17`** (16 of the remaining 17 are 3-version rows where `MAX - MIN < 0.01` did not fire).

### Row-level "underpaid" illusion from split payments
- Trap: checking `AMT_PAYMENT < AMT_INSTALMENT` on raw `installments_payments` rows flags **`1,295,493` rows** as "underpaid", almost all of which are partial split payments that sum to the full installment (`640,503` of `640,737` same-version duplicate groups match `MAX(AMT_INSTALMENT)` within `0.01`).
- Caught by: collapsing split payments to installment level (`Q5.5` fix, `D-13`).
- Fix: only evaluate shortfall after collapsing to `(SK_ID_PREV, NUM_INSTALMENT_NUMBER)` — true short-paid count is **`2,934`**, not `1.3M`.

### Dropping short-paid installments biases delinquency downward
- Trap: excluding short-paid installments from DPD measures removes a heavily elevated-risk group (`2,488` train applicants with `>= 1` short-paid installment default at **`15.6752%`** vs. **`8.1223%`** for `history_no_short_paid`, `n = 289,155`).
- Caught by: checking applicant default rates by `short_paid_status` before locking `docs/metric_definitions.md`.
- Fix: keep `is_short_paid` flagged, **include** short-paid installments in primary DPD measures, and report a sensitivity check excluding them.

### Silently excluding NULL-payment installments hides an even higher-risk group
- Trap: `2,890` all-NULL collapsed installments (every `DAYS_INSTALMENT` precedes the application: `-2,922` to `-1`) have `DPD = NULL`, so naive SQL drops them. Those **`1,075` train applicants default at `18.1395%`** (`195` defaults) vs. **`8.1499%`** for `history_no_null_inst` (`n = 290,568`) — **more than 2.2×**, even higher than short-paid (`15.68%`) or currently overdue (`15.90%`).
- Caught by: applying the short-paid lesson to NULL payments before Day 2.
- Fix: never convert NULL payment dates to `0`, keep `has_null_payment_flag` and `n_no_payment_recorded`, and report both ways alongside DPD measures.

### `NTILE(5)` splits income ties arbitrarily (and cut-point bands aren't equal fifths)
- Trap: round-number incomes cluster heavily (`135,000`, `225,000`), so `NTILE(5)` assigns identical incomes to different bands arbitrarily. Conversely, `QUANTILE_CONT` threshold bands keep ties intact but are **not equal fifths** (`35,453` to `85,756`).
- Caught by: checking `QUANTILE_CONT` cut-points (`p20 = 99,000`, `p40 = 135,000`, `p60 = 162,000`, `p80 = 225,000`) and resulting band counts.
- Fix: assign bands by `QUANTILE_CONT` thresholds (`B1: 63,671`, `B2: 85,756`, `B3: 35,453`, `B4: 75,513`, `B5: 47,118`) and call them **"income bands from quintile cut-points"**, never "equal fifths" or "quintiles".

### "No history" does not mean "risky" everywhere
- Trap: tempting to generalize from `bureau` (`no_bureau_file` = **`10.1249%`**, `n = 44,020` vs. `has_bureau_file` = `7.7301%`) that missing history always means higher default risk.
- Counter-evidence: `no_installment_history` has the **lowest** default rate (`5.9806%`, `n = 15,868`, vs. `8.1223%` for `history_no_short_paid`).
- Fix: never claim "no history is risky" generally in the memo, and do not speculate on *why* until investigated.

### Matching marginals do NOT imply nested subsets (`day_flag` vs. `amt_flag`)
- Trap: in `Q2.3`, `CREDIT_DAY_OVERDUE > 0` flags `3,397` applicants (`540` defaults) and `AMT_CREDIT_SUM_OVERDUE > 0` flags `3,334` applicants (`540` defaults). It is tempting to assume the 63 extra applicants in the first group simply had `0` defaults.
- Reality (verified via 2×2 cross-tab, 2026-12-22): `(True, True) = 3,137` (`513` defaults, `16.35%`), `(True, False) = 260` (**`27` defaults**, `10.38%`), `(False, True) = 197` (**`27` defaults**, `13.71%`). The two off-diagonal groups simply happened by coincidence to hold identical `27` defaults!
- Fix: never infer set inclusion from marginal counts; run the 2×2 cross-tab.

### Regulated attribute caution: Age in underwriting recommendations
- Trap: age (`Q1.2` / `Q1.6`) shows a steep gradient (`11.44%` → `4.47%` among non-placeholders), making it tempting as a policy lever.
- Handling: in US consumer lending, age is generally also a regulated attribute (flagged as a compliance caution, not legal advice). Present age strictly descriptively (*"not proposed as an underwriting rule"*), and base recommendations on behavior (refusals, delinquency, payment history).

### Misleading label: "no overdue" vs. "not currently overdue"
- Trap: `bureau.CREDIT_DAY_OVERDUE > 0` flags only **currently overdue** accounts at application time (`3,397` / `307,511` = `1.10%`). Labelling the remaining `260,094` applicants `file_no_overdue` falsely implies clean past history when `AMT_CREDIT_MAX_OVERDUE > 0` flags `70,440` applicants (`9.4960%` default rate).
- Fix: rename the bucket `file_not_currently_overdue`, collapse tiny `2–3` (`n = 201`) and `4+` (`n = 19`) count bands into `2+` (`n = 220`) for headline reporting, and state plainly in the memo that current overdue is rare.

