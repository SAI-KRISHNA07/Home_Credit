# Portfolio Health Memo: Home Credit Default Risk

To: Retail Credit Risk Team (hypothetical stakeholder) | Date: 2026-12-23 | Scope: `application_train` (307,511 approved loans; 24,825 defaults, 8.07%)

**Recommendation:** Pilot **Tier 1 first** as a pre-disbursement manual **review queue**, not an underwriting or auto-reject rule. Among already-approved applicants, Tier 1 (13,316, 4.3% of train) defaults at 15.47% ± 0.61 pp against 6.67% ± 0.10 pp for the unflagged baseline (227,292), capturing 8.3% of defaults at **6.5 files reviewed per default found** (versus 12.4 random). Keep Tier 2 (66,903, 8.8 files per default) for monitoring or a later expansion.

## Question

Among already-approved applicants, which prior-behavior signals separate higher default rates from the rest of the portfolio, and how many defaults does each reach per file reviewed?

## Three Findings

All numbers are associations inside approved loans, not causes. Signals overlap, so default shares do not add up.

1. **Broad signals reach far more defaults than narrow flags, at a lower lift per file.**
   Prior refusal share from 25% to 99% (exploratory cut-points) defaults at 12.31% against 7.07% for 0% refused, capturing 26.0% of defaults (52,462 applicants). Chronic lateness (`share_late > 25%`, DPD > 0) defaults at 12.30% against 7.70% for ≤25% late, capturing 15.3% of defaults (30,933 applicants). That late-share gap holds across history lengths and narrows over time: +7.21 pp in 1 to 6 installments (15.36% vs. 8.15%) down to +2.49 pp in 37+. Holding both broad signals (7,212 applicants, 15.63%) lands on roughly the same frontier as the three red flags below.

2. **Narrow red flags nearly double the default rate, but miss nearly 96% of defaults.**
   Among already-approved applicants, those with any of the three red flags (6,453, 2.1% of train: bureau currently overdue, short-paid, or all-NULL payment) default at 15.79% ± 0.89 pp against 7.68% ± 0.11 pp for complete-history applicants with no flag (244,341), capturing only 4.1% of defaults. Missing data moves in opposite directions across tables. No bureau file (44,020) sits above average at 10.12%, while no installment history (15,868) defaults at 5.98%; 94.2% of those are new to Home Credit, a group that defaults at 5.82%.

3. **Metric definitions change both reach and ranking.**
   Current bureau overdue (`CREDIT_DAY_OVERDUE > 0`) flags 1.1% of train, whereas historical `AMT_CREDIT_MAX_OVERDUE > 0` (65.5% of bureau rows NULL) flags 22.9% at 9.50% default (26.9% of defaults). On installments, `share_late > 25%` (12.30%, 15.3% reach) beats worst-ever 60+ (10.49%, 3.7%) and 30+ (10.68%, 8.1%) on both rate and reach; repeat and last-12 60+ overlap its confidence interval.

![Chart 1: Lift vs reach across candidate signals and proposed review queue](charts/01_lift_vs_reach.png)

![Chart 3: Delinquency definition comparison, rate vs reach](charts/03_q45_definition_comparison.png)

*Supporting charts (Chart 2 refusal bands, Chart 5 history-length check, Chart 4 descriptive-only age appendix) and full sub-cell tables are in `README.md`.*

## Recommendation: Pilot Tier 1 First

**Workflow step and action:** After an application clears the base scorecard and before final disbursement, route **Tier 1** files to manual verification (confirm open overdue bureau balances, recent income or bank stability, and explanations for prior refusals or short/missing payments). No gender and no age are used.

| Group | `n` (`%` train) | Defaults (`%` def) | Rate (± 95% CI) | Lift | Files / default |
|---|---:|---:|---:|---:|---:|
| Random review (all train) | 307,511 (100.0%) | 24,825 (100.0%) | 8.07% ± 0.10 pp | 1.00× | 12.4 |
| Rest of train (no flag) | 227,292 (73.9%) | 15,170 (61.1%) | 6.67% ± 0.10 pp | 0.83× | 15.0 |
| Tier 2 (single broad, no red flag) | 66,903 (21.8%) | 7,595 (30.6%) | 11.35% ± 0.24 pp | 1.41× | 8.8 |
| Combined queue (T1 + T2, expansion) | 80,219 (26.1%) | 9,655 (38.9%) | 12.04% ± 0.23 pp | 1.49× | 8.3 |
| **Tier 1 pilot (union)** | **13,316 (4.3%)** | **2,060 (8.3%)** | **15.47% ± 0.61 pp** | **1.92×** | **6.5** |

Tier 1 unions both broad signals (refusal share 25% to 99% and share late >25%) with the three red flags, nearly halving review cost per default versus random (6.5 vs. 12.4; note that 6.5 is simply 1 ÷ 15.47%, not an independent finding). Break-even requires **cost per file × 6.5 < share of defaults prevented × average loss per default**. This dataset lacks all three inputs, so the pilot must measure review cost per file, treatment effect (share prevented), and average loss per default. Expanding later to Tier 2 brings the combined queue to 38.9% of defaults (+12.8 pp over random), though most of that volume sits in the weaker 1.41× Tier 2 band. On two random halves, Tier 1 rate differed by 0.29 pp (reach 0.06 pp) and the combined queue differed by 0.12 pp (reach 0.99 pp); that tests sampling noise only, not the post-hoc cut-points.

## How I Made the Numbers Trustworthy

Every applicant join asserts 307,511 rows, and `run_07_reconcile_q1_q4.py` computes 69 Q1 to Q4 headline cells plus 200 × 20 window values in pandas from the raw CSVs before opening DuckDB read-only solely to compare SQL output (exact match). Both implementations were written from the same definitions, so matching catches coding bugs rather than a shared misreading of a definition. Fixing the multi-version installment collapse cut flagged overpayments from 179,407 to 17, and starting coverage from `application_train` exposed 44,020 missing bureau files instead of ~1,700. Full logs and prediction scores (6 right, 1 partly right, 1 wrong in letter) live in [`logs/reconciliation_log.md`](../logs/reconciliation_log.md) and [`decisions.md`](../decisions.md).

## Limitations

1. Approved-only data: rejected applicants have no outcomes, so selection bias cannot be measured.
2. No treatment effect: this data shows who defaults, not whether manual review prevents defaults. The pilot's job is to measure whether review changes outcomes (for example, using a held-out control slice inside Tier 1).
3. Associations only, never causes.
4. Exploratory cut-points (25%/50% refusal share, 5-day grace, `N = 12` window, Tier 1 union) need out-of-sample checks.
5. Current overdue is rare (1.1%); `file_not_currently_overdue` still hides past delinquency.
6. Gender is excluded; age is descriptive only in `README.md`, never proposed as a rule.
7. No time-based holdout; macro shifts could move rates.

## Next Steps

- Run a controlled pre-disbursement pilot on Tier 1 first (holding out a control slice) to measure whether review lowers defaults and confirm reviewer capacity at 6.5 files per default.
- Validate cut-points and Tier 1/Tier 2 lift on a time-based holdout.
- Collect proxy outcomes for rejected applicants to test selection bias.
- Add `bureau_balance` or `POS_CASH_balance` only if expected loss reduction exceeds the engineering cost.
