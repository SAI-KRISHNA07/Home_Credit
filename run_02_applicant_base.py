"""Runner, assertions, independent pandas cross-check, and analytical checks
for sql/02_applicant_base.sql.

Builds installments_collapsed (12,861,994 rows) and applicant_base (307,511
rows) in home_credit.duckdb, verifies:
  1. SK_ID_PREV -> single SK_ID_CURR uniqueness (validates ANY_VALUE).
  2. installments_collapsed row count & key uniqueness.
  3. Row count = 307,511 after EVERY join stage.
  4. Bucket, band, and flag counts matching docs/metric_definitions.md.
  5. Independent raw-CSV pandas re-implementation of the installment collapse
     across 200 stratified train applicants (non-circular verification!).
  6. Checks A-E:
       A. ORGANIZATION_TYPE = 'XNA' vs DAYS_EMPLOYED = 365243 (exact 1:1)
       B. inst_history_status x NAME_CONTRACT_TYPE + exact mix decomposition
       C. Previous refusals by prev_app_cnt band & refusal share band
       D. (Included in B: exact direct-standardization share of 2.21 pp gap)
       E. Combined 3 red flags (size, default rate, share of defaults, Venn)

Usage: python run_02_applicant_base.py
"""

import sys
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parent
DATA_DIR = ROOT / "data"
DB_PATH = ROOT / "home_credit.duckdb"
SQL_FILE = ROOT / "sql" / "02_applicant_base.sql"
RAW_INST_CSV = DATA_DIR / "installments_payments.csv"
LOG_FILE = ROOT / "logs" / "reconciliation_log.md"

BASELINE = 307_511
EXPECTED_COLLAPSED_ROWS = 12_861_994

EXPECTED_BUREAU = {
    "no_bureau_file": 44_020,
    "file_not_currently_overdue": 260_094,
    "file_currently_overdue": 3_397,
}
EXPECTED_PREV = {
    "no_previous_application": 16_454,
}
EXPECTED_INST = {
    "no_installment_history": 15_868,
    "has_installment_history": 291_643,
}
EXPECTED_INCOME_BANDS = {
    "B1_le_99k": 63_671,
    "B2_99k_135k": 85_756,
    "B3_135k_162k": 35_453,
    "B4_162k_225k": 75_513,
    "B5_gt_225k": 47_118,
}


def pandas_raw_csv_crosscheck(con, sample_ids: list[int]) -> tuple[int, int, list[str]]:
    """Independently read data/installments_payments.csv in chunks using pandas,
    re-implement the two-step version-aware collapse for sample_ids, and compare
    per-applicant counts against DuckDB applicant_base."""
    import pandas as pd

    id_set = set(int(x) for x in sample_ids)
    chunks = []
    usecols = [
        "SK_ID_PREV",
        "SK_ID_CURR",
        "NUM_INSTALMENT_VERSION",
        "NUM_INSTALMENT_NUMBER",
        "DAYS_INSTALMENT",
        "DAYS_ENTRY_PAYMENT",
        "AMT_INSTALMENT",
        "AMT_PAYMENT",
    ]
    for ch in pd.read_csv(RAW_INST_CSV, usecols=usecols, chunksize=500_000):
        hit = ch[ch["SK_ID_CURR"].isin(id_set)]
        if not hit.empty:
            chunks.append(hit)
    raw = pd.concat(chunks, ignore_index=True)

    # Mark row-level NULL payment before grouping
    raw["_is_null_row"] = raw["DAYS_ENTRY_PAYMENT"].isna() | raw["AMT_PAYMENT"].isna()

    # Step 1: collapse split payments WITHIN each NUM_INSTALMENT_VERSION
    by_ver = (
        raw.groupby(
            ["SK_ID_PREV", "NUM_INSTALMENT_NUMBER", "NUM_INSTALMENT_VERSION"],
            as_index=False,
        )
        .agg(
            SK_ID_CURR=("SK_ID_CURR", "first"),
            v_due_date=("DAYS_INSTALMENT", "min"),
            v_last_pay_date=("DAYS_ENTRY_PAYMENT", "max"),
            v_inst_amt=("AMT_INSTALMENT", "max"),
            # pandas sum() returns 0.0 when all values are NaN unless min_count=1!
            v_total_paid=("AMT_PAYMENT", lambda s: s.sum(min_count=1)),
            v_null_rows=("_is_null_row", "sum"),
        )
    )

    # Step 2: roll up across versions to (SK_ID_PREV, NUM_INSTALMENT_NUMBER)
    def collapse_inst(g: pd.DataFrame) -> pd.Series:
        n_ver = len(g)
        nn_paid = g["v_total_paid"].dropna()
        nn_dates = g["v_last_pay_date"].dropna()
        n_nn = len(nn_paid)
        inst_amt = g["v_inst_amt"].sum()
        n_null_rows = int(g["v_null_rows"].sum())
        dedup = (
            n_ver > 1
            and n_nn > 1
            and (nn_paid.max() - nn_paid.min()) < 0.01
            and nn_dates.nunique() == 1
        )
        if n_nn == 0:
            total_paid = float("nan")
        elif dedup:
            total_paid = float(nn_paid.max())
        else:
            total_paid = float(nn_paid.sum())
        is_all_null = n_nn == 0
        is_zero_amt = inst_amt == 0
        is_short_paid = (
            n_null_rows == 0
            and inst_amt > 0
            and total_paid < inst_amt - 0.01
        )
        return pd.Series(
            {
                "SK_ID_CURR": int(g["SK_ID_CURR"].iloc[0]),
                "is_all_null": is_all_null,
                "has_any_null": n_null_rows > 0,
                "is_zero_amt": is_zero_amt,
                "is_short_paid": is_short_paid,
            }
        )

    collapsed = (
        by_ver.groupby(["SK_ID_PREV", "NUM_INSTALMENT_NUMBER"], as_index=False)
        .apply(collapse_inst, include_groups=False)
    )

    pd_agg = (
        collapsed.groupby("SK_ID_CURR", as_index=False)
        .agg(
            pd_inst_cnt=("SK_ID_PREV", "count"),
            pd_no_pay_cnt=("is_all_null", "sum"),
            pd_any_null_cnt=("has_any_null", "sum"),
            pd_zero_amt_cnt=("is_zero_amt", "sum"),
            pd_short_paid_cnt=("is_short_paid", "sum"),
        )
    )
    pd_agg[["pd_no_pay_cnt", "pd_any_null_cnt", "pd_zero_amt_cnt", "pd_short_paid_cnt"]] = (
        pd_agg[["pd_no_pay_cnt", "pd_any_null_cnt", "pd_zero_amt_cnt", "pd_short_paid_cnt"]].astype(int)
    )

    # Fetch DuckDB values for the exact same 200 applicants
    id_sql = ",".join(str(x) for x in sample_ids)
    sql_agg = con.execute(
        f"""
        SELECT
            SK_ID_CURR,
            inst_cnt AS sql_inst_cnt,
            inst_no_payment_cnt AS sql_no_pay_cnt,
            inst_any_null_cnt AS sql_any_null_cnt,
            inst_zero_amt_cnt AS sql_zero_amt_cnt,
            inst_short_paid_cnt AS sql_short_paid_cnt
        FROM applicant_base
        WHERE SK_ID_CURR IN ({id_sql})
        ORDER BY SK_ID_CURR
        """
    ).fetchdf()

    merged = sql_agg.merge(pd_agg, on="SK_ID_CURR", how="outer")
    cols = [
        ("inst_cnt", "sql_inst_cnt", "pd_inst_cnt"),
        ("no_payment_cnt", "sql_no_pay_cnt", "pd_no_pay_cnt"),
        ("any_null_cnt", "sql_any_null_cnt", "pd_any_null_cnt"),
        ("zero_amt_cnt", "sql_zero_amt_cnt", "pd_zero_amt_cnt"),
        ("short_paid_cnt", "sql_short_paid_cnt", "pd_short_paid_cnt"),
    ]
    mismatches = []
    matched = 0
    for _, row in merged.iterrows():
        ok = True
        for cname, scol, pcol in cols:
            sv = row[scol]
            pv = row[pcol]
            if pd.isna(sv) and pd.isna(pv):
                continue
            if sv != pv:
                ok = False
                mismatches.append(f"SK_ID_CURR={int(row['SK_ID_CURR'])} {cname}: sql={sv} vs pandas={pv}")
        if ok:
            matched += 1
    return matched, len(merged), mismatches


def main() -> int:
    if not DB_PATH.is_file():
        print(f"Database not found: {DB_PATH}. Run python run_00_load.py first.")
        return 1
    if not RAW_INST_CSV.is_file():
        print(f"Raw CSV not found: {RAW_INST_CSV} (needed for independent pandas check).")
        return 1

    try:
        import duckdb
    except ImportError:
        print("duckdb is not installed in this Python environment.")
        return 1

    con = duckdb.connect(str(DB_PATH))

    # 1. Pre-build assumption check: each SK_ID_PREV maps to exactly 1 SK_ID_CURR.
    multi_app_prev = con.execute(
        """
        SELECT COUNT(*) FROM (
            SELECT SK_ID_PREV
            FROM installments_payments
            GROUP BY SK_ID_PREV
            HAVING COUNT(DISTINCT SK_ID_CURR) > 1
        )
        """
    ).fetchone()[0]

    # 2. Execute sql/02_applicant_base.sql (builds installments_collapsed + applicant_base).
    con.execute(SQL_FILE.read_text(encoding="utf-8"))

    # 3. Assertions (structural, key uniqueness, counts, flags).
    assertions: list[tuple[str, int, int, bool]] = [
        ("sk_id_prev_multi_applicant_cnt", 0, multi_app_prev, multi_app_prev == 0),
    ]

    collapsed_rows = con.execute("SELECT COUNT(*) FROM installments_collapsed").fetchone()[0]
    collapsed_dup_keys = con.execute(
        """
        SELECT COUNT(*) FROM (
            SELECT 1 FROM installments_collapsed
            GROUP BY SK_ID_PREV, NUM_INSTALMENT_NUMBER
            HAVING COUNT(*) > 1
        )
        """
    ).fetchone()[0]
    collapsed_mv_mismatch = con.execute(
        """
        SELECT COUNT(*) FROM installments_collapsed
        WHERE n_versions > 1 AND NOT has_any_null_row AND ABS(inst_amt - total_paid) >= 0.01
        """
    ).fetchone()[0]
    assertions.extend([
        ("installments_collapsed_rows", EXPECTED_COLLAPSED_ROWS, collapsed_rows, collapsed_rows == EXPECTED_COLLAPSED_ROWS),
        ("installments_collapsed_dup_keys", 0, collapsed_dup_keys, collapsed_dup_keys == 0),
        ("installments_collapsed_mv_mismatch_non_null", 19, collapsed_mv_mismatch, collapsed_mv_mismatch == 19),
    ])

    # Independent join-stage row-count checks
    step_checks = [
        (
            "join_1_application_train_plus_bureau_agg",
            """
            SELECT COUNT(*) FROM application_train a
            LEFT JOIN (SELECT SK_ID_CURR, COUNT(*) AS n FROM bureau GROUP BY 1) b
              ON a.SK_ID_CURR = b.SK_ID_CURR
            """,
        ),
        (
            "join_2_plus_prev_app_agg",
            """
            SELECT COUNT(*) FROM application_train a
            LEFT JOIN (SELECT SK_ID_CURR, COUNT(*) AS n FROM bureau GROUP BY 1) b
              ON a.SK_ID_CURR = b.SK_ID_CURR
            LEFT JOIN (SELECT SK_ID_CURR, COUNT(*) AS n FROM previous_application GROUP BY 1) p
              ON a.SK_ID_CURR = p.SK_ID_CURR
            """,
        ),
        (
            "join_3_plus_installments_collapsed_agg",
            """
            SELECT COUNT(*) FROM application_train a
            LEFT JOIN (SELECT SK_ID_CURR, COUNT(*) AS n FROM bureau GROUP BY 1) b
              ON a.SK_ID_CURR = b.SK_ID_CURR
            LEFT JOIN (SELECT SK_ID_CURR, COUNT(*) AS n FROM previous_application GROUP BY 1) p
              ON a.SK_ID_CURR = p.SK_ID_CURR
            LEFT JOIN (SELECT SK_ID_CURR, COUNT(*) AS n FROM installments_collapsed GROUP BY 1) i
              ON a.SK_ID_CURR = i.SK_ID_CURR
            """,
        ),
    ]
    for label, q in step_checks:
        obs = con.execute(q).fetchone()[0]
        assertions.append((label, BASELINE, obs, obs == BASELINE))

    final_rows = con.execute("SELECT COUNT(*) FROM applicant_base").fetchone()[0]
    distinct_keys = con.execute("SELECT COUNT(DISTINCT SK_ID_CURR) FROM applicant_base").fetchone()[0]
    total_defaults = con.execute("SELECT SUM(TARGET) FROM applicant_base").fetchone()[0]
    placeholder_cnt = con.execute(
        "SELECT COUNT(*) FROM applicant_base WHERE is_days_employed_placeholder"
    ).fetchone()[0]
    assertions.extend([
        ("applicant_base_rows", BASELINE, final_rows, final_rows == BASELINE),
        ("applicant_base_distinct_SK_ID_CURR", BASELINE, distinct_keys, distinct_keys == BASELINE),
        ("applicant_base_total_defaults", 24_825, int(total_defaults), int(total_defaults) == 24_825),
        ("days_employed_placeholder_cnt", 55_374, placeholder_cnt, placeholder_cnt == 55_374),
    ])

    # Bucket, band, and flag assertions
    bureau_df = con.execute(
        "SELECT bureau_status, COUNT(*) AS n, SUM(TARGET) AS defaults, "
        "ROUND(100.0 * AVG(TARGET), 4) AS default_rate_pct "
        "FROM applicant_base GROUP BY 1 ORDER BY 1"
    ).fetchdf()
    for _, row in bureau_df.iterrows():
        exp = EXPECTED_BUREAU[row["bureau_status"]]
        assertions.append((f"bureau:{row['bureau_status']}", exp, int(row["n"]), int(row["n"]) == exp))

    prev_df = con.execute(
        "SELECT prev_app_status, COUNT(*) AS n, SUM(TARGET) AS defaults, "
        "ROUND(100.0 * AVG(TARGET), 4) AS default_rate_pct, "
        "ROUND(100.0 * SUM(TARGET) / 24825.0, 2) AS pct_of_all_defaults "
        "FROM applicant_base GROUP BY 1 ORDER BY 1"
    ).fetchdf()
    for _, row in prev_df.iterrows():
        if row["prev_app_status"] in EXPECTED_PREV:
            exp = EXPECTED_PREV[row["prev_app_status"]]
            assertions.append((f"prev:{row['prev_app_status']}", exp, int(row["n"]), int(row["n"]) == exp))

    inst_df = con.execute(
        "SELECT inst_history_status, COUNT(*) AS n, SUM(TARGET) AS defaults, "
        "ROUND(100.0 * AVG(TARGET), 4) AS default_rate_pct "
        "FROM applicant_base GROUP BY 1 ORDER BY 1"
    ).fetchdf()
    for _, row in inst_df.iterrows():
        exp = EXPECTED_INST[row["inst_history_status"]]
        assertions.append((f"inst:{row['inst_history_status']}", exp, int(row["n"]), int(row["n"]) == exp))

    inc_df = con.execute(
        "SELECT income_band, COUNT(*) AS n, MIN(AMT_INCOME_TOTAL) AS min_inc, "
        "MAX(AMT_INCOME_TOTAL) AS max_inc "
        "FROM applicant_base GROUP BY 1 ORDER BY 1"
    ).fetchdf()
    for _, row in inc_df.iterrows():
        exp = EXPECTED_INCOME_BANDS[row["income_band"]]
        assertions.append((f"income:{row['income_band']}", exp, int(row["n"]), int(row["n"]) == exp))

    flag_null_cnt = con.execute(
        "SELECT COUNT(*) FROM applicant_base WHERE has_null_payment_flag = TRUE"
    ).fetchone()[0]
    flag_sp_cnt = con.execute(
        "SELECT COUNT(*) FROM applicant_base WHERE has_short_paid_flag = TRUE"
    ).fetchone()[0]
    assertions.extend([
        ("flag:has_null_payment", 1_075, flag_null_cnt, flag_null_cnt == 1_075),
        ("flag:has_short_paid", 2_488, flag_sp_cnt, flag_sp_cnt == 2_488),
    ])

    # 4. Non-circular raw-CSV pandas verification on 200 stratified train applicants
    #    (50 multi-version, 40 short-paid, 30 NULL-payment, 20 zero-amt, 60 random).
    sample_ids = [
        r[0]
        for r in con.execute(
            """
            WITH mv AS (
                SELECT DISTINCT SK_ID_CURR FROM installments_collapsed c
                WHERE c.n_versions > 1
                  AND EXISTS (SELECT 1 FROM application_train a WHERE a.SK_ID_CURR = c.SK_ID_CURR)
                ORDER BY hash(SK_ID_CURR + 42) LIMIT 50
            ),
            sp AS (
                SELECT SK_ID_CURR FROM applicant_base
                WHERE has_short_paid_flag = TRUE
                ORDER BY hash(SK_ID_CURR + 42) LIMIT 40
            ),
            np AS (
                SELECT SK_ID_CURR FROM applicant_base
                WHERE has_null_payment_flag = TRUE
                ORDER BY hash(SK_ID_CURR + 42) LIMIT 30
            ),
            za AS (
                SELECT SK_ID_CURR FROM applicant_base
                WHERE inst_zero_amt_cnt > 0
                ORDER BY hash(SK_ID_CURR + 42) LIMIT 20
            ),
            rnd AS (
                SELECT SK_ID_CURR FROM applicant_base
                WHERE inst_history_status = 'has_installment_history'
                ORDER BY hash(SK_ID_CURR + 42) LIMIT 90
            ),
            unioned AS (
                SELECT SK_ID_CURR FROM mv
                UNION SELECT SK_ID_CURR FROM sp
                UNION SELECT SK_ID_CURR FROM np
                UNION SELECT SK_ID_CURR FROM za
                UNION SELECT SK_ID_CURR FROM rnd
            )
            SELECT SK_ID_CURR FROM unioned ORDER BY SK_ID_CURR LIMIT 200
            """
        ).fetchall()
    ]
    pd_matched, pd_total, pd_mismatches = pandas_raw_csv_crosscheck(con, sample_ids)
    assertions.append((
        "pandas_raw_csv_200_applicant_check",
        pd_total,
        pd_matched,
        pd_matched == pd_total and pd_total == 200,
    ))

    # 5. Check A: ORGANIZATION_TYPE = 'XNA' vs DAYS_EMPLOYED = 365243
    xna_df = con.execute(
        """
        SELECT (ORGANIZATION_TYPE = 'XNA') AS is_org_xna,
               is_days_employed_placeholder,
               COUNT(*) AS n_applicants
        FROM applicant_base
        GROUP BY 1, 2 ORDER BY 1, 2
        """
    ).fetchdf()
    xna_exact = (
        len(xna_df) == 2
        and int(xna_df.loc[(xna_df["is_org_xna"]) & (xna_df["is_days_employed_placeholder"]), "n_applicants"].iloc[0]) == 55_374
    )
    assertions.append(("check_XNA_exact_overlap_365243", 55_374, 55_374 if xna_exact else -1, xna_exact))

    # 6. Check B: inst_history_status x NAME_CONTRACT_TYPE + exact mix decomposition
    contract_inst_df = con.execute(
        """
        SELECT
            NAME_CONTRACT_TYPE,
            inst_history_status,
            COUNT(*) AS n_applicants,
            ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (PARTITION BY NAME_CONTRACT_TYPE), 2) AS pct_of_contract,
            SUM(TARGET) AS n_defaults,
            ROUND(100.0 * AVG(TARGET), 4) AS default_rate_pct
        FROM applicant_base
        GROUP BY 1, 2
        ORDER BY 1, 2
        """
    ).fetchdf()
    # Direct standardization: compare pooled gap vs weighted within-type gap
    # using overall contract-type shares as fixed weights.
    pooled_has = con.execute(
        "SELECT AVG(TARGET) FROM applicant_base WHERE inst_history_status = 'has_installment_history'"
    ).fetchone()[0]
    pooled_no = con.execute(
        "SELECT AVG(TARGET) FROM applicant_base WHERE inst_history_status = 'no_installment_history'"
    ).fetchone()[0]
    pooled_gap_pp = 100.0 * (pooled_has - pooled_no)
    tot_n = con.execute("SELECT COUNT(*) FROM applicant_base").fetchone()[0]
    std_has = 0.0
    std_no = 0.0
    for ctype in ["Cash loans", "Revolving loans"]:
        sub = contract_inst_df[contract_inst_df["NAME_CONTRACT_TYPE"] == ctype]
        w = sub["n_applicants"].sum() / tot_n
        r_has = sub.loc[sub["inst_history_status"] == "has_installment_history", "default_rate_pct"].iloc[0]
        r_no = sub.loc[sub["inst_history_status"] == "no_installment_history", "default_rate_pct"].iloc[0]
        std_has += w * r_has
        std_no += w * r_no
    std_gap_pp = std_has - std_no
    mix_explained_pp = pooled_gap_pp - std_gap_pp
    mix_explained_pct = 100.0 * mix_explained_pp / pooled_gap_pp

    # 7. Check C: Previous refusals controlled for prev_app_cnt & refusal share
    prev_vol_df = con.execute(
        """
        SELECT
            CASE
                WHEN prev_app_cnt IS NULL THEN '0_no_prev_app'
                WHEN prev_app_cnt = 1 THEN '1_app'
                WHEN prev_app_cnt BETWEEN 2 AND 3 THEN '2-3_apps'
                WHEN prev_app_cnt BETWEEN 4 AND 6 THEN '4-6_apps'
                ELSE '7+_apps'
            END AS prev_cnt_band,
            prev_app_status,
            COUNT(*) AS n_applicants,
            SUM(TARGET) AS n_defaults,
            ROUND(100.0 * AVG(TARGET), 4) AS default_rate_pct
        FROM applicant_base
        GROUP BY 1, 2
        ORDER BY 1, 2
        """
    ).fetchdf()

    prev_share_df = con.execute(
        """
        SELECT
            CASE
                WHEN prev_app_cnt IS NULL THEN '0_no_prev_app'
                WHEN prev_refused_cnt = 0 THEN '1_0pct_refused'
                WHEN 1.0 * prev_refused_cnt / prev_app_cnt <= 0.25 THEN '2_gt0_to_25pct'
                WHEN 1.0 * prev_refused_cnt / prev_app_cnt <= 0.50 THEN '3_gt25_to_50pct'
                WHEN 1.0 * prev_refused_cnt / prev_app_cnt <  1.00 THEN '4_gt50_to_lt100pct'
                ELSE '5_100pct_refused'
            END AS refusal_share_band,
            COUNT(*) AS n_applicants,
            SUM(TARGET) AS n_defaults,
            ROUND(100.0 * AVG(TARGET), 4) AS default_rate_pct,
            ROUND(100.0 * SUM(TARGET) / 24825.0, 2) AS pct_of_all_defaults
        FROM applicant_base
        GROUP BY 1
        ORDER BY 1
        """
    ).fetchdf()

    # 8. Check E: Exploratory combined 3 red flags (history-aware + pooled)
    rf_status_df = con.execute(
        """
        SELECT
            red_flag_status,
            COUNT(*) AS n_applicants,
            ROUND(100.0 * COUNT(*) / 307511.0, 2) AS pct_of_train,
            SUM(TARGET) AS n_defaults,
            ROUND(100.0 * AVG(TARGET), 4) AS default_rate_pct,
            ROUND(100.0 * SUM(TARGET) / 24825.0, 2) AS pct_of_all_defaults
        FROM applicant_base
        GROUP BY 1
        ORDER BY 1
        """
    ).fetchdf()
    assertions.append((
        "red_flag_status_sum",
        BASELINE,
        int(rf_status_df["n_applicants"].sum()),
        int(rf_status_df["n_applicants"].sum()) == BASELINE,
    ))

    rf_incomplete_df = con.execute(
        """
        SELECT
            bureau_status = 'no_bureau_file' AS missing_bureau,
            inst_history_status = 'no_installment_history' AS missing_inst,
            COUNT(*) AS n_applicants,
            SUM(TARGET) AS n_defaults,
            ROUND(100.0 * AVG(TARGET), 4) AS default_rate_pct
        FROM applicant_base
        WHERE red_flag_status = 'incomplete_history_no_flag'
        GROUP BY 1, 2
        ORDER BY 1, 2
        """
    ).fetchdf()

    rf_union_df = con.execute(
        """
        SELECT
            has_any_red_flag,
            COUNT(*) AS n_applicants,
            ROUND(100.0 * COUNT(*) / 307511.0, 2) AS pct_of_train,
            SUM(TARGET) AS n_defaults,
            ROUND(100.0 * AVG(TARGET), 4) AS default_rate_pct,
            ROUND(100.0 * SUM(TARGET) / 24825.0, 2) AS pct_of_all_defaults
        FROM applicant_base
        GROUP BY 1
        ORDER BY 1 DESC
        """
    ).fetchdf()

    rf_cnt_df = con.execute(
        """
        SELECT
            red_flag_cnt,
            COUNT(*) AS n_applicants,
            SUM(TARGET) AS n_defaults,
            ROUND(100.0 * AVG(TARGET), 4) AS default_rate_pct,
            ROUND(100.0 * SUM(TARGET) / 24825.0, 2) AS pct_of_all_defaults
        FROM applicant_base
        GROUP BY 1
        ORDER BY 1
        """
    ).fetchdf()

    rf_venn_df = con.execute(
        """
        SELECT
            COALESCE(bureau_curr_overdue_cnt > 0, FALSE) AS f_bureau_curr_od,
            COALESCE(inst_short_paid_cnt > 0, FALSE) AS f_short_paid,
            COALESCE(inst_no_payment_cnt > 0, FALSE) AS f_null_pay,
            COUNT(*) AS n_applicants,
            SUM(TARGET) AS n_defaults,
            ROUND(100.0 * AVG(TARGET), 4) AS default_rate_pct
        FROM applicant_base
        GROUP BY 1, 2, 3
        ORDER BY 1, 2, 3
        """
    ).fetchdf()

    # 9. Split-half robustness check for exploratory refusal_share bands
    #    (two deterministic random halves of application_train)
    refusal_half_df = con.execute(
        """
        WITH banded AS (
            SELECT
                MOD(ABS(hash(SK_ID_CURR + 99)), 2) AS half_id,
                CASE
                    WHEN prev_app_cnt IS NULL THEN '0_no_prev_app'
                    WHEN prev_refused_cnt = 0 THEN '1_0pct_refused'
                    WHEN 1.0 * prev_refused_cnt / prev_app_cnt <= 0.25 THEN '2_gt0_to_25pct'
                    WHEN 1.0 * prev_refused_cnt / prev_app_cnt <= 0.50 THEN '3_gt25_to_50pct'
                    WHEN 1.0 * prev_refused_cnt / prev_app_cnt <  1.00 THEN '4_gt50_to_lt100pct'
                    ELSE '5_100pct_refused'
                END AS refusal_share_band,
                TARGET
            FROM applicant_base
        )
        SELECT
            refusal_share_band,
            COUNT(*) FILTER (WHERE half_id = 0) AS n_half_a,
            ROUND(100.0 * AVG(TARGET) FILTER (WHERE half_id = 0), 4) AS rate_half_a_pct,
            COUNT(*) FILTER (WHERE half_id = 1) AS n_half_b,
            ROUND(100.0 * AVG(TARGET) FILTER (WHERE half_id = 1), 4) AS rate_half_b_pct,
            ROUND(100.0 * AVG(TARGET) FILTER (WHERE half_id = 0)
                  - 100.0 * AVG(TARGET) FILTER (WHERE half_id = 1), 4) AS diff_pp
        FROM banded
        GROUP BY 1
        ORDER BY 1
        """
    ).fetchdf()

    # 10. Sensitivity check: refusal share denominator = approved + refused only
    #     (excludes Canceled & Unused offer)
    refusal_decided_df = con.execute(
        """
        SELECT
            CASE
                WHEN prev_app_cnt IS NULL THEN '0_no_prev_app'
                WHEN (prev_approved_cnt + prev_refused_cnt) = 0 THEN '0b_prev_only_canceled_or_unused'
                WHEN prev_refused_cnt = 0 THEN '1_0pct_refused'
                WHEN 1.0 * prev_refused_cnt / (prev_approved_cnt + prev_refused_cnt) <= 0.25 THEN '2_gt0_to_25pct'
                WHEN 1.0 * prev_refused_cnt / (prev_approved_cnt + prev_refused_cnt) <= 0.50 THEN '3_gt25_to_50pct'
                WHEN 1.0 * prev_refused_cnt / (prev_approved_cnt + prev_refused_cnt) <  1.00 THEN '4_gt50_to_lt100pct'
                ELSE '5_100pct_refused'
            END AS refusal_share_decided_band,
            COUNT(*) AS n_applicants,
            SUM(TARGET) AS n_defaults,
            ROUND(100.0 * AVG(TARGET), 4) AS default_rate_pct
        FROM applicant_base
        GROUP BY 1
        ORDER BY 1
        """
    ).fetchdf()

    # 11. User-requested cross-tab: prev_app_status x inst_history_status
    prev_inst_df = con.execute(
        """
        SELECT
            prev_app_status,
            inst_history_status,
            COUNT(*) AS n,
            SUM(TARGET) AS n_defaults,
            ROUND(100.0 * SUM(TARGET) / COUNT(*), 2) AS default_rate_pct
        FROM applicant_base
        GROUP BY 1, 2
        ORDER BY 1, 2
        """
    ).fetchdf()

    con.close()

    # Print full report
    print("=== ASSERTIONS (installments_collapsed + applicant_base) ===")
    for name, exp, obs, ok in assertions:
        print(f"  [{'PASS' if ok else 'FAIL'}] {name:<44} expected={exp:>10,}  observed={obs:>10,}")
    if pd_mismatches:
        print("\nPANDAS MISMATCHES (first 10):")
        for m in pd_mismatches[:10]:
            print("  " + m)

    print("\n=== Previous Application Status (share of all defaults) ===\n" + prev_df.to_string(index=False))
    print("\n=== Check C1: Previous refusals by prev_app_cnt band ===\n" + prev_vol_df.to_string(index=False))
    print("\n=== Check C2: Default rate by refusal_share band (EXPLORATORY) ===\n" + prev_share_df.to_string(index=False))
    print("\n=== Check C3: Split-half robustness of refusal_share bands ===\n" + refusal_half_df.to_string(index=False))
    print("\n=== Check C4: Sensitivity — refusal_share / (approved + refused) ===\n" + refusal_decided_df.to_string(index=False))
    print("\n=== Check B: inst_history_status x NAME_CONTRACT_TYPE ===\n" + contract_inst_df.to_string(index=False))
    print(
        f"\nMix decomposition (standardized by overall contract shares): "
        f"pooled_gap={pooled_gap_pp:.4f} pp | standardized_within_gap={std_gap_pp:.4f} pp | "
        f"mix_explained={mix_explained_pp:.4f} pp ({mix_explained_pct:.2f}% of gap)"
    )
    print("\n=== User query: prev_app_status x inst_history_status ===\n" + prev_inst_df.to_string(index=False))
    print("\n=== Check E0: History-aware red_flag_status (EXPLORATORY) ===\n" + rf_status_df.to_string(index=False))
    print("\n=== Check E0b: Breakdown of incomplete_history_no_flag ===\n" + rf_incomplete_df.to_string(index=False))
    print("\n=== Check E1: Combined 3 red flags (pooled union) ===\n" + rf_union_df.to_string(index=False))
    print("\n=== Check E2: By count of red flags ===\n" + rf_cnt_df.to_string(index=False))
    print("\n=== Check E3: 3-flag overlap breakdown ===\n" + rf_venn_df.to_string(index=False))

    all_ok = all(ok for _, _, _, ok in assertions)

    # Append to logs/reconciliation_log.md
    stamp = datetime.now().strftime("%Y-%m-%d %H:%M")
    log_lines = [
        "",
        f"## Day 2, Step 2.1 (v2, materialized + non-circular pandas check) — `sql/02_applicant_base.sql` ({stamp})",
        "",
        "| assertion | expected | observed | status |",
        "|---|---:|---:|---|",
    ]
    for name, exp, obs, ok in assertions:
        log_lines.append(f"| {name} | {exp} | {obs} | {'PASS' if ok else 'FAIL'} |")
    log_lines.extend([
        "",
        f"**Overall:** {'ALL ASSERTIONS PASSED.' if all_ok else 'ONE OR MORE ASSERTIONS FAILED.'}",
        f"**Independent raw-CSV pandas cross-check:** {pd_matched}/{pd_total} stratified train applicants matched exactly across all 5 collapsed installment counts (`inst_cnt`, `no_payment_cnt`, `any_null_cnt`, `zero_amt_cnt`, `short_paid_cnt`).",
        f"**Contract-mix decomposition (Check B):** pooled gap = `{pooled_gap_pp:.4f} pp`, standardized within-type gap = `{std_gap_pp:.4f} pp`, explained by contract mix = `{mix_explained_pp:.4f} pp` (`{mix_explained_pct:.2f}%` of gap).",
        "",
        "**Check E1 (combined 3 red flags: currently overdue OR short-paid OR all-NULL payment):**",
        "",
        "| has_any_red_flag | n_applicants | pct_of_train | n_defaults | default_rate_pct | pct_of_all_defaults |",
        "|---|---:|---:|---:|---:|---:|",
    ])
    for _, r in rf_union_df.iterrows():
        log_lines.append(
            f"| {r['has_any_red_flag']} | {int(r['n_applicants'])} | {r['pct_of_train']:.2f}% | "
            f"{int(r['n_defaults'])} | {r['default_rate_pct']:.4f}% | {r['pct_of_all_defaults']:.2f}% |"
        )
    log_lines.append("")
    with LOG_FILE.open("a", encoding="utf-8") as f:
        f.write("\n".join(log_lines) + "\n")

    print(f"\nResults appended to {LOG_FILE.relative_to(ROOT)}")
    if not all_ok:
        print("ERROR: One or more assertions FAILED.")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
