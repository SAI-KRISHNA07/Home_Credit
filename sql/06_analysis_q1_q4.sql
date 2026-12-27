-- 06_analysis_q1_q4.sql
-- Day 3: Portfolio-health descriptive analysis queries (Q1-Q3 implemented;
-- Q4 reserved below for the user to draft after writing predictions first).
--
-- Scope rules (AGENTS.md / docs/metric_definitions.md):
--   - All rates are scoped to ALREADY-APPROVED applicants in applicant_base
--     (n = 307,511; 24,825 defaults = 8.07%). Selection bias applies: rejected
--     applicants have no repayment outcomes here.
--   - Associations only, never causal claims.
--   - Precision columns on every query:
--       lift_vs_overall   = segment rate / overall baseline rate (8.07%)
--       ci95_halfwidth_pp = rough normal-approx 95% CI half-width (pp)
--       few_defaults      = SUM(TARGET) < 100 (flags noisy rates by default
--                           count, not applicant count)
--   - Protected attributes (CODE_GENDER) excluded.
--   - Missing history is never turned into zero.
--
-- Run via: python run_06_analysis_q1_q4.py (read-only on home_credit.duckdb;
-- writes full output to logs/analysis_q1_q3_output.txt).

-- =============================================================================
-- Q1: OVERALL DEFAULT RATE AND SEGMENT VARIATION
-- =============================================================================

-- Q1.1: Overall baseline default rate across all already-approved applicants.
-- Answers: What is the portfolio-wide benchmark rate every segment compares to?
SELECT
    'overall' AS segment,
    COUNT(*) AS n,
    SUM(TARGET) AS n_defaults,
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2) AS default_rate_pct,
    ROUND(100.0 * SUM(TARGET) / SUM(SUM(TARGET)) OVER (), 2) AS pct_of_all_defaults,
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM applicant_base), 2) AS lift_vs_overall,
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2) AS ci95_halfwidth_pp,
    SUM(TARGET) < 100 AS few_defaults
FROM applicant_base;

-- Q1.2: Default rate by 10-year age band (half-open intervals [20,30)..60+).
-- Answers: How does default rate vary across applicant age bands?
SELECT
    age_band,
    COUNT(*) AS n,
    SUM(TARGET) AS n_defaults,
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2) AS default_rate_pct,
    ROUND(100.0 * SUM(TARGET) / SUM(SUM(TARGET)) OVER (), 2) AS pct_of_all_defaults,
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM applicant_base), 2) AS lift_vs_overall,
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2) AS ci95_halfwidth_pp,
    SUM(TARGET) < 100 AS few_defaults
FROM applicant_base
GROUP BY age_band
ORDER BY age_band;

-- Q1.3: Default rate by income band from QUANTILE_CONT quintile cut-points
-- (NOT equal fifths — B1-B5 span 35,453 to 85,756 due to round-income ties).
-- Answers: How does default rate vary across income bands (outlier-safe)?
SELECT
    income_band,
    MIN(AMT_INCOME_TOTAL) AS min_income,
    MAX(AMT_INCOME_TOTAL) AS max_income,
    COUNT(*) AS n,
    SUM(TARGET) AS n_defaults,
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2) AS default_rate_pct,
    ROUND(100.0 * SUM(TARGET) / SUM(SUM(TARGET)) OVER (), 2) AS pct_of_all_defaults,
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM applicant_base), 2) AS lift_vs_overall,
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2) AS ci95_halfwidth_pp,
    SUM(TARGET) < 100 AS few_defaults
FROM applicant_base
GROUP BY income_band
ORDER BY income_band;

-- Q1.4: Default rate by loan contract type (Cash loans vs. Revolving loans).
-- Answers: How does default rate differ between loan products?
SELECT
    NAME_CONTRACT_TYPE,
    COUNT(*) AS n,
    SUM(TARGET) AS n_defaults,
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2) AS default_rate_pct,
    ROUND(100.0 * SUM(TARGET) / SUM(SUM(TARGET)) OVER (), 2) AS pct_of_all_defaults,
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM applicant_base), 2) AS lift_vs_overall,
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2) AS ci95_halfwidth_pp,
    SUM(TARGET) < 100 AS few_defaults
FROM applicant_base
GROUP BY NAME_CONTRACT_TYPE
ORDER BY NAME_CONTRACT_TYPE;

-- Q1.5: Default rate by DAYS_EMPLOYED placeholder flag (365243 = Pensioner /
-- Unemployed; verified 1:1 overlap with ORGANIZATION_TYPE = 'XNA').
-- Answers: Keeping the placeholder as its own segment (never dropped or
-- averaged in), how does it compare to normal negative employment tenure?
SELECT
    is_days_employed_placeholder,
    COUNT(*) AS n,
    SUM(TARGET) AS n_defaults,
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2) AS default_rate_pct,
    ROUND(100.0 * SUM(TARGET) / SUM(SUM(TARGET)) OVER (), 2) AS pct_of_all_defaults,
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM applicant_base), 2) AS lift_vs_overall,
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2) AS ci95_halfwidth_pp,
    SUM(TARGET) < 100 AS few_defaults
FROM applicant_base
GROUP BY is_days_employed_placeholder
ORDER BY is_days_employed_placeholder;

-- Q1.6: Cross-tab age_band x is_days_employed_placeholder.
-- Answers: Does the pensioner placeholder (5.40%) explain the 60+ drop in Q1.2,
-- or does the age gradient persist among non-placeholder applicants too?
SELECT
    age_band,
    is_days_employed_placeholder,
    COUNT(*) AS n,
    SUM(TARGET) AS n_defaults,
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2) AS default_rate_pct,
    ROUND(100.0 * SUM(TARGET) / SUM(SUM(TARGET)) OVER (), 2) AS pct_of_all_defaults,
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM applicant_base), 2) AS lift_vs_overall,
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2) AS ci95_halfwidth_pp,
    SUM(TARGET) < 100 AS few_defaults
FROM applicant_base
GROUP BY age_band, is_days_employed_placeholder
ORDER BY age_band, is_days_employed_placeholder;

-- =============================================================================
-- Q2: EXTERNAL CREDIT HISTORY (bureau) VS. DEFAULT
-- =============================================================================

-- Q2.1: Default rate by primary three-bucket bureau history status
-- (primary overdue rule: CREDIT_DAY_OVERDUE > 0 = CURRENTLY overdue; rare: 1.1%).
-- Answers: How does missing bureau file compare to not-currently-overdue and
-- currently-overdue applicants?
SELECT
    bureau_status,
    COUNT(*) AS n,
    SUM(TARGET) AS n_defaults,
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2) AS default_rate_pct,
    ROUND(100.0 * SUM(TARGET) / SUM(SUM(TARGET)) OVER (), 2) AS pct_of_all_defaults,
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM applicant_base), 2) AS lift_vs_overall,
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2) AS ci95_halfwidth_pp,
    SUM(TARGET) < 100 AS few_defaults
FROM applicant_base
GROUP BY bureau_status
ORDER BY bureau_status;

-- Q2.2: Default rate by headline currently-overdue account count band
-- (collapses 2-3 [n=201, 67 defaults] and 4+ [n=19, 13 defaults] into 2+ [n=220, 80 defaults]).
-- Answers: Within bureau-file holders, do more currently-overdue accounts
-- associate with higher default rates? (Note: 2+ still has few_defaults = TRUE.)
SELECT
    bureau_overdue_cnt_band,
    COUNT(*) AS n,
    SUM(TARGET) AS n_defaults,
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2) AS default_rate_pct,
    ROUND(100.0 * SUM(TARGET) / SUM(SUM(TARGET)) OVER (), 2) AS pct_of_all_defaults,
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM applicant_base), 2) AS lift_vs_overall,
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2) AS ci95_halfwidth_pp,
    SUM(TARGET) < 100 AS few_defaults
FROM applicant_base
GROUP BY bureau_overdue_cnt_band
ORDER BY bureau_overdue_cnt_band;

-- Q2.2b: Footnote-only split of 2+ into 2-3 vs. 4+ currently overdue accounts.
-- Answers: Shows exact cell sizes & wide CI95 half-widths behind the 2+ band.
SELECT
    CASE
        WHEN bureau_status = 'no_bureau_file' THEN 'no_bureau_file'
        WHEN bureau_curr_overdue_cnt = 0 THEN '0_not_currently_overdue'
        WHEN bureau_curr_overdue_cnt = 1 THEN '1_currently_overdue'
        WHEN bureau_curr_overdue_cnt BETWEEN 2 AND 3 THEN '2-3_currently_overdue'
        ELSE '4+_currently_overdue'
    END AS overdue_cnt_detail,
    COUNT(*) AS n,
    SUM(TARGET) AS n_defaults,
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2) AS default_rate_pct,
    ROUND(100.0 * SUM(TARGET) / SUM(SUM(TARGET)) OVER (), 2) AS pct_of_all_defaults,
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM applicant_base), 2) AS lift_vs_overall,
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2) AS ci95_halfwidth_pp,
    SUM(TARGET) < 100 AS few_defaults
FROM applicant_base
GROUP BY 1
ORDER BY 1;

-- Q2.3: Bureau overdue-definition sensitivity ("definitions change the conclusion").
-- Compares primary CREDIT_DAY_OVERDUE > 0 against AMT_CREDIT_SUM_OVERDUE > 0
-- and historical AMT_CREDIT_MAX_OVERDUE > 0 as a 5-BUCKET split because
-- 96,171 applicants have partial NULLs with zero positive among non-NULLs
-- (only 17,275 applicants have ALL bureau records verified zero!).
-- Answers: How sharply do flagged volume, default rate, and share of all
-- defaults shift depending on which bureau column defines "overdue"?
SELECT
    'primary: CREDIT_DAY_OVERDUE > 0' AS definition,
    bureau_status AS bucket,
    COUNT(*) AS n,
    SUM(TARGET) AS n_defaults,
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2) AS default_rate_pct,
    ROUND(100.0 * SUM(TARGET) / SUM(SUM(TARGET)) OVER (), 2) AS pct_of_all_defaults,
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM applicant_base), 2) AS lift_vs_overall,
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2) AS ci95_halfwidth_pp,
    SUM(TARGET) < 100 AS few_defaults
FROM applicant_base
GROUP BY bureau_status
UNION ALL
SELECT
    'sens_1: AMT_CREDIT_SUM_OVERDUE > 0',
    CASE
        WHEN bureau_status = 'no_bureau_file' THEN 'no_bureau_file'
        WHEN bureau_amt_overdue_cnt = 0 THEN 'file_not_currently_overdue'
        ELSE 'file_currently_overdue'
    END,
    COUNT(*),
    SUM(TARGET),
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2),
    ROUND(100.0 * SUM(TARGET) / SUM(SUM(TARGET)) OVER (), 2),
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM applicant_base), 2),
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2),
    SUM(TARGET) < 100
FROM applicant_base
GROUP BY 2
UNION ALL
SELECT
    'sens_2: AMT_CREDIT_MAX_OVERDUE > 0 (5-bucket)',
    CASE
        WHEN bureau_status = 'no_bureau_file' THEN '1_no_bureau_file'
        WHEN bureau_max_overdue_pos_cnt > 0 THEN '2_file_ever_max_overdue_gt0'
        WHEN bureau_max_overdue_non_null_cnt = 0 THEN '3_file_all_null_unknown'
        WHEN bureau_max_overdue_non_null_cnt < bureau_record_cnt THEN '4_file_partial_null_no_positive'
        ELSE '5_file_all_records_verified_zero'
    END,
    COUNT(*),
    SUM(TARGET),
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2),
    ROUND(100.0 * SUM(TARGET) / SUM(SUM(TARGET)) OVER (), 2),
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM applicant_base), 2),
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2),
    SUM(TARGET) < 100
FROM applicant_base
GROUP BY 2
ORDER BY definition, bucket;

-- =============================================================================
-- Q3: PREVIOUS APPLICATION OUTCOMES (previous_application) VS. DEFAULT
-- =============================================================================

-- Q3.1: Default rate by three-bucket previous-application status.
-- Answers: How does a prior refusal associate with default on the current
-- approved loan, keeping "no previous applications" separate?
SELECT
    prev_app_status,
    COUNT(*) AS n,
    SUM(TARGET) AS n_defaults,
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2) AS default_rate_pct,
    ROUND(100.0 * SUM(TARGET) / SUM(SUM(TARGET)) OVER (), 2) AS pct_of_all_defaults,
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM applicant_base), 2) AS lift_vs_overall,
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2) AS ci95_halfwidth_pp,
    SUM(TARGET) < 100 AS few_defaults
FROM applicant_base
GROUP BY prev_app_status
ORDER BY prev_app_status;

-- Q3.2: Previous refusals controlled for application volume (prev_app_cnt band).
-- Answers: Is the higher default rate for prior refusals just a side effect of
-- having more previous applications?
SELECT
    CASE
        WHEN prev_app_cnt IS NULL THEN '0_no_prev_app'
        WHEN prev_app_cnt = 1 THEN '1_app'
        WHEN prev_app_cnt BETWEEN 2 AND 3 THEN '2-3_apps'
        WHEN prev_app_cnt BETWEEN 4 AND 6 THEN '4-6_apps'
        ELSE '7+_apps'
    END AS prev_cnt_band,
    prev_app_status,
    COUNT(*) AS n,
    SUM(TARGET) AS n_defaults,
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2) AS default_rate_pct,
    ROUND(100.0 * SUM(TARGET) / SUM(SUM(TARGET)) OVER (), 2) AS pct_of_all_defaults,
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM applicant_base), 2) AS lift_vs_overall,
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2) AS ci95_halfwidth_pp,
    SUM(TARGET) < 100 AS few_defaults
FROM applicant_base
GROUP BY 1, 2
ORDER BY 1, 2;

-- Q3.3: Default rate by refusal_share band (EXPLORATORY post-hoc cut-points).
-- Formula (docs/metric_definitions.md §7.2): prev_refused_cnt / prev_app_cnt
-- (denominator includes Approved, Refused, Canceled, and Unused offer).
-- Note: 100pct_refused (n = 435, 48 defaults, rough 95% CI ±3 pp [2.94 pp];
-- within-history n = 226 subgroup is ±4 pp) is SMALL and unreliable — do NOT
-- build conclusions on its dip below 50-99%. Lead with the large >25% to <100% bands.
SELECT
    CASE
        WHEN prev_app_cnt IS NULL THEN '0_no_prev_app'
        WHEN prev_refused_cnt = 0 THEN '1_0pct_refused'
        WHEN 1.0 * prev_refused_cnt / prev_app_cnt <= 0.25 THEN '2_gt0_to_25pct'
        WHEN 1.0 * prev_refused_cnt / prev_app_cnt <= 0.50 THEN '3_gt25_to_50pct'
        WHEN 1.0 * prev_refused_cnt / prev_app_cnt <  1.00 THEN '4_gt50_to_lt100pct'
        ELSE '5_100pct_refused_small_unreliable'
    END AS refusal_share_band,
    COUNT(*) AS n,
    SUM(TARGET) AS n_defaults,
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2) AS default_rate_pct,
    ROUND(100.0 * SUM(TARGET) / SUM(SUM(TARGET)) OVER (), 2) AS pct_of_all_defaults,
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM applicant_base), 2) AS lift_vs_overall,
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2) AS ci95_halfwidth_pp,
    SUM(TARGET) < 100 AS few_defaults
FROM applicant_base
GROUP BY 1
ORDER BY 1;

-- Q3.4: Cross-tab prev_app_status x inst_history_status ("new to Home Credit").
-- Answers: Does the low rate for no_installment_history belong to the missing
-- table, or specifically to applicants new to Home Credit?
SELECT
    prev_app_status,
    inst_history_status,
    COUNT(*) AS n,
    SUM(TARGET) AS n_defaults,
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2) AS default_rate_pct,
    ROUND(100.0 * SUM(TARGET) / SUM(SUM(TARGET)) OVER (), 2) AS pct_of_all_defaults,
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM applicant_base), 2) AS lift_vs_overall,
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2) AS ci95_halfwidth_pp,
    SUM(TARGET) < 100 AS few_defaults
FROM applicant_base
GROUP BY prev_app_status, inst_history_status
ORDER BY prev_app_status, inst_history_status;

-- Q3.5: History-aware exploratory combined 3 red flags (precision vs. reach).
-- Answers: How does any_red_flag (currently overdue OR short-paid OR NULL-pay)
-- compare against complete_history_no_flag (NOT pooled FALSE)?
-- Do NOT blend incomplete_history_no_flag subgroups in the memo.
SELECT
    red_flag_status,
    COUNT(*) AS n,
    SUM(TARGET) AS n_defaults,
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2) AS default_rate_pct,
    ROUND(100.0 * SUM(TARGET) / SUM(SUM(TARGET)) OVER (), 2) AS pct_of_all_defaults,
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM applicant_base), 2) AS lift_vs_overall,
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2) AS ci95_halfwidth_pp,
    SUM(TARGET) < 100 AS few_defaults
FROM applicant_base
GROUP BY red_flag_status
ORDER BY red_flag_status;

-- =============================================================================
-- Q4: PAYMENT BEHAVIOUR (installments_agg) — PRE-REGISTERED PREDICTIONS & SQL
-- =============================================================================
-- PRE-RUN PREDICTIONS (locked BEFORE running Q4; score honestly afterwards —
-- do NOT edit these after seeing results; if reworded, mark as changed):
--   P1 (Severity / worst-ever DPD): Expect default rate to rise monotonically
--       from on_time -> 1-30 -> 31-59 -> 60+, with 60+ showing the highest lift
--       among DPD buckets — but because 60+ only holds 8,763 applicants (2.8%
--       of train), it will capture a small share of all 24,825 defaults
--       (precision > reach). Meanwhile 1-30 (136,113 applicants, 44.3%) is so
--       broad that its rate may sit close to or slightly above baseline.
--   P2 (Worst-ever vs. share late): Expect frequent lateness (share_late > 25%)
--       to show a stronger/cleaner default lift than merely "ever 1-30 days
--       late", because one isolated 2-day slip inflates worst-ever DPD into
--       1-30 even for an otherwise reliable payer.
--   P3 (60+ event count): Expect 2+ events of 60+ DPD to carry a higher default
--       rate than 1 event, though the 2+ cell may be relatively small (watch
--       few_defaults and ci95_halfwidth_pp).
--   P4 (Recent-12 vs. full history — REWRITTEN to be falsifiable): Recent-12
--       60+ (r12_cnt_dpd60_incl_sp >= 1) will flag FEWER applicants AND have a
--       HIGHER default rate than full-history 60+ (cnt_dpd60_incl_sp >= 1).
--       Caveat: applicants with <= 12 eligible installments have identical
--       recent-12 and full-history values, so differences only appear among
--       longer histories.
--   P5_new (Short-paid sensitivity — REWRITTEN to be falsifiable): Excluding
--       short-paid installments moves NO worst-DPD bucket's default rate by
--       more than 0.30 pp.
--   P7 (Volume confound — Q4.9): The ever-60+ default-rate gap persists inside
--       every installment-count band (1-12, 13-36, 37-100, 100+), even though
--       the share of applicants hitting ever-60+ rises with history length.
--   P8 (5-day grace period — Q4.10, EXPLORATORY): share_late_dpd5 > 25% gets
--       HIGHER default-rate lift than share_late_dpd0 > 25%, because 1-5 day
--       slips add noise.
--
-- Notes (NOT scored predictions — facts/design checks already known):
--   - Old P5 note: 2,488 applicants have short-paid installments (15.68% def).
--   - Old P6 note: 1,075 applicants have all-NULL payment installments (18.14%).
--
-- Safety: Every CASE below uses explicit WHEN conditions plus a final
-- ELSE 'UNEXPECTED' (asserted = 0 in run_06_analysis_q1_q4.py). All column names
-- and bucket labels verified via DESCRIBE and DISTINCT on installments_agg.
-- Share-late cut-points (0%, 10%, 25%) and inst_cnt_band cut-points (12, 36, 100)
-- are pre-specified judgment-call bands (not tuned after seeing results).

-- Q4.1: Default rate by worst-ever DPD bucket (PRIMARY: incl. short-paid).
-- Answers: How does the worst single delinquency in an applicant's prior
-- installment history associate with default on the current approved loan?
SELECT
    CASE worst_dpd_bucket_incl_sp
        WHEN 'no_history' THEN '1_no_history'
        WHEN 'no_eligible_installments' THEN '2_no_eligible_installments'
        WHEN 'on_time' THEN '3_on_time'
        WHEN '1-30' THEN '4_1-30'
        WHEN '31-59' THEN '5_31-59'
        WHEN '60+' THEN '6_60+'
        ELSE 'UNEXPECTED'
    END AS worst_dpd_bucket,
    COUNT(*) AS n,
    SUM(TARGET) AS n_defaults,
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2) AS default_rate_pct,
    ROUND(100.0 * SUM(TARGET) / SUM(SUM(TARGET)) OVER (), 2) AS pct_of_all_defaults,
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM installments_agg), 2) AS lift_vs_overall,
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2) AS ci95_halfwidth_pp,
    SUM(TARGET) < 100 AS few_defaults
FROM installments_agg
GROUP BY 1
ORDER BY 1;

-- Q4.2: Default rate by count of 60+ DPD events (PRIMARY: incl. short-paid).
-- Answers: Does repeated severe delinquency (2+ events of 60+ DPD) separate
-- risk more sharply than a single 60+ event?
SELECT
    CASE
        WHEN worst_dpd_bucket_incl_sp = 'no_history' THEN '0_no_history'
        WHEN worst_dpd_bucket_incl_sp = 'no_eligible_installments' THEN '1_no_eligible_installments'
        WHEN cnt_dpd60_incl_sp = 0 THEN '2_0_events'
        WHEN cnt_dpd60_incl_sp = 1 THEN '3_1_event'
        WHEN cnt_dpd60_incl_sp >= 2 THEN '4_2+_events'
        ELSE 'UNEXPECTED'
    END AS dpd60_event_band,
    COUNT(*) AS n,
    SUM(TARGET) AS n_defaults,
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2) AS default_rate_pct,
    ROUND(100.0 * SUM(TARGET) / SUM(SUM(TARGET)) OVER (), 2) AS pct_of_all_defaults,
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM installments_agg), 2) AS lift_vs_overall,
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2) AS ci95_halfwidth_pp,
    SUM(TARGET) < 100 AS few_defaults
FROM installments_agg
GROUP BY 1
ORDER BY 1;

-- Q4.3: Default rate by share of installments paid late (PRIMARY: DPD > 0, incl. short-paid).
-- Answers: Does chronic lateness (share of installments late) tell a clearer
-- story than worst-ever DPD alone?
SELECT
    CASE
        WHEN worst_dpd_bucket_incl_sp = 'no_history' THEN '0_no_history'
        WHEN worst_dpd_bucket_incl_sp = 'no_eligible_installments' THEN '1_no_eligible_installments'
        WHEN share_late_incl_sp = 0 THEN '2_0pct_late'
        WHEN share_late_incl_sp > 0 AND share_late_incl_sp <= 0.10 THEN '3_gt0_to_10pct'
        WHEN share_late_incl_sp > 0.10 AND share_late_incl_sp <= 0.25 THEN '4_gt10_to_25pct'
        WHEN share_late_incl_sp > 0.25 THEN '5_gt25pct_late'
        ELSE 'UNEXPECTED'
    END AS share_late_band,
    COUNT(*) AS n,
    SUM(TARGET) AS n_defaults,
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2) AS default_rate_pct,
    ROUND(100.0 * SUM(TARGET) / SUM(SUM(TARGET)) OVER (), 2) AS pct_of_all_defaults,
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM installments_agg), 2) AS lift_vs_overall,
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2) AS ci95_halfwidth_pp,
    SUM(TARGET) < 100 AS few_defaults
FROM installments_agg
GROUP BY 1
ORDER BY 1;

-- Q4.4: Recent-12 window (N = 12, judgment call): worst DPD bucket (PRIMARY).
-- Answers: When restricted to the 12 most recent eligible installments, how do
-- bucket sizes and default rates compare to full-history worst-ever DPD (Q4.1)?
SELECT
    CASE r12_worst_dpd_bucket_incl_sp
        WHEN 'no_history' THEN '1_no_history'
        WHEN 'no_eligible_installments' THEN '2_no_eligible_installments'
        WHEN 'on_time' THEN '3_on_time'
        WHEN '1-30' THEN '4_1-30'
        WHEN '31-59' THEN '5_31-59'
        WHEN '60+' THEN '6_60+'
        ELSE 'UNEXPECTED'
    END AS r12_worst_dpd_bucket,
    COUNT(*) AS n,
    SUM(TARGET) AS n_defaults,
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2) AS default_rate_pct,
    ROUND(100.0 * SUM(TARGET) / SUM(SUM(TARGET)) OVER (), 2) AS pct_of_all_defaults,
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM installments_agg), 2) AS lift_vs_overall,
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2) AS ci95_halfwidth_pp,
    SUM(TARGET) < 100 AS few_defaults
FROM installments_agg
GROUP BY 1
ORDER BY 1;

-- Q4.4b: Recent-12 share late (PRIMARY: DPD > 0, incl. short-paid).
-- Answers: Does recent-12 chronic lateness outperform full-history share late?
SELECT
    CASE
        WHEN r12_worst_dpd_bucket_incl_sp = 'no_history' THEN '0_no_history'
        WHEN r12_worst_dpd_bucket_incl_sp = 'no_eligible_installments' THEN '1_no_eligible_installments'
        WHEN r12_share_late_incl_sp = 0 THEN '2_0pct_late'
        WHEN r12_share_late_incl_sp > 0 AND r12_share_late_incl_sp <= 0.10 THEN '3_gt0_to_10pct'
        WHEN r12_share_late_incl_sp > 0.10 AND r12_share_late_incl_sp <= 0.25 THEN '4_gt10_to_25pct'
        WHEN r12_share_late_incl_sp > 0.25 THEN '5_gt25pct_late'
        ELSE 'UNEXPECTED'
    END AS r12_share_late_band,
    COUNT(*) AS n,
    SUM(TARGET) AS n_defaults,
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2) AS default_rate_pct,
    ROUND(100.0 * SUM(TARGET) / SUM(SUM(TARGET)) OVER (), 2) AS pct_of_all_defaults,
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM installments_agg), 2) AS lift_vs_overall,
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2) AS ci95_halfwidth_pp,
    SUM(TARGET) < 100 AS few_defaults
FROM installments_agg
GROUP BY 1
ORDER BY 1;

-- Q4.5: Side-by-side "definitions change the conclusion" comparison table.
-- Answers: Across all four delinquency definitions (plus recent-12), how do
-- flagged volume (reach), default rate, lift, and share of all defaults shift?
SELECT
    '1_ever_any_late (dpd > 0)' AS measure,
    COUNT(*) AS n,
    SUM(TARGET) AS n_defaults,
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2) AS default_rate_pct,
    ROUND(100.0 * SUM(TARGET) / (SELECT SUM(TARGET) FROM installments_agg), 2) AS pct_of_all_defaults,
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM installments_agg), 2) AS lift_vs_overall,
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2) AS ci95_halfwidth_pp,
    SUM(TARGET) < 100 AS few_defaults
FROM installments_agg
WHERE max_dpd_incl_sp > 0
UNION ALL
SELECT
    '2_ever_30plus (dpd >= 31)',
    COUNT(*), SUM(TARGET),
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2),
    ROUND(100.0 * SUM(TARGET) / (SELECT SUM(TARGET) FROM installments_agg), 2),
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM installments_agg), 2),
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2),
    SUM(TARGET) < 100
FROM installments_agg
WHERE max_dpd_incl_sp >= 31
UNION ALL
SELECT
    '3_ever_60plus (cnt_dpd60 >= 1)',
    COUNT(*), SUM(TARGET),
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2),
    ROUND(100.0 * SUM(TARGET) / (SELECT SUM(TARGET) FROM installments_agg), 2),
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM installments_agg), 2),
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2),
    SUM(TARGET) < 100
FROM installments_agg
WHERE cnt_dpd60_incl_sp >= 1
UNION ALL
SELECT
    '4_ever_60plus_repeat (cnt_dpd60 >= 2)',
    COUNT(*), SUM(TARGET),
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2),
    ROUND(100.0 * SUM(TARGET) / (SELECT SUM(TARGET) FROM installments_agg), 2),
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM installments_agg), 2),
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2),
    SUM(TARGET) < 100
FROM installments_agg
WHERE cnt_dpd60_incl_sp >= 2
UNION ALL
SELECT
    '5_share_late_gt25pct (full history)',
    COUNT(*), SUM(TARGET),
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2),
    ROUND(100.0 * SUM(TARGET) / (SELECT SUM(TARGET) FROM installments_agg), 2),
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM installments_agg), 2),
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2),
    SUM(TARGET) < 100
FROM installments_agg
WHERE share_late_incl_sp > 0.25
UNION ALL
SELECT
    '6_r12_any_late (last 12)',
    COUNT(*), SUM(TARGET),
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2),
    ROUND(100.0 * SUM(TARGET) / (SELECT SUM(TARGET) FROM installments_agg), 2),
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM installments_agg), 2),
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2),
    SUM(TARGET) < 100
FROM installments_agg
WHERE r12_max_dpd_incl_sp > 0
UNION ALL
SELECT
    '7_r12_60plus (last 12)',
    COUNT(*), SUM(TARGET),
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2),
    ROUND(100.0 * SUM(TARGET) / (SELECT SUM(TARGET) FROM installments_agg), 2),
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM installments_agg), 2),
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2),
    SUM(TARGET) < 100
FROM installments_agg
WHERE r12_cnt_dpd60_incl_sp >= 1
UNION ALL
SELECT
    '8_r12_share_late_gt25pct (last 12)',
    COUNT(*), SUM(TARGET),
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2),
    ROUND(100.0 * SUM(TARGET) / (SELECT SUM(TARGET) FROM installments_agg), 2),
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM installments_agg), 2),
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2),
    SUM(TARGET) < 100
FROM installments_agg
WHERE r12_share_late_incl_sp > 0.25
ORDER BY measure;

-- Q4.6: Sensitivity check — primary (incl. short-paid) vs. excl. short-paid
-- on worst-ever DPD bucket ("report both ways"; tests P5_new: <= 0.30 pp shift).
-- Answers: Does dropping short-paid installments visibly shift DPD bucket rates?
SELECT
    'incl_short_paid' AS variant,
    CASE worst_dpd_bucket_incl_sp
        WHEN 'no_history' THEN '1_no_history'
        WHEN 'no_eligible_installments' THEN '2_no_eligible_installments'
        WHEN 'on_time' THEN '3_on_time'
        WHEN '1-30' THEN '4_1-30'
        WHEN '31-59' THEN '5_31-59'
        WHEN '60+' THEN '6_60+'
        ELSE 'UNEXPECTED'
    END AS bucket,
    COUNT(*) AS n,
    SUM(TARGET) AS n_defaults,
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2) AS default_rate_pct,
    ROUND(100.0 * SUM(TARGET) / SUM(SUM(TARGET)) OVER (), 2) AS pct_of_all_defaults,
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM installments_agg), 2) AS lift_vs_overall,
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2) AS ci95_halfwidth_pp,
    SUM(TARGET) < 100 AS few_defaults
FROM installments_agg
GROUP BY 2
UNION ALL
SELECT
    'excl_short_paid',
    CASE worst_dpd_bucket_excl_sp
        WHEN 'no_history' THEN '1_no_history'
        WHEN 'no_eligible_installments' THEN '2_no_eligible_installments'
        WHEN 'on_time' THEN '3_on_time'
        WHEN '1-30' THEN '4_1-30'
        WHEN '31-59' THEN '5_31-59'
        WHEN '60+' THEN '6_60+'
        ELSE 'UNEXPECTED'
    END,
    COUNT(*), SUM(TARGET),
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2),
    ROUND(100.0 * SUM(TARGET) / SUM(SUM(TARGET)) OVER (), 2),
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM installments_agg), 2),
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2),
    SUM(TARGET) < 100
FROM installments_agg
GROUP BY 2
ORDER BY variant, bucket;

-- Q4.7: NULL-payment reporting ("both ways", docs/metric_definitions.md §5).
-- Answers: How do the 1,075 applicants with >= 1 all-NULL payment installment
-- sit relative to applicants with no NULL payment across worst-ever DPD buckets?
SELECT
    CASE
        WHEN inst_history_status = 'no_installment_history' THEN '0_no_history'
        WHEN has_null_payment_flag = TRUE THEN '1_has_null_payment_inst'
        WHEN has_null_payment_flag = FALSE AND worst_dpd_bucket_incl_sp = 'no_eligible_installments' THEN '2_no_null_no_eligible'
        WHEN has_null_payment_flag = FALSE AND worst_dpd_bucket_incl_sp = 'on_time' THEN '3_no_null_on_time'
        WHEN has_null_payment_flag = FALSE AND worst_dpd_bucket_incl_sp = '1-30' THEN '4_no_null_1-30'
        WHEN has_null_payment_flag = FALSE AND worst_dpd_bucket_incl_sp = '31-59' THEN '5_no_null_31-59'
        WHEN has_null_payment_flag = FALSE AND worst_dpd_bucket_incl_sp = '60+' THEN '6_no_null_60+'
        ELSE 'UNEXPECTED'
    END AS null_and_dpd_group,
    COUNT(*) AS n,
    SUM(TARGET) AS n_defaults,
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2) AS default_rate_pct,
    ROUND(100.0 * SUM(TARGET) / SUM(SUM(TARGET)) OVER (), 2) AS pct_of_all_defaults,
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM installments_agg), 2) AS lift_vs_overall,
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2) AS ci95_halfwidth_pp,
    SUM(TARGET) < 100 AS few_defaults
FROM installments_agg
GROUP BY 1
ORDER BY 1;

-- Q4.8: Segment comparison by age_band — does delinquency measure change the
-- ranking across segments? (Eligible-installment population: n = 291,632.)
-- Answers: Across age bands, compare % ever late, % ever 60+ DPD, % share
-- late > 25%, and % recent-12 share late > 25%.
SELECT
    age_band,
    COUNT(*) AS n,
    SUM(TARGET) AS n_defaults,
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2) AS default_rate_pct,
    ROUND(100.0 * COUNT(*) FILTER (WHERE max_dpd_incl_sp > 0) / COUNT(*), 2) AS pct_ever_any_late,
    ROUND(100.0 * COUNT(*) FILTER (WHERE cnt_dpd60_incl_sp >= 1) / COUNT(*), 2) AS pct_ever_60plus,
    ROUND(100.0 * COUNT(*) FILTER (WHERE share_late_incl_sp > 0.25) / COUNT(*), 2) AS pct_share_late_gt25,
    ROUND(100.0 * COUNT(*) FILTER (WHERE r12_share_late_incl_sp > 0.25) / COUNT(*), 2) AS pct_r12_share_late_gt25,
    SUM(TARGET) < 100 AS few_defaults
FROM installments_agg
WHERE n_elig_incl_sp > 0
GROUP BY age_band
ORDER BY age_band;

-- Q4.9: Volume confound check — ever_60plus controlled for n_elig_incl_sp band
-- (tests P7; arbitrary pre-specified bands 1-12, 13-36, 37-100, 100+).
-- Answers: Does the ever-60+ default-rate gap persist inside each history-length
-- band, or is it just an artifact of longer histories having more chances?
SELECT
    CASE
        WHEN n_elig_incl_sp BETWEEN 1 AND 12 THEN '1_1-12'
        WHEN n_elig_incl_sp BETWEEN 13 AND 36 THEN '2_13-36'
        WHEN n_elig_incl_sp BETWEEN 37 AND 100 THEN '3_37-100'
        WHEN n_elig_incl_sp > 100 THEN '4_100+'
        ELSE 'UNEXPECTED'
    END AS inst_cnt_band,
    (cnt_dpd60_incl_sp >= 1) AS ever_60plus,
    COUNT(*) AS n,
    SUM(TARGET) AS n_defaults,
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2) AS default_rate_pct,
    ROUND(100.0 * SUM(TARGET) / (SELECT SUM(TARGET) FROM installments_agg), 2) AS pct_of_all_defaults,
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM installments_agg), 2) AS lift_vs_overall,
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2) AS ci95_halfwidth_pp,
    SUM(TARGET) < 100 AS few_defaults
FROM installments_agg
WHERE n_elig_incl_sp > 0
GROUP BY 1, 2
ORDER BY 1, 2;

-- Q4.10: EXPLORATORY 5-day grace period sensitivity (DPD > 5 vs. locked DPD > 0)
-- (tests P8; reads directly from installments_collapsed without altering the
-- locked metric definitions in §5).
-- Answers: Does ignoring 1-5 day slips sharpen share_late lift and narrow the
-- flagged population?
WITH grace_app AS (
    SELECT
        SK_ID_CURR,
        COUNT(*) AS n_elig,
        1.0 * COUNT(*) FILTER (WHERE dpd > 0) / COUNT(*) AS share_late_dpd0,
        1.0 * COUNT(*) FILTER (WHERE dpd > 5) / COUNT(*) AS share_late_dpd5,
        COUNT(*) FILTER (WHERE dpd > 5) AS cnt_dpd5
    FROM installments_collapsed
    WHERE NOT has_any_null_row
      AND NOT is_zero_amt_inst
    GROUP BY SK_ID_CURR
),
joined AS (
    SELECT
        a.TARGET,
        g.share_late_dpd0,
        g.share_late_dpd5,
        g.cnt_dpd5
    FROM applicant_base a
    JOIN grace_app g USING (SK_ID_CURR)
)
SELECT
    'dpd_gt_0 (locked)' AS rule,
    CASE
        WHEN share_late_dpd0 = 0 THEN '1_0pct_late'
        WHEN share_late_dpd0 > 0 AND share_late_dpd0 <= 0.10 THEN '2_gt0_to_10pct'
        WHEN share_late_dpd0 > 0.10 AND share_late_dpd0 <= 0.25 THEN '3_gt10_to_25pct'
        WHEN share_late_dpd0 > 0.25 THEN '4_gt25pct_late'
        ELSE 'UNEXPECTED'
    END AS share_late_band,
    COUNT(*) AS n,
    SUM(TARGET) AS n_defaults,
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2) AS default_rate_pct,
    ROUND(100.0 * SUM(TARGET) / (SELECT SUM(TARGET) FROM applicant_base), 2) AS pct_of_all_defaults,
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM applicant_base), 2) AS lift_vs_overall,
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2) AS ci95_halfwidth_pp,
    SUM(TARGET) < 100 AS few_defaults
FROM joined
GROUP BY 2
UNION ALL
SELECT
    'dpd_gt_5 (exploratory grace)',
    CASE
        WHEN share_late_dpd5 = 0 THEN '1_0pct_late'
        WHEN share_late_dpd5 > 0 AND share_late_dpd5 <= 0.10 THEN '2_gt0_to_10pct'
        WHEN share_late_dpd5 > 0.10 AND share_late_dpd5 <= 0.25 THEN '3_gt10_to_25pct'
        WHEN share_late_dpd5 > 0.25 THEN '4_gt25pct_late'
        ELSE 'UNEXPECTED'
    END,
    COUNT(*), SUM(TARGET),
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2),
    ROUND(100.0 * SUM(TARGET) / (SELECT SUM(TARGET) FROM applicant_base), 2),
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM applicant_base), 2),
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2),
    SUM(TARGET) < 100
FROM joined
GROUP BY 2
ORDER BY rule, share_late_band;

-- =============================================================================
-- Q4.11 & Q4.12: PRE-MEMO CHECKS (share_late volume confound + signal overlap)
-- =============================================================================
-- Pre-registered prediction P9 (written BEFORE running Q4.11):
--   The share_late > 25% default-rate gap persists inside EVERY installment-
--   count band (1-6, 7-12, 13-36, 37+), including the short 1-6 band.
--   (If it vanishes in the short bands, restrict share-late to longer histories.)

-- Q4.11: Volume confound check for share_late > 25% (tests P9).
-- Answers: Is share_late > 25% just flagging short unstable histories (e.g. 1/3 late)?
SELECT
    CASE
        WHEN n_elig_incl_sp BETWEEN 1 AND 6 THEN '1_1-6'
        WHEN n_elig_incl_sp BETWEEN 7 AND 12 THEN '2_7-12'
        WHEN n_elig_incl_sp BETWEEN 13 AND 36 THEN '3_13-36'
        WHEN n_elig_incl_sp > 36 THEN '4_37+'
        ELSE 'UNEXPECTED'
    END AS inst_cnt_band,
    (share_late_incl_sp > 0.25) AS late_gt25,
    COUNT(*) AS n,
    SUM(TARGET) AS n_defaults,
    ROUND(100.0 * SUM(TARGET) / COUNT(*), 2) AS default_rate_pct,
    ROUND(100.0 * SUM(TARGET) / (SELECT SUM(TARGET) FROM installments_agg), 2) AS pct_of_all_defaults,
    ROUND((1.0 * SUM(TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM installments_agg), 2) AS lift_vs_overall,
    ROUND(196.0 * SQRT((1.0 * SUM(TARGET) / COUNT(*)) * (1 - 1.0 * SUM(TARGET) / COUNT(*)) / COUNT(*)), 2) AS ci95_halfwidth_pp,
    SUM(TARGET) < 100 AS few_defaults
FROM installments_agg
WHERE n_elig_incl_sp > 0
GROUP BY 1, 2
ORDER BY 1, 2;

-- Q4.12: Signal overlap — refusal_group (25-99% refused) x late_group (share_late > 25%).
-- Answers: Are our two broadest behavioral signals the same people or distinct
-- populations, and what does combining them add for the memo recommendation?
SELECT
    CASE
        WHEN a.prev_app_cnt IS NULL THEN '0_no_prev'
        WHEN a.prev_refused_cnt = 0 THEN '1_none_refused'
        WHEN a.prev_refused_cnt < a.prev_app_cnt
             AND 1.0 * a.prev_refused_cnt / a.prev_app_cnt > 0.25 THEN '3_gt25_lt100'
        WHEN a.prev_refused_cnt > 0 THEN '2_other'
        ELSE 'UNEXPECTED'
    END AS refusal_group,
    CASE
        WHEN i.share_late_incl_sp IS NULL THEN 'no_eligible'
        WHEN i.share_late_incl_sp > 0.25 THEN 'late_gt25'
        WHEN i.share_late_incl_sp <= 0.25 THEN 'not_late_gt25'
        ELSE 'UNEXPECTED'
    END AS late_group,
    COUNT(*) AS n,
    SUM(a.TARGET) AS n_defaults,
    ROUND(100.0 * SUM(a.TARGET) / COUNT(*), 2) AS default_rate_pct,
    ROUND(100.0 * SUM(a.TARGET) / (SELECT SUM(TARGET) FROM applicant_base), 2) AS pct_of_all_defaults,
    ROUND((1.0 * SUM(a.TARGET) / COUNT(*)) / (SELECT AVG(TARGET) FROM applicant_base), 2) AS lift_vs_overall,
    ROUND(196.0 * SQRT((1.0 * SUM(a.TARGET) / COUNT(*)) * (1 - 1.0 * SUM(a.TARGET) / COUNT(*)) / COUNT(*)), 2) AS ci95_halfwidth_pp,
    SUM(a.TARGET) < 100 AS few_defaults
FROM applicant_base a
JOIN installments_agg i ON a.SK_ID_CURR = i.SK_ID_CURR
GROUP BY 1, 2
ORDER BY 1, 2;
