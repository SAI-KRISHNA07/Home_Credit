-- 01_profile.sql
-- Day 1, Step 1.2: Structural and data-quality profiling of the four in-scope
-- tables loaded by sql/00_load.sql:
--   1. application_train
--   2. bureau
--   3. previous_application
--   4. installments_payments
--
-- Scope rules (AGENTS.md / 01_Project_Master_Brief.md):
--   - Descriptive profiling only. No predictive modeling.
--   - No analysis conclusions yet; definitions live in docs/metric_definitions.md
--     and are finalized after reviewing this profile (before Day 2/3 analysis).
--   - Column names verified via DESCRIBE on home_credit.duckdb.
--   - Every query is numbered and commented.
--
-- Run via: python run_01_profile.py (connects read-only to home_credit.duckdb).

-- =============================================================================
-- SECTION 1: TABLE GRAIN, KEY UNIQUENESS, AND APPLICANT COVERAGE
-- =============================================================================

-- Q1.1: Row count, distinct natural key count, duplicate key count, and
-- distinct SK_ID_CURR count for each of the four in-scope tables.
-- Confirms baseline grain (application_train = 1 row per SK_ID_CURR) and flags
-- any duplicate natural keys in child tables.
SELECT
    'application_train' AS table_name,
    COUNT(*) AS row_count,
    COUNT(DISTINCT SK_ID_CURR) AS distinct_keys,
    (SELECT COUNT(*) FROM (SELECT 1 FROM application_train GROUP BY SK_ID_CURR HAVING COUNT(*) > 1)) AS dup_key_groups,
    COUNT(DISTINCT SK_ID_CURR) AS distinct_sk_id_curr,
    'SK_ID_CURR' AS key_checked
FROM application_train
UNION ALL
SELECT
    'bureau',
    COUNT(*),
    COUNT(DISTINCT SK_ID_BUREAU),
    (SELECT COUNT(*) FROM (SELECT 1 FROM bureau GROUP BY SK_ID_BUREAU HAVING COUNT(*) > 1)),
    COUNT(DISTINCT SK_ID_CURR),
    'SK_ID_BUREAU'
FROM bureau
UNION ALL
SELECT
    'previous_application',
    COUNT(*),
    COUNT(DISTINCT SK_ID_PREV),
    (SELECT COUNT(*) FROM (SELECT 1 FROM previous_application GROUP BY SK_ID_PREV HAVING COUNT(*) > 1)),
    COUNT(DISTINCT SK_ID_CURR),
    'SK_ID_PREV'
FROM previous_application
UNION ALL
SELECT
    'installments_payments',
    COUNT(*),
    (SELECT COUNT(*) FROM (SELECT 1 FROM installments_payments GROUP BY SK_ID_PREV, NUM_INSTALMENT_NUMBER)),
    (SELECT COUNT(*) FROM (SELECT 1 FROM installments_payments GROUP BY SK_ID_PREV, NUM_INSTALMENT_NUMBER HAVING COUNT(*) > 1)),
    COUNT(DISTINCT SK_ID_CURR),
    'SK_ID_PREV, NUM_INSTALMENT_NUMBER'
FROM installments_payments;

-- Q1.2: Applicant overlap between application_train and each child table.
-- Child tables cover more SK_ID_CURR than application_train because the raw
-- Kaggle release also includes applicants from application_test (out of scope).
-- Also measures how many baseline applicants have NO row in each child table
-- ("no history" must stay distinct from "zero overdue / zero refusals").
WITH base AS (
    SELECT DISTINCT SK_ID_CURR FROM application_train
),
b AS (
    SELECT DISTINCT SK_ID_CURR FROM bureau
),
p AS (
    SELECT DISTINCT SK_ID_CURR FROM previous_application
),
i AS (
    SELECT DISTINCT SK_ID_CURR FROM installments_payments
)
SELECT
    'bureau' AS child_table,
    (SELECT COUNT(*) FROM b) AS child_distinct_applicants,
    (SELECT COUNT(*) FROM base JOIN b USING (SK_ID_CURR)) AS matched_in_train,
    (SELECT COUNT(*) FROM base LEFT JOIN b USING (SK_ID_CURR) WHERE b.SK_ID_CURR IS NULL) AS train_without_child,
    (SELECT COUNT(*) FROM b LEFT JOIN base USING (SK_ID_CURR) WHERE base.SK_ID_CURR IS NULL) AS child_only_not_in_train
UNION ALL
SELECT
    'previous_application',
    (SELECT COUNT(*) FROM p),
    (SELECT COUNT(*) FROM base JOIN p USING (SK_ID_CURR)),
    (SELECT COUNT(*) FROM base LEFT JOIN p USING (SK_ID_CURR) WHERE p.SK_ID_CURR IS NULL),
    (SELECT COUNT(*) FROM p LEFT JOIN base USING (SK_ID_CURR) WHERE base.SK_ID_CURR IS NULL)
UNION ALL
SELECT
    'installments_payments',
    (SELECT COUNT(*) FROM i),
    (SELECT COUNT(*) FROM base JOIN i USING (SK_ID_CURR)),
    (SELECT COUNT(*) FROM base LEFT JOIN i USING (SK_ID_CURR) WHERE i.SK_ID_CURR IS NULL),
    (SELECT COUNT(*) FROM i LEFT JOIN base USING (SK_ID_CURR) WHERE base.SK_ID_CURR IS NULL);

-- Q1.3: Exact baseline TARGET distribution (sample size and share).
-- Note: child-table rows-per-applicant fan-out distribution is in Q5.6.
SELECT
    TARGET,
    COUNT(*) AS n_applicants,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 4) AS pct_of_train
FROM application_train
GROUP BY TARGET
ORDER BY TARGET;

-- =============================================================================
-- SECTION 2: application_train — NULLS, NUMERICS, PLACEHOLDERS, CATEGORICALS
-- =============================================================================

-- Q2.1: NULL counts and percentages for candidate application_train columns.
-- Note: CODE_GENDER is profiled solely for data-quality transparency; it is
-- strictly excluded from recommendations (AGENTS.md / Master Brief section 5).
SELECT col_name, null_cnt, ROUND(100.0 * null_cnt / total_cnt, 4) AS null_pct
FROM (
    SELECT
        COUNT(*) AS total_cnt,
        COUNT(*) FILTER (WHERE SK_ID_CURR IS NULL) AS SK_ID_CURR,
        COUNT(*) FILTER (WHERE TARGET IS NULL) AS TARGET,
        COUNT(*) FILTER (WHERE NAME_CONTRACT_TYPE IS NULL) AS NAME_CONTRACT_TYPE,
        COUNT(*) FILTER (WHERE CODE_GENDER IS NULL) AS CODE_GENDER,
        COUNT(*) FILTER (WHERE FLAG_OWN_CAR IS NULL) AS FLAG_OWN_CAR,
        COUNT(*) FILTER (WHERE FLAG_OWN_REALTY IS NULL) AS FLAG_OWN_REALTY,
        COUNT(*) FILTER (WHERE CNT_CHILDREN IS NULL) AS CNT_CHILDREN,
        COUNT(*) FILTER (WHERE AMT_INCOME_TOTAL IS NULL) AS AMT_INCOME_TOTAL,
        COUNT(*) FILTER (WHERE AMT_CREDIT IS NULL) AS AMT_CREDIT,
        COUNT(*) FILTER (WHERE AMT_ANNUITY IS NULL) AS AMT_ANNUITY,
        COUNT(*) FILTER (WHERE AMT_GOODS_PRICE IS NULL) AS AMT_GOODS_PRICE,
        COUNT(*) FILTER (WHERE NAME_INCOME_TYPE IS NULL) AS NAME_INCOME_TYPE,
        COUNT(*) FILTER (WHERE NAME_EDUCATION_TYPE IS NULL) AS NAME_EDUCATION_TYPE,
        COUNT(*) FILTER (WHERE NAME_FAMILY_STATUS IS NULL) AS NAME_FAMILY_STATUS,
        COUNT(*) FILTER (WHERE NAME_HOUSING_TYPE IS NULL) AS NAME_HOUSING_TYPE,
        COUNT(*) FILTER (WHERE DAYS_BIRTH IS NULL) AS DAYS_BIRTH,
        COUNT(*) FILTER (WHERE DAYS_EMPLOYED IS NULL) AS DAYS_EMPLOYED,
        COUNT(*) FILTER (WHERE DAYS_REGISTRATION IS NULL) AS DAYS_REGISTRATION,
        COUNT(*) FILTER (WHERE DAYS_ID_PUBLISH IS NULL) AS DAYS_ID_PUBLISH,
        COUNT(*) FILTER (WHERE OWN_CAR_AGE IS NULL) AS OWN_CAR_AGE,
        COUNT(*) FILTER (WHERE OCCUPATION_TYPE IS NULL) AS OCCUPATION_TYPE,
        COUNT(*) FILTER (WHERE CNT_FAM_MEMBERS IS NULL) AS CNT_FAM_MEMBERS,
        COUNT(*) FILTER (WHERE REGION_RATING_CLIENT IS NULL) AS REGION_RATING_CLIENT,
        COUNT(*) FILTER (WHERE ORGANIZATION_TYPE IS NULL) AS ORGANIZATION_TYPE,
        COUNT(*) FILTER (WHERE EXT_SOURCE_1 IS NULL) AS EXT_SOURCE_1,
        COUNT(*) FILTER (WHERE EXT_SOURCE_2 IS NULL) AS EXT_SOURCE_2,
        COUNT(*) FILTER (WHERE EXT_SOURCE_3 IS NULL) AS EXT_SOURCE_3,
        COUNT(*) FILTER (WHERE AMT_REQ_CREDIT_BUREAU_YEAR IS NULL) AS AMT_REQ_CREDIT_BUREAU_YEAR
    FROM application_train
)
UNPIVOT (null_cnt FOR col_name IN (
    SK_ID_CURR, TARGET, NAME_CONTRACT_TYPE, CODE_GENDER, FLAG_OWN_CAR,
    FLAG_OWN_REALTY, CNT_CHILDREN, AMT_INCOME_TOTAL, AMT_CREDIT, AMT_ANNUITY,
    AMT_GOODS_PRICE, NAME_INCOME_TYPE, NAME_EDUCATION_TYPE, NAME_FAMILY_STATUS,
    NAME_HOUSING_TYPE, DAYS_BIRTH, DAYS_EMPLOYED, DAYS_REGISTRATION,
    DAYS_ID_PUBLISH, OWN_CAR_AGE, OCCUPATION_TYPE, CNT_FAM_MEMBERS,
    REGION_RATING_CLIENT, ORGANIZATION_TYPE, EXT_SOURCE_1, EXT_SOURCE_2,
    EXT_SOURCE_3, AMT_REQ_CREDIT_BUREAU_YEAR
))
ORDER BY null_cnt DESC, col_name;

-- Q2.2: Numeric sanity check (min, p01, p25, median, p75, p99, max) on key
-- continuous/day fields in application_train.
-- DAYS_EMPLOYED is shown BOTH raw and excluding the 365243 placeholder so the
-- distortion is directly visible.
SELECT
    'AMT_INCOME_TOTAL' AS metric,
    COUNT(AMT_INCOME_TOTAL) AS n_non_null,
    MIN(AMT_INCOME_TOTAL) AS min_val,
    QUANTILE_CONT(AMT_INCOME_TOTAL, 0.01) AS p01,
    QUANTILE_CONT(AMT_INCOME_TOTAL, 0.25) AS p25,
    QUANTILE_CONT(AMT_INCOME_TOTAL, 0.50) AS p50,
    QUANTILE_CONT(AMT_INCOME_TOTAL, 0.75) AS p75,
    QUANTILE_CONT(AMT_INCOME_TOTAL, 0.99) AS p99,
    MAX(AMT_INCOME_TOTAL) AS max_val
FROM application_train
UNION ALL
SELECT
    'AMT_CREDIT',
    COUNT(AMT_CREDIT),
    MIN(AMT_CREDIT),
    QUANTILE_CONT(AMT_CREDIT, 0.01),
    QUANTILE_CONT(AMT_CREDIT, 0.25),
    QUANTILE_CONT(AMT_CREDIT, 0.50),
    QUANTILE_CONT(AMT_CREDIT, 0.75),
    QUANTILE_CONT(AMT_CREDIT, 0.99),
    MAX(AMT_CREDIT)
FROM application_train
UNION ALL
SELECT
    'AMT_ANNUITY',
    COUNT(AMT_ANNUITY),
    MIN(AMT_ANNUITY),
    QUANTILE_CONT(AMT_ANNUITY, 0.01),
    QUANTILE_CONT(AMT_ANNUITY, 0.25),
    QUANTILE_CONT(AMT_ANNUITY, 0.50),
    QUANTILE_CONT(AMT_ANNUITY, 0.75),
    QUANTILE_CONT(AMT_ANNUITY, 0.99),
    MAX(AMT_ANNUITY)
FROM application_train
UNION ALL
SELECT
    'AGE_YEARS (-DAYS_BIRTH/365.25)',
    COUNT(DAYS_BIRTH),
    ROUND(MIN(-DAYS_BIRTH / 365.25), 2),
    ROUND(QUANTILE_CONT(-DAYS_BIRTH / 365.25, 0.01), 2),
    ROUND(QUANTILE_CONT(-DAYS_BIRTH / 365.25, 0.25), 2),
    ROUND(QUANTILE_CONT(-DAYS_BIRTH / 365.25, 0.50), 2),
    ROUND(QUANTILE_CONT(-DAYS_BIRTH / 365.25, 0.75), 2),
    ROUND(QUANTILE_CONT(-DAYS_BIRTH / 365.25, 0.99), 2),
    ROUND(MAX(-DAYS_BIRTH / 365.25), 2)
FROM application_train
UNION ALL
SELECT
    'DAYS_EMPLOYED (raw incl. 365243)',
    COUNT(DAYS_EMPLOYED),
    MIN(DAYS_EMPLOYED),
    QUANTILE_CONT(DAYS_EMPLOYED, 0.01),
    QUANTILE_CONT(DAYS_EMPLOYED, 0.25),
    QUANTILE_CONT(DAYS_EMPLOYED, 0.50),
    QUANTILE_CONT(DAYS_EMPLOYED, 0.75),
    QUANTILE_CONT(DAYS_EMPLOYED, 0.99),
    MAX(DAYS_EMPLOYED)
FROM application_train
UNION ALL
SELECT
    'DAYS_EMPLOYED (excl. 365243)',
    COUNT(DAYS_EMPLOYED) FILTER (WHERE DAYS_EMPLOYED <> 365243),
    MIN(DAYS_EMPLOYED) FILTER (WHERE DAYS_EMPLOYED <> 365243),
    QUANTILE_CONT(DAYS_EMPLOYED, 0.01) FILTER (WHERE DAYS_EMPLOYED <> 365243),
    QUANTILE_CONT(DAYS_EMPLOYED, 0.25) FILTER (WHERE DAYS_EMPLOYED <> 365243),
    QUANTILE_CONT(DAYS_EMPLOYED, 0.50) FILTER (WHERE DAYS_EMPLOYED <> 365243),
    QUANTILE_CONT(DAYS_EMPLOYED, 0.75) FILTER (WHERE DAYS_EMPLOYED <> 365243),
    QUANTILE_CONT(DAYS_EMPLOYED, 0.99) FILTER (WHERE DAYS_EMPLOYED <> 365243),
    MAX(DAYS_EMPLOYED) FILTER (WHERE DAYS_EMPLOYED <> 365243)
FROM application_train
UNION ALL
SELECT
    'OWN_CAR_AGE',
    COUNT(OWN_CAR_AGE),
    MIN(OWN_CAR_AGE),
    QUANTILE_CONT(OWN_CAR_AGE, 0.01),
    QUANTILE_CONT(OWN_CAR_AGE, 0.25),
    QUANTILE_CONT(OWN_CAR_AGE, 0.50),
    QUANTILE_CONT(OWN_CAR_AGE, 0.75),
    QUANTILE_CONT(OWN_CAR_AGE, 0.99),
    MAX(OWN_CAR_AGE)
FROM application_train;

-- Q2.3: Deep dive on DAYS_EMPLOYED placeholder (365243) and any other positive
-- values. Counts rows, share of baseline, default rate, and income-type makeup.
SELECT
    CASE
        WHEN DAYS_EMPLOYED = 365243 THEN 'placeholder_365243'
        WHEN DAYS_EMPLOYED > 0 THEN 'other_positive'
        WHEN DAYS_EMPLOYED = 0 THEN 'zero'
        WHEN DAYS_EMPLOYED IS NULL THEN 'null'
        ELSE 'negative_normal'
    END AS days_employed_bucket,
    COUNT(*) AS n_applicants,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 4) AS pct_of_train,
    SUM(TARGET) AS n_defaults,
    ROUND(100.0 * AVG(TARGET), 4) AS default_rate_pct,
    ROUND(AVG(DAYS_EMPLOYED), 1) AS mean_raw_days
FROM application_train
GROUP BY 1
ORDER BY n_applicants DESC;

-- Q2.4: Which NAME_INCOME_TYPE categories hold the DAYS_EMPLOYED = 365243 rows?
SELECT
    NAME_INCOME_TYPE,
    COUNT(*) AS total_in_type,
    COUNT(*) FILTER (WHERE DAYS_EMPLOYED = 365243) AS n_placeholder_365243,
    ROUND(100.0 * COUNT(*) FILTER (WHERE DAYS_EMPLOYED = 365243) / COUNT(*), 2) AS pct_placeholder
FROM application_train
GROUP BY NAME_INCOME_TYPE
ORDER BY n_placeholder_365243 DESC, total_in_type DESC;

-- Q2.5: Extreme income check (verify outliers such as the famous 117M income row).
SELECT
    SK_ID_CURR,
    TARGET,
    AMT_INCOME_TOTAL,
    AMT_CREDIT,
    NAME_INCOME_TYPE,
    NAME_CONTRACT_TYPE,
    OCCUPATION_TYPE
FROM application_train
ORDER BY AMT_INCOME_TOTAL DESC
LIMIT 10;

-- Q2.6: Categorical distributions for candidate segmentation fields (looking for
-- junk values like 'XNA', 'Unknown', rare categories).
SELECT 'NAME_CONTRACT_TYPE' AS col_name, COALESCE(NAME_CONTRACT_TYPE, '<NULL>') AS val, COUNT(*) AS n_rows
FROM application_train GROUP BY 1, 2
UNION ALL
SELECT 'NAME_INCOME_TYPE', COALESCE(NAME_INCOME_TYPE, '<NULL>'), COUNT(*)
FROM application_train GROUP BY 1, 2
UNION ALL
SELECT 'NAME_EDUCATION_TYPE', COALESCE(NAME_EDUCATION_TYPE, '<NULL>'), COUNT(*)
FROM application_train GROUP BY 1, 2
UNION ALL
SELECT 'NAME_FAMILY_STATUS', COALESCE(NAME_FAMILY_STATUS, '<NULL>'), COUNT(*)
FROM application_train GROUP BY 1, 2
UNION ALL
SELECT 'NAME_HOUSING_TYPE', COALESCE(NAME_HOUSING_TYPE, '<NULL>'), COUNT(*)
FROM application_train GROUP BY 1, 2
UNION ALL
SELECT 'CODE_GENDER', COALESCE(CODE_GENDER, '<NULL>'), COUNT(*)
FROM application_train GROUP BY 1, 2
UNION ALL
SELECT 'FLAG_OWN_CAR', COALESCE(FLAG_OWN_CAR, '<NULL>'), COUNT(*)
FROM application_train GROUP BY 1, 2
UNION ALL
SELECT 'FLAG_OWN_REALTY', COALESCE(FLAG_OWN_REALTY, '<NULL>'), COUNT(*)
FROM application_train GROUP BY 1, 2
ORDER BY col_name, n_rows DESC;

-- Q2.7: Check junk values ('XNA', 'Unknown', NULL) in high-cardinality
-- categoricals (OCCUPATION_TYPE, ORGANIZATION_TYPE).
SELECT 'OCCUPATION_TYPE' AS col_name, COALESCE(OCCUPATION_TYPE, '<NULL>') AS val, COUNT(*) AS n_rows
FROM application_train
WHERE OCCUPATION_TYPE IS NULL OR OCCUPATION_TYPE IN ('XNA', 'Unknown', 'Other')
GROUP BY 1, 2
UNION ALL
SELECT 'ORGANIZATION_TYPE', COALESCE(ORGANIZATION_TYPE, '<NULL>'), COUNT(*)
FROM application_train
WHERE ORGANIZATION_TYPE IS NULL OR ORGANIZATION_TYPE IN ('XNA', 'Unknown', 'Other')
GROUP BY 1, 2
ORDER BY col_name, n_rows DESC;

-- =============================================================================
-- SECTION 3: bureau — NULLS, NUMERICS, OVERDUE FIELDS, CATEGORICALS
-- =============================================================================

-- Q3.1: NULL counts and percentages for all bureau columns.
SELECT col_name, null_cnt, ROUND(100.0 * null_cnt / total_cnt, 4) AS null_pct
FROM (
    SELECT
        COUNT(*) AS total_cnt,
        COUNT(*) FILTER (WHERE SK_ID_CURR IS NULL) AS SK_ID_CURR,
        COUNT(*) FILTER (WHERE SK_ID_BUREAU IS NULL) AS SK_ID_BUREAU,
        COUNT(*) FILTER (WHERE CREDIT_ACTIVE IS NULL) AS CREDIT_ACTIVE,
        COUNT(*) FILTER (WHERE CREDIT_CURRENCY IS NULL) AS CREDIT_CURRENCY,
        COUNT(*) FILTER (WHERE DAYS_CREDIT IS NULL) AS DAYS_CREDIT,
        COUNT(*) FILTER (WHERE CREDIT_DAY_OVERDUE IS NULL) AS CREDIT_DAY_OVERDUE,
        COUNT(*) FILTER (WHERE DAYS_CREDIT_ENDDATE IS NULL) AS DAYS_CREDIT_ENDDATE,
        COUNT(*) FILTER (WHERE DAYS_ENDDATE_FACT IS NULL) AS DAYS_ENDDATE_FACT,
        COUNT(*) FILTER (WHERE AMT_CREDIT_MAX_OVERDUE IS NULL) AS AMT_CREDIT_MAX_OVERDUE,
        COUNT(*) FILTER (WHERE CNT_CREDIT_PROLONG IS NULL) AS CNT_CREDIT_PROLONG,
        COUNT(*) FILTER (WHERE AMT_CREDIT_SUM IS NULL) AS AMT_CREDIT_SUM,
        COUNT(*) FILTER (WHERE AMT_CREDIT_SUM_DEBT IS NULL) AS AMT_CREDIT_SUM_DEBT,
        COUNT(*) FILTER (WHERE AMT_CREDIT_SUM_LIMIT IS NULL) AS AMT_CREDIT_SUM_LIMIT,
        COUNT(*) FILTER (WHERE AMT_CREDIT_SUM_OVERDUE IS NULL) AS AMT_CREDIT_SUM_OVERDUE,
        COUNT(*) FILTER (WHERE CREDIT_TYPE IS NULL) AS CREDIT_TYPE,
        COUNT(*) FILTER (WHERE DAYS_CREDIT_UPDATE IS NULL) AS DAYS_CREDIT_UPDATE,
        COUNT(*) FILTER (WHERE AMT_ANNUITY IS NULL) AS AMT_ANNUITY
    FROM bureau
)
UNPIVOT (null_cnt FOR col_name IN (
    SK_ID_CURR, SK_ID_BUREAU, CREDIT_ACTIVE, CREDIT_CURRENCY, DAYS_CREDIT,
    CREDIT_DAY_OVERDUE, DAYS_CREDIT_ENDDATE, DAYS_ENDDATE_FACT,
    AMT_CREDIT_MAX_OVERDUE, CNT_CREDIT_PROLONG, AMT_CREDIT_SUM,
    AMT_CREDIT_SUM_DEBT, AMT_CREDIT_SUM_LIMIT, AMT_CREDIT_SUM_OVERDUE,
    CREDIT_TYPE, DAYS_CREDIT_UPDATE, AMT_ANNUITY
))
ORDER BY null_cnt DESC, col_name;

-- Q3.2: Numeric sanity, NULL counts, and non-zero counts in bureau.
-- Note: NULL means UNKNOWN, not zero — especially AMT_CREDIT_MAX_OVERDUE
-- (65.51% NULL at record level; see Q3.1). n_gt_zero only counts known
-- positive rows, so always read it alongside n_null / n_non_null.
SELECT
    'DAYS_CREDIT' AS metric,
    COUNT(DAYS_CREDIT) AS n_non_null,
    COUNT(*) FILTER (WHERE DAYS_CREDIT IS NULL) AS n_null,
    ROUND(100.0 * COUNT(*) FILTER (WHERE DAYS_CREDIT IS NULL) / COUNT(*), 2) AS pct_null,
    MIN(DAYS_CREDIT) AS min_val,
    QUANTILE_CONT(DAYS_CREDIT, 0.50) AS p50,
    QUANTILE_CONT(DAYS_CREDIT, 0.99) AS p99,
    MAX(DAYS_CREDIT) AS max_val,
    COUNT(*) FILTER (WHERE DAYS_CREDIT > 0) AS n_gt_zero,
    ROUND(100.0 * COUNT(*) FILTER (WHERE DAYS_CREDIT > 0) / NULLIF(COUNT(DAYS_CREDIT), 0), 2) AS pct_gt_zero_non_null
FROM bureau
UNION ALL
SELECT
    'CREDIT_DAY_OVERDUE',
    COUNT(CREDIT_DAY_OVERDUE),
    COUNT(*) FILTER (WHERE CREDIT_DAY_OVERDUE IS NULL),
    ROUND(100.0 * COUNT(*) FILTER (WHERE CREDIT_DAY_OVERDUE IS NULL) / COUNT(*), 2),
    MIN(CREDIT_DAY_OVERDUE),
    QUANTILE_CONT(CREDIT_DAY_OVERDUE, 0.50),
    QUANTILE_CONT(CREDIT_DAY_OVERDUE, 0.99),
    MAX(CREDIT_DAY_OVERDUE),
    COUNT(*) FILTER (WHERE CREDIT_DAY_OVERDUE > 0),
    ROUND(100.0 * COUNT(*) FILTER (WHERE CREDIT_DAY_OVERDUE > 0) / NULLIF(COUNT(CREDIT_DAY_OVERDUE), 0), 2)
FROM bureau
UNION ALL
SELECT
    'AMT_CREDIT_SUM_OVERDUE',
    COUNT(AMT_CREDIT_SUM_OVERDUE),
    COUNT(*) FILTER (WHERE AMT_CREDIT_SUM_OVERDUE IS NULL),
    ROUND(100.0 * COUNT(*) FILTER (WHERE AMT_CREDIT_SUM_OVERDUE IS NULL) / COUNT(*), 2),
    MIN(AMT_CREDIT_SUM_OVERDUE),
    QUANTILE_CONT(AMT_CREDIT_SUM_OVERDUE, 0.50),
    QUANTILE_CONT(AMT_CREDIT_SUM_OVERDUE, 0.99),
    MAX(AMT_CREDIT_SUM_OVERDUE),
    COUNT(*) FILTER (WHERE AMT_CREDIT_SUM_OVERDUE > 0),
    ROUND(100.0 * COUNT(*) FILTER (WHERE AMT_CREDIT_SUM_OVERDUE > 0) / NULLIF(COUNT(AMT_CREDIT_SUM_OVERDUE), 0), 2)
FROM bureau
UNION ALL
SELECT
    'AMT_CREDIT_MAX_OVERDUE',
    COUNT(AMT_CREDIT_MAX_OVERDUE),
    COUNT(*) FILTER (WHERE AMT_CREDIT_MAX_OVERDUE IS NULL),
    ROUND(100.0 * COUNT(*) FILTER (WHERE AMT_CREDIT_MAX_OVERDUE IS NULL) / COUNT(*), 2),
    MIN(AMT_CREDIT_MAX_OVERDUE),
    QUANTILE_CONT(AMT_CREDIT_MAX_OVERDUE, 0.50),
    QUANTILE_CONT(AMT_CREDIT_MAX_OVERDUE, 0.99),
    MAX(AMT_CREDIT_MAX_OVERDUE),
    COUNT(*) FILTER (WHERE AMT_CREDIT_MAX_OVERDUE > 0),
    ROUND(100.0 * COUNT(*) FILTER (WHERE AMT_CREDIT_MAX_OVERDUE > 0) / NULLIF(COUNT(AMT_CREDIT_MAX_OVERDUE), 0), 2)
FROM bureau
UNION ALL
SELECT
    'CNT_CREDIT_PROLONG',
    COUNT(CNT_CREDIT_PROLONG),
    COUNT(*) FILTER (WHERE CNT_CREDIT_PROLONG IS NULL),
    ROUND(100.0 * COUNT(*) FILTER (WHERE CNT_CREDIT_PROLONG IS NULL) / COUNT(*), 2),
    MIN(CNT_CREDIT_PROLONG),
    QUANTILE_CONT(CNT_CREDIT_PROLONG, 0.50),
    QUANTILE_CONT(CNT_CREDIT_PROLONG, 0.99),
    MAX(CNT_CREDIT_PROLONG),
    COUNT(*) FILTER (WHERE CNT_CREDIT_PROLONG > 0),
    ROUND(100.0 * COUNT(*) FILTER (WHERE CNT_CREDIT_PROLONG > 0) / NULLIF(COUNT(CNT_CREDIT_PROLONG), 0), 2)
FROM bureau
UNION ALL
SELECT
    'AMT_CREDIT_SUM',
    COUNT(AMT_CREDIT_SUM),
    COUNT(*) FILTER (WHERE AMT_CREDIT_SUM IS NULL),
    ROUND(100.0 * COUNT(*) FILTER (WHERE AMT_CREDIT_SUM IS NULL) / COUNT(*), 2),
    MIN(AMT_CREDIT_SUM),
    QUANTILE_CONT(AMT_CREDIT_SUM, 0.50),
    QUANTILE_CONT(AMT_CREDIT_SUM, 0.99),
    MAX(AMT_CREDIT_SUM),
    COUNT(*) FILTER (WHERE AMT_CREDIT_SUM > 0),
    ROUND(100.0 * COUNT(*) FILTER (WHERE AMT_CREDIT_SUM > 0) / NULLIF(COUNT(AMT_CREDIT_SUM), 0), 2)
FROM bureau;

-- Q3.3: Applicant-level bureau file_status and overdue-signal counts PLUS
-- default rates (TARGET = 1) among application_train applicants.
-- Lets docs/metric_definitions.md compare candidate "overdue account" rules
-- on both flagged volume and observed default rate (with sample sizes).
-- Keeps "no bureau file" and "all AMT_CREDIT_MAX_OVERDUE NULL (unknown)"
-- separate from verified zero.
WITH b_app AS (
    SELECT
        SK_ID_CURR,
        COUNT(*) AS n_records,
        COUNT(*) FILTER (WHERE CREDIT_DAY_OVERDUE > 0) AS n_dpd_gt0,
        COUNT(*) FILTER (WHERE AMT_CREDIT_SUM_OVERDUE > 0) AS n_amt_overdue_gt0,
        COUNT(*) FILTER (WHERE AMT_CREDIT_MAX_OVERDUE > 0) AS n_max_overdue_gt0,
        COUNT(AMT_CREDIT_MAX_OVERDUE) AS n_max_overdue_non_null
    FROM bureau
    GROUP BY SK_ID_CURR
)
SELECT
    CASE WHEN b_app.SK_ID_CURR IS NULL THEN 'no_bureau_file' ELSE 'has_bureau_file' END AS file_status,
    COUNT(*) AS n_applicants,
    SUM(a.TARGET) AS n_defaults,
    ROUND(100.0 * AVG(a.TARGET), 4) AS default_rate_pct,
    COUNT(*) FILTER (WHERE b_app.n_dpd_gt0 > 0) AS apps_dpd_gt0,
    ROUND(100.0 * AVG(a.TARGET) FILTER (WHERE b_app.n_dpd_gt0 > 0), 4) AS def_rate_dpd_gt0_pct,
    COUNT(*) FILTER (WHERE b_app.n_amt_overdue_gt0 > 0) AS apps_amt_overdue_gt0,
    ROUND(100.0 * AVG(a.TARGET) FILTER (WHERE b_app.n_amt_overdue_gt0 > 0), 4) AS def_rate_amt_overdue_gt0_pct,
    COUNT(*) FILTER (WHERE b_app.n_max_overdue_gt0 > 0) AS apps_max_overdue_gt0,
    ROUND(100.0 * AVG(a.TARGET) FILTER (WHERE b_app.n_max_overdue_gt0 > 0), 4) AS def_rate_max_overdue_gt0_pct,
    COUNT(*) FILTER (WHERE b_app.SK_ID_CURR IS NOT NULL AND b_app.n_max_overdue_non_null = 0) AS apps_max_overdue_all_null,
    ROUND(100.0 * AVG(a.TARGET) FILTER (WHERE b_app.SK_ID_CURR IS NOT NULL AND b_app.n_max_overdue_non_null = 0), 4) AS def_rate_max_overdue_all_null_pct
FROM application_train a
LEFT JOIN b_app USING (SK_ID_CURR)
GROUP BY 1
ORDER BY 1;

-- Q3.4: Categorical distributions in bureau.
SELECT 'CREDIT_ACTIVE' AS col_name, COALESCE(CREDIT_ACTIVE, '<NULL>') AS val, COUNT(*) AS n_rows
FROM bureau GROUP BY 1, 2
UNION ALL
SELECT 'CREDIT_CURRENCY', COALESCE(CREDIT_CURRENCY, '<NULL>'), COUNT(*)
FROM bureau GROUP BY 1, 2
UNION ALL
SELECT 'CREDIT_TYPE', COALESCE(CREDIT_TYPE, '<NULL>'), COUNT(*)
FROM bureau GROUP BY 1, 2
ORDER BY col_name, n_rows DESC;

-- =============================================================================
-- SECTION 4: previous_application — NULLS, PLACEHOLDERS, CATEGORICALS
-- =============================================================================

-- Q4.1: NULL counts and percentages for key previous_application columns.
SELECT col_name, null_cnt, ROUND(100.0 * null_cnt / total_cnt, 4) AS null_pct
FROM (
    SELECT
        COUNT(*) AS total_cnt,
        COUNT(*) FILTER (WHERE SK_ID_PREV IS NULL) AS SK_ID_PREV,
        COUNT(*) FILTER (WHERE SK_ID_CURR IS NULL) AS SK_ID_CURR,
        COUNT(*) FILTER (WHERE NAME_CONTRACT_TYPE IS NULL) AS NAME_CONTRACT_TYPE,
        COUNT(*) FILTER (WHERE NAME_CONTRACT_STATUS IS NULL) AS NAME_CONTRACT_STATUS,
        COUNT(*) FILTER (WHERE CODE_REJECT_REASON IS NULL) AS CODE_REJECT_REASON,
        COUNT(*) FILTER (WHERE DAYS_DECISION IS NULL) AS DAYS_DECISION,
        COUNT(*) FILTER (WHERE AMT_APPLICATION IS NULL) AS AMT_APPLICATION,
        COUNT(*) FILTER (WHERE AMT_CREDIT IS NULL) AS AMT_CREDIT,
        COUNT(*) FILTER (WHERE AMT_ANNUITY IS NULL) AS AMT_ANNUITY,
        COUNT(*) FILTER (WHERE CNT_PAYMENT IS NULL) AS CNT_PAYMENT,
        COUNT(*) FILTER (WHERE DAYS_FIRST_DRAWING IS NULL) AS DAYS_FIRST_DRAWING,
        COUNT(*) FILTER (WHERE DAYS_FIRST_DUE IS NULL) AS DAYS_FIRST_DUE,
        COUNT(*) FILTER (WHERE DAYS_LAST_DUE_1ST_VERSION IS NULL) AS DAYS_LAST_DUE_1ST_VERSION,
        COUNT(*) FILTER (WHERE DAYS_LAST_DUE IS NULL) AS DAYS_LAST_DUE,
        COUNT(*) FILTER (WHERE DAYS_TERMINATION IS NULL) AS DAYS_TERMINATION
    FROM previous_application
)
UNPIVOT (null_cnt FOR col_name IN (
    SK_ID_PREV, SK_ID_CURR, NAME_CONTRACT_TYPE, NAME_CONTRACT_STATUS,
    CODE_REJECT_REASON, DAYS_DECISION, AMT_APPLICATION, AMT_CREDIT, AMT_ANNUITY,
    CNT_PAYMENT, DAYS_FIRST_DRAWING, DAYS_FIRST_DUE, DAYS_LAST_DUE_1ST_VERSION,
    DAYS_LAST_DUE, DAYS_TERMINATION
))
ORDER BY null_cnt DESC, col_name;

-- Q4.2: Check 365243 placeholder counts across previous_application date fields.
SELECT
    'DAYS_DECISION' AS col_name,
    COUNT(*) FILTER (WHERE DAYS_DECISION = 365243) AS n_365243,
    MIN(DAYS_DECISION) AS min_val,
    MAX(DAYS_DECISION) FILTER (WHERE DAYS_DECISION <> 365243) AS max_excl_365243
FROM previous_application
UNION ALL
SELECT
    'DAYS_FIRST_DRAWING',
    COUNT(*) FILTER (WHERE DAYS_FIRST_DRAWING = 365243),
    MIN(DAYS_FIRST_DRAWING),
    MAX(DAYS_FIRST_DRAWING) FILTER (WHERE DAYS_FIRST_DRAWING <> 365243)
FROM previous_application
UNION ALL
SELECT
    'DAYS_FIRST_DUE',
    COUNT(*) FILTER (WHERE DAYS_FIRST_DUE = 365243),
    MIN(DAYS_FIRST_DUE),
    MAX(DAYS_FIRST_DUE) FILTER (WHERE DAYS_FIRST_DUE <> 365243)
FROM previous_application
UNION ALL
SELECT
    'DAYS_LAST_DUE_1ST_VERSION',
    COUNT(*) FILTER (WHERE DAYS_LAST_DUE_1ST_VERSION = 365243),
    MIN(DAYS_LAST_DUE_1ST_VERSION),
    MAX(DAYS_LAST_DUE_1ST_VERSION) FILTER (WHERE DAYS_LAST_DUE_1ST_VERSION <> 365243)
FROM previous_application
UNION ALL
SELECT
    'DAYS_LAST_DUE',
    COUNT(*) FILTER (WHERE DAYS_LAST_DUE = 365243),
    MIN(DAYS_LAST_DUE),
    MAX(DAYS_LAST_DUE) FILTER (WHERE DAYS_LAST_DUE <> 365243)
FROM previous_application
UNION ALL
SELECT
    'DAYS_TERMINATION',
    COUNT(*) FILTER (WHERE DAYS_TERMINATION = 365243),
    MIN(DAYS_TERMINATION),
    MAX(DAYS_TERMINATION) FILTER (WHERE DAYS_TERMINATION <> 365243)
FROM previous_application;

-- Q4.3: Categorical distributions for key previous_application columns
-- (flags XNA, XAP, outcome statuses, reject reasons).
SELECT 'NAME_CONTRACT_TYPE' AS col_name, COALESCE(NAME_CONTRACT_TYPE, '<NULL>') AS val, COUNT(*) AS n_rows
FROM previous_application GROUP BY 1, 2
UNION ALL
SELECT 'NAME_CONTRACT_STATUS', COALESCE(NAME_CONTRACT_STATUS, '<NULL>'), COUNT(*)
FROM previous_application GROUP BY 1, 2
UNION ALL
SELECT 'CODE_REJECT_REASON', COALESCE(CODE_REJECT_REASON, '<NULL>'), COUNT(*)
FROM previous_application GROUP BY 1, 2
UNION ALL
SELECT 'NAME_CLIENT_TYPE', COALESCE(NAME_CLIENT_TYPE, '<NULL>'), COUNT(*)
FROM previous_application GROUP BY 1, 2
ORDER BY col_name, n_rows DESC;

-- =============================================================================
-- SECTION 5: installments_payments — NULLS, DUPLICATE KEYS, DPD SANITY
-- =============================================================================

-- Q5.1: NULL counts and percentages for all installments_payments columns.
SELECT col_name, null_cnt, ROUND(100.0 * null_cnt / total_cnt, 4) AS null_pct
FROM (
    SELECT
        COUNT(*) AS total_cnt,
        COUNT(*) FILTER (WHERE SK_ID_PREV IS NULL) AS SK_ID_PREV,
        COUNT(*) FILTER (WHERE SK_ID_CURR IS NULL) AS SK_ID_CURR,
        COUNT(*) FILTER (WHERE NUM_INSTALMENT_VERSION IS NULL) AS NUM_INSTALMENT_VERSION,
        COUNT(*) FILTER (WHERE NUM_INSTALMENT_NUMBER IS NULL) AS NUM_INSTALMENT_NUMBER,
        COUNT(*) FILTER (WHERE DAYS_INSTALMENT IS NULL) AS DAYS_INSTALMENT,
        COUNT(*) FILTER (WHERE DAYS_ENTRY_PAYMENT IS NULL) AS DAYS_ENTRY_PAYMENT,
        COUNT(*) FILTER (WHERE AMT_INSTALMENT IS NULL) AS AMT_INSTALMENT,
        COUNT(*) FILTER (WHERE AMT_PAYMENT IS NULL) AS AMT_PAYMENT
    FROM installments_payments
)
UNPIVOT (null_cnt FOR col_name IN (
    SK_ID_PREV, SK_ID_CURR, NUM_INSTALMENT_VERSION, NUM_INSTALMENT_NUMBER,
    DAYS_INSTALMENT, DAYS_ENTRY_PAYMENT, AMT_INSTALMENT, AMT_PAYMENT
))
ORDER BY null_cnt DESC, col_name;

-- Q5.2: Diagnose the duplicate (SK_ID_PREV, NUM_INSTALMENT_NUMBER) keys flagged
-- in logs/reconciliation_log.md. Distinguishes exact duplicate rows from split/
-- partial payments and version changes (e.g. loan restructuring).
WITH grp AS (
    SELECT
        SK_ID_PREV,
        NUM_INSTALMENT_NUMBER,
        COUNT(*) AS rows_in_key,
        COUNT(DISTINCT NUM_INSTALMENT_VERSION) AS n_versions,
        COUNT(DISTINCT DAYS_INSTALMENT) AS n_due_dates,
        COUNT(DISTINCT DAYS_ENTRY_PAYMENT) AS n_pay_dates,
        COUNT(DISTINCT AMT_INSTALMENT) AS n_amt_inst,
        COUNT(DISTINCT AMT_PAYMENT) AS n_amt_pay,
        SUM(AMT_PAYMENT) AS sum_pay,
        MAX(AMT_INSTALMENT) AS max_inst
    FROM installments_payments
    GROUP BY SK_ID_PREV, NUM_INSTALMENT_NUMBER
    HAVING COUNT(*) > 1
)
SELECT
    COUNT(*) AS dup_key_groups,
    SUM(rows_in_key) AS total_rows_in_dup_groups,
    SUM(rows_in_key - 1) AS extra_rows_above_unique,
    MAX(rows_in_key) AS max_rows_per_key,
    COUNT(*) FILTER (WHERE n_versions > 1) AS groups_diff_version,
    COUNT(*) FILTER (WHERE n_due_dates > 1) AS groups_diff_due_date,
    COUNT(*) FILTER (WHERE n_pay_dates > 1) AS groups_diff_pay_date,
    COUNT(*) FILTER (WHERE n_amt_pay > 1) AS groups_diff_amt_payment,
    COUNT(*) FILTER (WHERE ABS(sum_pay - max_inst) < 0.01) AS groups_sum_pay_equals_inst
FROM grp;

-- Q5.3: Sample 3 duplicate (SK_ID_PREV, NUM_INSTALMENT_NUMBER) groups to see
-- concrete rows (helps confirm split/partial payment behavior).
WITH sample_keys AS (
    SELECT SK_ID_PREV, NUM_INSTALMENT_NUMBER
    FROM installments_payments
    GROUP BY SK_ID_PREV, NUM_INSTALMENT_NUMBER
    HAVING COUNT(*) = 2
    ORDER BY SK_ID_PREV, NUM_INSTALMENT_NUMBER
    LIMIT 3
)
SELECT i.*
FROM installments_payments i
JOIN sample_keys s
  ON i.SK_ID_PREV = s.SK_ID_PREV
 AND i.NUM_INSTALMENT_NUMBER = s.NUM_INSTALMENT_NUMBER
ORDER BY i.SK_ID_PREV, i.NUM_INSTALMENT_NUMBER, i.DAYS_ENTRY_PAYMENT;

-- Q5.4: Numeric sanity on installment amounts, dates, and raw row-level DPD
-- (DAYS_ENTRY_PAYMENT - DAYS_INSTALMENT; positive = paid late).
-- Note: raw DPD ignores partial payments and unpaid NULL payment dates;
-- formal handling is decided in docs/metric_definitions.md.
SELECT
    'DAYS_INSTALMENT' AS metric,
    COUNT(DAYS_INSTALMENT) AS n_non_null,
    MIN(DAYS_INSTALMENT) AS min_val,
    QUANTILE_CONT(DAYS_INSTALMENT, 0.01) AS p01,
    QUANTILE_CONT(DAYS_INSTALMENT, 0.50) AS p50,
    QUANTILE_CONT(DAYS_INSTALMENT, 0.99) AS p99,
    MAX(DAYS_INSTALMENT) AS max_val
FROM installments_payments
UNION ALL
SELECT
    'DAYS_ENTRY_PAYMENT',
    COUNT(DAYS_ENTRY_PAYMENT),
    MIN(DAYS_ENTRY_PAYMENT),
    QUANTILE_CONT(DAYS_ENTRY_PAYMENT, 0.01),
    QUANTILE_CONT(DAYS_ENTRY_PAYMENT, 0.50),
    QUANTILE_CONT(DAYS_ENTRY_PAYMENT, 0.99),
    MAX(DAYS_ENTRY_PAYMENT)
FROM installments_payments
UNION ALL
SELECT
    'AMT_INSTALMENT',
    COUNT(AMT_INSTALMENT),
    MIN(AMT_INSTALMENT),
    QUANTILE_CONT(AMT_INSTALMENT, 0.01),
    QUANTILE_CONT(AMT_INSTALMENT, 0.50),
    QUANTILE_CONT(AMT_INSTALMENT, 0.99),
    MAX(AMT_INSTALMENT)
FROM installments_payments
UNION ALL
SELECT
    'AMT_PAYMENT',
    COUNT(AMT_PAYMENT),
    MIN(AMT_PAYMENT),
    QUANTILE_CONT(AMT_PAYMENT, 0.01),
    QUANTILE_CONT(AMT_PAYMENT, 0.50),
    QUANTILE_CONT(AMT_PAYMENT, 0.99),
    MAX(AMT_PAYMENT)
FROM installments_payments
UNION ALL
SELECT
    'RAW_DPD (ENTRY - DUE)',
    COUNT(DAYS_ENTRY_PAYMENT - DAYS_INSTALMENT),
    MIN(DAYS_ENTRY_PAYMENT - DAYS_INSTALMENT),
    QUANTILE_CONT(DAYS_ENTRY_PAYMENT - DAYS_INSTALMENT, 0.01),
    QUANTILE_CONT(DAYS_ENTRY_PAYMENT - DAYS_INSTALMENT, 0.50),
    QUANTILE_CONT(DAYS_ENTRY_PAYMENT - DAYS_INSTALMENT, 0.99),
    MAX(DAYS_ENTRY_PAYMENT - DAYS_INSTALMENT)
FROM installments_payments;

-- Q5.5: Payment anomaly counts after the two-step version-aware collapse to
-- (SK_ID_PREV, NUM_INSTALMENT_NUMBER) (matches docs/metric_definitions.md §5).
-- Step 1 collapses split payments within each NUM_INSTALMENT_VERSION.
-- Step 2 sums scheduled AMT_INSTALMENT across distinct versions while
-- deduplicating identical cross-version (last_pay_date, total_paid) payments
-- (within 0.01) so multi-version rows do not double-count payments or fabricate
-- overpayments (old versioned unit inflated n_overpaid to 179,407; raw rows
-- inflated n_underpaid to 1,295,493).
-- Note: NULL payment dates/amounts stay flagged as missing, never zero.
WITH by_ver AS (
    SELECT
        SK_ID_PREV,
        NUM_INSTALMENT_NUMBER,
        NUM_INSTALMENT_VERSION,
        MIN(DAYS_INSTALMENT) AS v_due_date,
        MAX(DAYS_ENTRY_PAYMENT) AS v_last_pay_date,
        MAX(AMT_INSTALMENT) AS v_inst_amt,
        SUM(AMT_PAYMENT) AS v_total_paid,
        COUNT(*) FILTER (WHERE DAYS_ENTRY_PAYMENT IS NULL OR AMT_PAYMENT IS NULL) AS v_null_rows
    FROM installments_payments
    GROUP BY 1, 2, 3
),
collapsed AS (
    SELECT
        SK_ID_PREV,
        NUM_INSTALMENT_NUMBER,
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
        COUNT(*) FILTER (WHERE v_total_paid IS NOT NULL) AS n_non_null_versions
    FROM by_ver
    GROUP BY 1, 2
)
SELECT
    COUNT(*) AS total_installments,
    COUNT(*) FILTER (WHERE n_null_rows > 0) AS n_with_any_null_row,
    COUNT(*) FILTER (WHERE n_non_null_versions = 0) AS n_all_null_no_payment,
    COUNT(*) FILTER (WHERE inst_amt = 0) AS n_zero_amt_inst,
    COUNT(*) FILTER (WHERE total_paid = 0) AS n_zero_total_paid,
    COUNT(*) FILTER (WHERE n_null_rows = 0 AND inst_amt > 0 AND total_paid < inst_amt - 0.01) AS n_short_paid_inst,
    COUNT(*) FILTER (WHERE n_null_rows = 0 AND inst_amt > 0 AND total_paid > inst_amt + 0.01) AS n_overpaid_inst,
    COUNT(*) FILTER (WHERE completion_date > due_date) AS n_late_incl_short_paid,
    COUNT(*) FILTER (WHERE completion_date - due_date >= 60) AS n_dpd_60plus_incl_short_paid,
    COUNT(*) FILTER (WHERE n_versions > 1 AND n_null_rows = 0 AND ABS(inst_amt - total_paid) >= 0.01) AS n_mv_mismatch_non_null
FROM collapsed;

-- Q5.6: Distribution of rows per applicant in child tables (restricted to
-- application_train) to document fan-out magnitude if joined before aggregating.
SELECT 'bureau' AS child_table,
       COUNT(*) AS applicants_with_rows,
       MIN(n_rows) AS min_rows,
       QUANTILE_CONT(n_rows, 0.50) AS median_rows,
       QUANTILE_CONT(n_rows, 0.95) AS p95_rows,
       MAX(n_rows) AS max_rows
FROM (
    SELECT b.SK_ID_CURR, COUNT(*) AS n_rows
    FROM bureau b
    JOIN (SELECT SK_ID_CURR FROM application_train) a USING (SK_ID_CURR)
    GROUP BY b.SK_ID_CURR
)
UNION ALL
SELECT 'previous_application',
       COUNT(*),
       MIN(n_rows),
       QUANTILE_CONT(n_rows, 0.50),
       QUANTILE_CONT(n_rows, 0.95),
       MAX(n_rows)
FROM (
    SELECT p.SK_ID_CURR, COUNT(*) AS n_rows
    FROM previous_application p
    JOIN (SELECT SK_ID_CURR FROM application_train) a USING (SK_ID_CURR)
    GROUP BY p.SK_ID_CURR
)
UNION ALL
SELECT 'installments_payments',
       COUNT(*),
       MIN(n_rows),
       QUANTILE_CONT(n_rows, 0.50),
       QUANTILE_CONT(n_rows, 0.95),
       MAX(n_rows)
FROM (
    SELECT i.SK_ID_CURR, COUNT(*) AS n_rows
    FROM installments_payments i
    JOIN (SELECT SK_ID_CURR FROM application_train) a USING (SK_ID_CURR)
    GROUP BY i.SK_ID_CURR
);
