-- 02_applicant_base.sql
-- Day 2, Step 2.1: Materialize two canonical tables in home_credit.duckdb:
--   1. installments_collapsed  (1 row per SK_ID_PREV, NUM_INSTALMENT_NUMBER;
--      12,861,994 rows) — built ONCE here using the validated two-step
--      version-aware collapse (D-16 / docs/metric_definitions.md §5) so that
--      05_installments_agg.sql and Q4 read the exact same table with zero drift.
--   2. applicant_base          (1 row per SK_ID_CURR; 307,511 rows) —
--      aggregate-first CTEs joined onto application_train baseline.
--
-- Locked rules enforced:
--   - Missing is NOT zero on child count/status columns (no COALESCE on
--     bureau/prev/installment counts or primary status buckets).
--   - Exploratory combined red-flag columns (red_flag_status, has_any_red_flag,
--     red_flag_cnt) keep incomplete history separate via
--     complete_history_no_flag vs. incomplete_history_no_flag so missing
--     bureau/installment history is never silently pooled with clean history.
--   - Income bands from QUANTILE_CONT quintile cut-points (B1-B5, NOT NTILE(5)).
--   - DAYS_EMPLOYED = 365243 set to NULL + explicit placeholder flag.
--   - Protected attributes (CODE_GENDER) deliberately excluded.
--   - Preserves has_null_payment_flag (18.14%) and has_short_paid_flag (15.68%).
--   - installments_payments is NOT filtered through previous_application
--     (1,250,826 installment rows have no match in previous_application).
--
-- Executed by: python run_02_applicant_base.py (asserts SK_ID_PREV single-
-- applicant mapping, installments_collapsed = 12,861,994 rows, 307,511 rows
-- after EVERY join, bucket/band counts, independent raw-CSV pandas check on
-- 200 stratified applicants, and analytical Checks A-E).

-- =============================================================================
-- TABLE 1: installments_collapsed (canonical collapsed installment grain)
-- =============================================================================
CREATE OR REPLACE TABLE installments_collapsed AS
WITH
-- Step 1: collapse split payments WITHIN each NUM_INSTALMENT_VERSION.
inst_by_ver AS (
    SELECT
        SK_ID_PREV,
        NUM_INSTALMENT_NUMBER,
        NUM_INSTALMENT_VERSION,
        ANY_VALUE(SK_ID_CURR) AS SK_ID_CURR,
        MIN(DAYS_INSTALMENT) AS v_due_date,
        MAX(DAYS_ENTRY_PAYMENT) AS v_last_pay_date,
        MAX(AMT_INSTALMENT) AS v_inst_amt,
        SUM(AMT_PAYMENT) AS v_total_paid,
        COUNT(*) FILTER (WHERE DAYS_ENTRY_PAYMENT IS NULL OR AMT_PAYMENT IS NULL) AS v_null_rows
    FROM installments_payments
    GROUP BY 1, 2, 3
)
-- Step 2: roll up across versions to 1 row per (SK_ID_PREV, NUM_INSTALMENT_NUMBER).
-- Asserted in run_02_applicant_base.py: COUNT(DISTINCT SK_ID_CURR) = 1 per
-- SK_ID_PREV, so ANY_VALUE(SK_ID_CURR) is verified (not assumed).
SELECT
    SK_ID_PREV,
    NUM_INSTALMENT_NUMBER,
    ANY_VALUE(SK_ID_CURR) AS SK_ID_CURR,
    COUNT(*) AS n_versions,
    MIN(v_due_date) AS due_date,
    MAX(v_last_pay_date) AS completion_date,
    SUM(v_inst_amt) AS inst_amt,
    CASE
        WHEN COUNT(*) > 1
         AND COUNT(v_total_paid) > 1
         AND MAX(v_total_paid) - MIN(v_total_paid) < 0.01
         AND MAX(v_last_pay_date) = MIN(v_last_pay_date)
        THEN MAX(v_total_paid)
        ELSE SUM(v_total_paid)
    END AS total_paid,
    SUM(v_null_rows) AS n_null_rows,
    COUNT(*) FILTER (WHERE v_total_paid IS NOT NULL) AS n_non_null_versions,
    CASE
        WHEN COUNT(*) > 1
         AND COUNT(v_total_paid) > 1
         AND MAX(v_total_paid) - MIN(v_total_paid) < 0.01
         AND MAX(v_last_pay_date) = MIN(v_last_pay_date)
        THEN TRUE
        ELSE FALSE
    END AS used_dedup_pay,
    (SUM(v_null_rows) > 0) AS has_any_null_row,
    (COUNT(*) FILTER (WHERE v_total_paid IS NOT NULL) = 0) AS is_all_null_no_payment,
    (SUM(v_inst_amt) = 0) AS is_zero_amt_inst,
    (
        SUM(v_null_rows) = 0
        AND SUM(v_inst_amt) > 0
        AND (
            CASE
                WHEN COUNT(*) > 1
                 AND COUNT(v_total_paid) > 1
                 AND MAX(v_total_paid) - MIN(v_total_paid) < 0.01
                 AND MAX(v_last_pay_date) = MIN(v_last_pay_date)
                THEN MAX(v_total_paid)
                ELSE SUM(v_total_paid)
            END
        ) < SUM(v_inst_amt) - 0.01
    ) AS is_short_paid,
    -- Numeric DPD is NULL when payment date or due date is NULL (never 0).
    (MAX(v_last_pay_date) - MIN(v_due_date)) AS dpd
FROM inst_by_ver
GROUP BY 1, 2;

-- =============================================================================
-- TABLE 2: applicant_base (1 row per SK_ID_CURR, baseline = 307,511)
-- =============================================================================
CREATE OR REPLACE TABLE applicant_base AS
WITH
-- 1. Income quintile cut-points via QUANTILE_CONT (avoids NTILE(5) tie-splitting).
income_cuts AS (
    SELECT
        QUANTILE_CONT(AMT_INCOME_TOTAL, 0.20) AS p20,
        QUANTILE_CONT(AMT_INCOME_TOTAL, 0.40) AS p40,
        QUANTILE_CONT(AMT_INCOME_TOTAL, 0.60) AS p60,
        QUANTILE_CONT(AMT_INCOME_TOTAL, 0.80) AS p80
    FROM application_train
),

-- 2. Baseline applicant features (approved loans only; CODE_GENDER excluded).
app AS (
    SELECT
        a.SK_ID_CURR,
        a.TARGET,
        a.NAME_CONTRACT_TYPE,
        a.AMT_INCOME_TOTAL,
        a.AMT_CREDIT,
        a.AMT_ANNUITY,
        ROUND(-a.DAYS_BIRTH / 365.25, 4) AS age_years,
        CASE
            WHEN -a.DAYS_BIRTH / 365.25 < 30 THEN '20-29'
            WHEN -a.DAYS_BIRTH / 365.25 < 40 THEN '30-39'
            WHEN -a.DAYS_BIRTH / 365.25 < 50 THEN '40-49'
            WHEN -a.DAYS_BIRTH / 365.25 < 60 THEN '50-59'
            ELSE '60+'
        END AS age_band,
        CASE
            WHEN a.AMT_INCOME_TOTAL <= c.p20 THEN 'B1_le_99k'
            WHEN a.AMT_INCOME_TOTAL <= c.p40 THEN 'B2_99k_135k'
            WHEN a.AMT_INCOME_TOTAL <= c.p60 THEN 'B3_135k_162k'
            WHEN a.AMT_INCOME_TOTAL <= c.p80 THEN 'B4_162k_225k'
            ELSE 'B5_gt_225k'
        END AS income_band,
        CASE
            WHEN a.DAYS_EMPLOYED = 365243 THEN NULL
            ELSE a.DAYS_EMPLOYED
        END AS days_employed_clean,
        (a.DAYS_EMPLOYED = 365243) AS is_days_employed_placeholder,
        a.NAME_INCOME_TYPE,
        a.NAME_EDUCATION_TYPE,
        a.NAME_FAMILY_STATUS,
        a.NAME_HOUSING_TYPE,
        a.OCCUPATION_TYPE,
        a.ORGANIZATION_TYPE,
        a.FLAG_OWN_CAR,
        a.FLAG_OWN_REALTY
    FROM application_train a
    CROSS JOIN income_cuts c
),

-- 3. Bureau aggregate (1 row per SK_ID_CURR BEFORE joining).
--    Primary rule: CREDIT_DAY_OVERDUE > 0 (currently overdue — rare: 1.10%).
bureau_agg AS (
    SELECT
        SK_ID_CURR,
        COUNT(*) AS bureau_record_cnt,
        COUNT(*) FILTER (WHERE CREDIT_DAY_OVERDUE > 0) AS bureau_curr_overdue_cnt,
        COUNT(*) FILTER (WHERE AMT_CREDIT_SUM_OVERDUE > 0) AS bureau_amt_overdue_cnt,
        COUNT(*) FILTER (WHERE AMT_CREDIT_MAX_OVERDUE > 0) AS bureau_max_overdue_pos_cnt,
        COUNT(AMT_CREDIT_MAX_OVERDUE) AS bureau_max_overdue_non_null_cnt
    FROM bureau
    GROUP BY SK_ID_CURR
),

-- 4. Previous-application aggregate (1 row per SK_ID_CURR BEFORE joining).
prev_agg AS (
    SELECT
        SK_ID_CURR,
        COUNT(*) AS prev_app_cnt,
        COUNT(*) FILTER (WHERE NAME_CONTRACT_STATUS = 'Approved') AS prev_approved_cnt,
        COUNT(*) FILTER (WHERE NAME_CONTRACT_STATUS = 'Refused') AS prev_refused_cnt,
        COUNT(*) FILTER (WHERE NAME_CONTRACT_STATUS = 'Canceled') AS prev_canceled_cnt,
        COUNT(*) FILTER (WHERE NAME_CONTRACT_STATUS = 'Unused offer') AS prev_unused_cnt
    FROM previous_application
    GROUP BY SK_ID_CURR
),

-- 5. Installments aggregate reading directly from materialized
--    installments_collapsed (zero logic duplication with 05_installments_agg.sql).
inst_agg AS (
    SELECT
        SK_ID_CURR,
        COUNT(*) AS inst_cnt,
        COUNT(*) FILTER (WHERE is_all_null_no_payment) AS inst_no_payment_cnt,
        COUNT(*) FILTER (WHERE has_any_null_row) AS inst_any_null_cnt,
        COUNT(*) FILTER (WHERE is_zero_amt_inst) AS inst_zero_amt_cnt,
        COUNT(*) FILTER (WHERE is_short_paid) AS inst_short_paid_cnt
    FROM installments_collapsed
    GROUP BY SK_ID_CURR
)

-- 6. Final LEFT JOINs starting from application_train baseline (307,511 rows).
--    Missing child records remain NULL on count columns (never COALESCEd to 0).
SELECT
    a.*,

    -- Bureau three-bucket status (primary: currently overdue)
    CASE
        WHEN b.SK_ID_CURR IS NULL THEN 'no_bureau_file'
        WHEN b.bureau_curr_overdue_cnt = 0 THEN 'file_not_currently_overdue'
        ELSE 'file_currently_overdue'
    END AS bureau_status,
    CASE
        WHEN b.SK_ID_CURR IS NULL THEN 'no_bureau_file'
        WHEN b.bureau_curr_overdue_cnt = 0 THEN '0_not_currently_overdue'
        WHEN b.bureau_curr_overdue_cnt = 1 THEN '1_currently_overdue'
        ELSE '2+_currently_overdue'
    END AS bureau_overdue_cnt_band,
    b.bureau_record_cnt,
    b.bureau_curr_overdue_cnt,
    b.bureau_amt_overdue_cnt,
    b.bureau_max_overdue_pos_cnt,
    b.bureau_max_overdue_non_null_cnt,

    -- Previous-application bucket (missing != zero refusals)
    CASE
        WHEN p.SK_ID_CURR IS NULL THEN 'no_previous_application'
        WHEN p.prev_refused_cnt = 0 THEN 'has_prev_no_refusal'
        ELSE 'has_prev_any_refusal'
    END AS prev_app_status,
    p.prev_app_cnt,
    p.prev_approved_cnt,
    p.prev_refused_cnt,
    p.prev_canceled_cnt,
    p.prev_unused_cnt,

    -- Installment history status & risk-relevant anomaly flags
    CASE
        WHEN i.SK_ID_CURR IS NULL THEN 'no_installment_history'
        ELSE 'has_installment_history'
    END AS inst_history_status,
    i.inst_cnt,
    i.inst_no_payment_cnt,
    i.inst_any_null_cnt,
    i.inst_zero_amt_cnt,
    i.inst_short_paid_cnt,
    CASE
        WHEN i.SK_ID_CURR IS NULL THEN NULL
        ELSE (i.inst_no_payment_cnt > 0)
    END AS has_null_payment_flag,
    CASE
        WHEN i.SK_ID_CURR IS NULL THEN NULL
        ELSE (i.inst_short_paid_cnt > 0)
    END AS has_short_paid_flag,

    -- Exploratory combined 3 red flags (see docs/metric_definitions.md §7).
    -- Keeps incomplete history (missing bureau and/or installments) explicit
    -- so complete_history_no_flag is never polluted by 44,020 no-bureau rows.
    (b.SK_ID_CURR IS NOT NULL AND i.SK_ID_CURR IS NOT NULL) AS has_complete_history,
    CASE
        WHEN COALESCE(b.bureau_curr_overdue_cnt > 0, FALSE)
          OR COALESCE(i.inst_short_paid_cnt > 0, FALSE)
          OR COALESCE(i.inst_no_payment_cnt > 0, FALSE)
        THEN 'any_red_flag'
        WHEN b.SK_ID_CURR IS NOT NULL AND i.SK_ID_CURR IS NOT NULL
        THEN 'complete_history_no_flag'
        ELSE 'incomplete_history_no_flag'
    END AS red_flag_status,
    -- Kept strictly for convenience/pooled check; pair with red_flag_status.
    (
        COALESCE(b.bureau_curr_overdue_cnt > 0, FALSE)
        OR COALESCE(i.inst_short_paid_cnt > 0, FALSE)
        OR COALESCE(i.inst_no_payment_cnt > 0, FALSE)
    ) AS has_any_red_flag,
    (
        CAST(COALESCE(b.bureau_curr_overdue_cnt > 0, FALSE) AS INTEGER)
        + CAST(COALESCE(i.inst_short_paid_cnt > 0, FALSE) AS INTEGER)
        + CAST(COALESCE(i.inst_no_payment_cnt > 0, FALSE) AS INTEGER)
    ) AS red_flag_cnt
FROM app a
LEFT JOIN bureau_agg b ON a.SK_ID_CURR = b.SK_ID_CURR
LEFT JOIN prev_agg p   ON a.SK_ID_CURR = p.SK_ID_CURR
LEFT JOIN inst_agg i   ON a.SK_ID_CURR = i.SK_ID_CURR;
