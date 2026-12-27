-- 05_installments_agg.sql
-- Day 2, Step 2.4: Build the applicant-level delinquency feature table
-- (installments_agg, 1 row per SK_ID_CURR = 307,511) reading DIRECTLY from
-- the canonical materialized installments_collapsed table (12,861,994 rows).
-- Zero duplication of the two-step version-aware collapse logic.
--
-- Locked rules enforced (docs/metric_definitions.md §5):
--   - Eligible installments (primary): no NULL payment row AND inst_amt > 0
--     (INCLUDES short-paid installments, flagged separately, because applicants
--     with short-paid installments default at 15.68% vs. 8.12%).
--   - Sensitivity (excl. short-paid): same four measures with short-paid
--     installments excluded ("report both ways").
--   - NULL-payment installments (1,075 train applicants, 18.14% default rate):
--     never converted to 0; counted separately as inst_no_payment_cnt with
--     has_null_payment_flag preserved.
--   - Recent-N window (N = 12, judgment call): last 12 eligible installments
--     ordered by due_date DESC, SK_ID_PREV DESC, NUM_INSTALMENT_NUMBER DESC.
--   - Missing installment history (15,868 train applicants): kept as
--     'no_history' bucket with NULL delinquency measures (never 0).
--   - DPD buckets: on_time (<=0), 1-30, 31-59, 60+ (>=60).
--
-- Executed by: python run_05_installments_agg.py (asserts 307,511 rows,
-- unique SK_ID_CURR, exact match of bucket totals, and logs results to
-- logs/reconciliation_log.md).

CREATE OR REPLACE TABLE installments_agg AS
WITH
-- 1. Rank PRIMARY eligible installments (no NULL row, inst_amt > 0; INCL. short-paid)
--    for the recent-12 window.
elig_incl_sp AS (
    SELECT
        SK_ID_CURR,
        SK_ID_PREV,
        NUM_INSTALMENT_NUMBER,
        dpd,
        ROW_NUMBER() OVER (
            PARTITION BY SK_ID_CURR
            ORDER BY due_date DESC, SK_ID_PREV DESC, NUM_INSTALMENT_NUMBER DESC
        ) AS rn_recent
    FROM installments_collapsed
    WHERE NOT has_any_null_row
      AND NOT is_zero_amt_inst
),

-- 2. Rank SENSITIVITY eligible installments (EXCL. short-paid) for recent-12.
elig_excl_sp AS (
    SELECT
        SK_ID_CURR,
        SK_ID_PREV,
        NUM_INSTALMENT_NUMBER,
        dpd,
        ROW_NUMBER() OVER (
            PARTITION BY SK_ID_CURR
            ORDER BY due_date DESC, SK_ID_PREV DESC, NUM_INSTALMENT_NUMBER DESC
        ) AS rn_recent
    FROM installments_collapsed
    WHERE NOT has_any_null_row
      AND NOT is_zero_amt_inst
      AND NOT is_short_paid
),

-- 3. Primary applicant-level delinquency measures (full history + recent-12).
agg_incl_sp AS (
    SELECT
        SK_ID_CURR,
        -- Full history (eligible, incl. short-paid)
        COUNT(*) AS n_elig_incl_sp,
        MAX(dpd) AS max_dpd_incl_sp,
        COUNT(*) FILTER (WHERE dpd >= 60) AS cnt_dpd60_incl_sp,
        COUNT(*) FILTER (WHERE dpd > 0) AS cnt_late_incl_sp,
        1.0 * COUNT(*) FILTER (WHERE dpd > 0) / COUNT(*) AS share_late_incl_sp,
        -- Recent 12 eligible installments
        COUNT(*) FILTER (WHERE rn_recent <= 12) AS n_recent12_incl_sp,
        MAX(dpd) FILTER (WHERE rn_recent <= 12) AS r12_max_dpd_incl_sp,
        COUNT(*) FILTER (WHERE rn_recent <= 12 AND dpd >= 60) AS r12_cnt_dpd60_incl_sp,
        COUNT(*) FILTER (WHERE rn_recent <= 12 AND dpd > 0) AS r12_cnt_late_incl_sp,
        1.0 * COUNT(*) FILTER (WHERE rn_recent <= 12 AND dpd > 0)
            / NULLIF(COUNT(*) FILTER (WHERE rn_recent <= 12), 0) AS r12_share_late_incl_sp
    FROM elig_incl_sp
    GROUP BY SK_ID_CURR
),

-- 4. Sensitivity applicant-level delinquency measures (excl. short-paid).
agg_excl_sp AS (
    SELECT
        SK_ID_CURR,
        -- Full history (eligible, excl. short-paid)
        COUNT(*) AS n_elig_excl_sp,
        MAX(dpd) AS max_dpd_excl_sp,
        COUNT(*) FILTER (WHERE dpd >= 60) AS cnt_dpd60_excl_sp,
        COUNT(*) FILTER (WHERE dpd > 0) AS cnt_late_excl_sp,
        1.0 * COUNT(*) FILTER (WHERE dpd > 0) / COUNT(*) AS share_late_excl_sp,
        -- Recent 12 eligible installments
        COUNT(*) FILTER (WHERE rn_recent <= 12) AS n_recent12_excl_sp,
        MAX(dpd) FILTER (WHERE rn_recent <= 12) AS r12_max_dpd_excl_sp,
        COUNT(*) FILTER (WHERE rn_recent <= 12 AND dpd >= 60) AS r12_cnt_dpd60_excl_sp,
        COUNT(*) FILTER (WHERE rn_recent <= 12 AND dpd > 0) AS r12_cnt_late_excl_sp,
        1.0 * COUNT(*) FILTER (WHERE rn_recent <= 12 AND dpd > 0)
            / NULLIF(COUNT(*) FILTER (WHERE rn_recent <= 12), 0) AS r12_share_late_excl_sp
    FROM elig_excl_sp
    GROUP BY SK_ID_CURR
)

-- 5. Join back to applicant_base (307,511 rows). Missing history stays NULL /
--    'no_history' — never COALESCEd to 0.
SELECT
    a.SK_ID_CURR,
    a.TARGET,
    a.age_band,
    a.income_band,
    a.NAME_CONTRACT_TYPE,
    a.bureau_status,
    a.prev_app_status,
    a.inst_history_status,
    a.inst_cnt,
    a.inst_no_payment_cnt,
    a.inst_any_null_cnt,
    a.inst_zero_amt_cnt,
    a.inst_short_paid_cnt,
    a.has_null_payment_flag,
    a.has_short_paid_flag,

    -- PRIMARY (incl. short-paid)
    p.n_elig_incl_sp,
    p.max_dpd_incl_sp,
    CASE
        WHEN a.inst_history_status = 'no_installment_history' THEN 'no_history'
        WHEN p.SK_ID_CURR IS NULL THEN 'no_eligible_installments'
        WHEN p.max_dpd_incl_sp <= 0 THEN 'on_time'
        WHEN p.max_dpd_incl_sp <= 30 THEN '1-30'
        WHEN p.max_dpd_incl_sp <= 59 THEN '31-59'
        ELSE '60+'
    END AS worst_dpd_bucket_incl_sp,
    p.cnt_dpd60_incl_sp,
    p.cnt_late_incl_sp,
    p.share_late_incl_sp,
    p.n_recent12_incl_sp,
    p.r12_max_dpd_incl_sp,
    CASE
        WHEN a.inst_history_status = 'no_installment_history' THEN 'no_history'
        WHEN p.SK_ID_CURR IS NULL THEN 'no_eligible_installments'
        WHEN p.r12_max_dpd_incl_sp <= 0 THEN 'on_time'
        WHEN p.r12_max_dpd_incl_sp <= 30 THEN '1-30'
        WHEN p.r12_max_dpd_incl_sp <= 59 THEN '31-59'
        ELSE '60+'
    END AS r12_worst_dpd_bucket_incl_sp,
    p.r12_cnt_dpd60_incl_sp,
    p.r12_cnt_late_incl_sp,
    p.r12_share_late_incl_sp,

    -- SENSITIVITY (excl. short-paid)
    s.n_elig_excl_sp,
    s.max_dpd_excl_sp,
    CASE
        WHEN a.inst_history_status = 'no_installment_history' THEN 'no_history'
        WHEN s.SK_ID_CURR IS NULL THEN 'no_eligible_installments'
        WHEN s.max_dpd_excl_sp <= 0 THEN 'on_time'
        WHEN s.max_dpd_excl_sp <= 30 THEN '1-30'
        WHEN s.max_dpd_excl_sp <= 59 THEN '31-59'
        ELSE '60+'
    END AS worst_dpd_bucket_excl_sp,
    s.cnt_dpd60_excl_sp,
    s.cnt_late_excl_sp,
    s.share_late_excl_sp,
    s.n_recent12_excl_sp,
    s.r12_max_dpd_excl_sp,
    CASE
        WHEN a.inst_history_status = 'no_installment_history' THEN 'no_history'
        WHEN s.SK_ID_CURR IS NULL THEN 'no_eligible_installments'
        WHEN s.r12_max_dpd_excl_sp <= 0 THEN 'on_time'
        WHEN s.r12_max_dpd_excl_sp <= 30 THEN '1-30'
        WHEN s.r12_max_dpd_excl_sp <= 59 THEN '31-59'
        ELSE '60+'
    END AS r12_worst_dpd_bucket_excl_sp,
    s.r12_cnt_dpd60_excl_sp,
    s.r12_cnt_late_excl_sp,
    s.r12_share_late_excl_sp
FROM applicant_base a
LEFT JOIN agg_incl_sp p ON a.SK_ID_CURR = p.SK_ID_CURR
LEFT JOIN agg_excl_sp s ON a.SK_ID_CURR = s.SK_ID_CURR;
