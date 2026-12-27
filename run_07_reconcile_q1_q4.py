"""Independent raw-CSV pandas reconciliation for Q1-Q4 headline numbers and
applicant-level installments_agg verification.

Recomputes EVERY headline table for Q1-Q4 DIRECTLY from data/*.csv in pure
pandas (zero DuckDB reads anywhere in the computation section) and compares
every cell against DuckDB:

  Part A — Q1-Q3 headline tables (10 tables, 35 cells vs. applicant_base)
  Part B — Per-applicant 05_installments_agg.sql verification across 200
           stratified train applicants (20 columns: all 4 measures, recent-12
           window + deterministic tie-break, incl. & excl. short-paid, and
           bucket labels vs. DuckDB installments_agg)
  Part C — Full-population Q4 headline tables (307,511 applicants):
             * Q4.1  worst_dpd_bucket_incl_sp (6 cells)
             * Q4.5  8-measure delinquency comparison (8 rows)
             * Q4.10 dpd > 0 vs. exploratory dpd > 5 grace period (8 cells)
             * Q4.12 refusal_group x late_group overlap (12 cells)

Usage: python run_07_reconcile_q1_q4.py
"""

import sys
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parent
DATA = ROOT / "data"
DB_PATH = ROOT / "home_credit.duckdb"
LOG_FILE = ROOT / "logs" / "reconciliation_log.md"


def bucket_from_max_dpd(max_dpd, has_history, n_elig):
    """Map max_dpd to the locked worst_dpd_bucket labels (vectorized)."""
    import numpy as np

    return np.select(
        [
            ~has_history,
            n_elig == 0,
            max_dpd <= 0,
            max_dpd <= 30,
            max_dpd <= 59,
        ],
        ["no_history", "no_eligible_installments", "on_time", "1-30", "31-59"],
        default="60+",
    )


def collapse_installments_pandas(inst_raw):
    """Vectorized pure-pandas two-step version-aware collapse on train rows
    of data/installments_payments.csv -> 1 row per (SK_ID_PREV, NUM_INSTALMENT_NUMBER)."""
    import numpy as np
    import pandas as pd

    inst_raw["_is_null"] = (
        inst_raw["DAYS_ENTRY_PAYMENT"].isna() | inst_raw["AMT_PAYMENT"].isna()
    )

    # Step 1: collapse split payments WITHIN each NUM_INSTALMENT_VERSION.
    # min_count=1 ensures all-NaN AMT_PAYMENT groups stay NaN (never 0.0).
    by_ver = (
        inst_raw.groupby(
            ["SK_ID_PREV", "NUM_INSTALMENT_NUMBER", "NUM_INSTALMENT_VERSION"],
            as_index=False,
        )
        .agg(
            SK_ID_CURR=("SK_ID_CURR", "first"),
            v_due_date=("DAYS_INSTALMENT", "min"),
            v_last_pay_date=("DAYS_ENTRY_PAYMENT", "max"),
            v_inst_amt=("AMT_INSTALMENT", "max"),
            v_total_paid=("AMT_PAYMENT", "sum"),
            v_paid_nn=("AMT_PAYMENT", "count"),
            v_null_rows=("_is_null", "sum"),
        )
    )
    by_ver.loc[by_ver["v_paid_nn"] == 0, "v_total_paid"] = np.nan

    # Tag single-version vs. multi-version keys (vectorized — fast on ~12M rows)
    ver_cnt = (
        by_ver.groupby(["SK_ID_PREV", "NUM_INSTALMENT_NUMBER"])["NUM_INSTALMENT_VERSION"]
        .transform("size")
    )
    s1 = by_ver.loc[ver_cnt == 1, [
        "SK_ID_PREV", "NUM_INSTALMENT_NUMBER", "SK_ID_CURR",
        "v_due_date", "v_last_pay_date", "v_inst_amt", "v_total_paid", "v_null_rows",
    ]].copy()
    s1.rename(
        columns={
            "v_due_date": "due_date",
            "v_last_pay_date": "completion_date",
            "v_inst_amt": "inst_amt",
            "v_total_paid": "total_paid",
            "v_null_rows": "n_null_rows",
        },
        inplace=True,
    )
    s1["n_versions"] = 1
    s1["n_non_null_versions"] = (s1["total_paid"].notna()).astype("int64")

    # Multi-version keys (~89k rows for train — fully vectorized aggregation!)
    mv = by_ver.loc[ver_cnt > 1].copy()
    mv["_is_nn_ver"] = mv["v_total_paid"].notna().astype("int64")
    mv_agg = (
        mv.groupby(["SK_ID_PREV", "NUM_INSTALMENT_NUMBER"], as_index=False)
        .agg(
            SK_ID_CURR=("SK_ID_CURR", "first"),
            n_versions=("NUM_INSTALMENT_VERSION", "size"),
            due_date=("v_due_date", "min"),
            completion_date=("v_last_pay_date", "max"),
            min_pay_date=("v_last_pay_date", "min"),
            inst_amt=("v_inst_amt", "sum"),
            sum_paid=("v_total_paid", "sum"),
            max_paid=("v_total_paid", "max"),
            min_paid=("v_total_paid", "min"),
            n_null_rows=("v_null_rows", "sum"),
            n_non_null_versions=("_is_nn_ver", "sum"),
        )
    )
    dedup = (
        (mv_agg["n_versions"] > 1)
        & (mv_agg["n_non_null_versions"] > 1)
        & ((mv_agg["max_paid"] - mv_agg["min_paid"]) < 0.01)
        & (mv_agg["completion_date"] == mv_agg["min_pay_date"])
    )
    mv_agg["total_paid"] = np.where(
        mv_agg["n_non_null_versions"] == 0,
        np.nan,
        np.where(dedup, mv_agg["max_paid"], mv_agg["sum_paid"]),
    )
    mv_out = mv_agg[[
        "SK_ID_PREV", "NUM_INSTALMENT_NUMBER", "SK_ID_CURR",
        "due_date", "completion_date", "inst_amt", "total_paid",
        "n_null_rows", "n_versions", "n_non_null_versions",
    ]]

    collapsed = pd.concat([s1, mv_out], ignore_index=True)
    collapsed["has_any_null_row"] = collapsed["n_null_rows"] > 0
    collapsed["is_all_null_no_payment"] = collapsed["n_non_null_versions"] == 0
    collapsed["is_zero_amt_inst"] = collapsed["inst_amt"] == 0.0
    collapsed["is_short_paid"] = (
        (~collapsed["has_any_null_row"])
        & (collapsed["inst_amt"] > 0.0)
        & (collapsed["total_paid"] < collapsed["inst_amt"] - 0.01)
    )
    collapsed["dpd"] = collapsed["completion_date"] - collapsed["due_date"]
    return collapsed


def compute_inst_features_pandas(elig_df, suffix: str):
    """Aggregate eligible collapsed installments to 1 row per SK_ID_CURR,
    including full history AND last-12 window with exact deterministic tie-break
    (due_date DESC, SK_ID_PREV DESC, NUM_INSTALMENT_NUMBER DESC)."""
    import pandas as pd

    ranked = elig_df.sort_values(
        ["SK_ID_CURR", "due_date", "SK_ID_PREV", "NUM_INSTALMENT_NUMBER"],
        ascending=[True, False, False, False],
        kind="mergesort",
    ).copy()
    ranked["_rn"] = ranked.groupby("SK_ID_CURR").cumcount() + 1
    ranked["_is_late"] = (ranked["dpd"] > 0).astype("int64")
    ranked["_is_60"] = (ranked["dpd"] >= 60).astype("int64")

    full = (
        ranked.groupby("SK_ID_CURR", as_index=False)
        .agg(
            n_elig=("dpd", "size"),
            max_dpd=("dpd", "max"),
            cnt_dpd60=("_is_60", "sum"),
            cnt_late=("_is_late", "sum"),
        )
    )
    full["share_late"] = full["cnt_late"] / full["n_elig"]

    r12 = (
        ranked.loc[ranked["_rn"] <= 12]
        .groupby("SK_ID_CURR", as_index=False)
        .agg(
            n_recent12=("dpd", "size"),
            r12_max_dpd=("dpd", "max"),
            r12_cnt_dpd60=("_is_60", "sum"),
            r12_cnt_late=("_is_late", "sum"),
        )
    )
    r12["r12_share_late"] = r12["r12_cnt_late"] / r12["n_recent12"]

    out = full.merge(r12, on="SK_ID_CURR", how="left")
    rename_map = {c: f"{c}_{suffix}" for c in out.columns if c != "SK_ID_CURR"}
    return out.rename(columns=rename_map)


def main() -> int:
    try:
        import duckdb
        import numpy as np
        import pandas as pd
    except ImportError as exc:
        print(f"Missing dependency: {exc}")
        return 1

    # =========================================================================
    # SECTION 1: PURE PANDAS COMPUTATION FROM RAW CSVs (ZERO DUCKDB READS!)
    # =========================================================================
    app = pd.read_csv(
        DATA / "application_train.csv",
        usecols=[
            "SK_ID_CURR", "TARGET", "NAME_CONTRACT_TYPE",
            "AMT_INCOME_TOTAL", "DAYS_BIRTH", "DAYS_EMPLOYED",
        ],
    )
    bur = pd.read_csv(
        DATA / "bureau.csv",
        usecols=[
            "SK_ID_CURR", "CREDIT_DAY_OVERDUE",
            "AMT_CREDIT_SUM_OVERDUE", "AMT_CREDIT_MAX_OVERDUE",
        ],
    )
    prv = pd.read_csv(
        DATA / "previous_application.csv",
        usecols=["SK_ID_CURR", "NAME_CONTRACT_STATUS"],
    )

    train_set = set(app["SK_ID_CURR"].values)
    inst_chunks = []
    usecols_i = [
        "SK_ID_PREV", "SK_ID_CURR", "NUM_INSTALMENT_VERSION",
        "NUM_INSTALMENT_NUMBER", "DAYS_INSTALMENT", "DAYS_ENTRY_PAYMENT",
        "AMT_INSTALMENT", "AMT_PAYMENT",
    ]
    for ch in pd.read_csv(DATA / "installments_payments.csv", usecols=usecols_i, chunksize=500_000):
        hit = ch[ch["SK_ID_CURR"].isin(train_set)]
        if not hit.empty:
            inst_chunks.append(hit)
    inst_raw = pd.concat(inst_chunks, ignore_index=True)

    # Full train-population two-step version-aware collapse in pure pandas
    collapsed = collapse_installments_pandas(inst_raw)
    del inst_raw  # free memory immediately

    inst_ids = set(collapsed["SK_ID_CURR"].unique())
    sp_apps = set(collapsed.loc[collapsed["is_short_paid"], "SK_ID_CURR"].unique())
    all_null_apps = set(collapsed.loc[collapsed["is_all_null_no_payment"], "SK_ID_CURR"].unique())
    mv_apps = set(collapsed.loc[collapsed["n_versions"] > 1, "SK_ID_CURR"].unique())
    za_apps = set(collapsed.loc[collapsed["is_zero_amt_inst"], "SK_ID_CURR"].unique())

    # Full applicant-level Q4 features (primary incl. short-paid + sens excl. short-paid)
    elig_incl = collapsed.loc[
        (~collapsed["has_any_null_row"]) & (~collapsed["is_zero_amt_inst"]),
        ["SK_ID_CURR", "SK_ID_PREV", "NUM_INSTALMENT_NUMBER", "due_date", "dpd", "is_short_paid"],
    ]
    elig_excl = elig_incl.loc[~elig_incl["is_short_paid"]]

    pd_incl = compute_inst_features_pandas(elig_incl, "incl_sp")
    pd_excl = compute_inst_features_pandas(elig_excl, "excl_sp")

    # Exploratory 5-day grace share_late (Q4.10)
    grace_pd = (
        elig_incl.assign(_l0=(elig_incl["dpd"] > 0).astype("int64"), _l5=(elig_incl["dpd"] > 5).astype("int64"))
        .groupby("SK_ID_CURR", as_index=False)
        .agg(n_g=("dpd", "size"), c0=("_l0", "sum"), c5=("_l5", "sum"))
    )
    grace_pd["sl0"] = grace_pd["c0"] / grace_pd["n_g"]
    grace_pd["sl5"] = grace_pd["c5"] / grace_pd["n_g"]

    # Build pure-pandas Q1-Q4 master applicant DataFrame
    app["age_years"] = -app["DAYS_BIRTH"] / 365.25
    app["age_band"] = np.select(
        [app["age_years"] < 30, app["age_years"] < 40, app["age_years"] < 50, app["age_years"] < 60],
        ["20-29", "30-39", "40-49", "50-59"],
        default="60+",
    )
    p20, p40, p60, p80 = app["AMT_INCOME_TOTAL"].quantile([0.20, 0.40, 0.60, 0.80]).values
    app["income_band"] = np.select(
        [
            app["AMT_INCOME_TOTAL"] <= p20,
            app["AMT_INCOME_TOTAL"] <= p40,
            app["AMT_INCOME_TOTAL"] <= p60,
            app["AMT_INCOME_TOTAL"] <= p80,
        ],
        ["B1_le_99k", "B2_99k_135k", "B3_135k_162k", "B4_162k_225k"],
        default="B5_gt_225k",
    )
    app["is_days_employed_placeholder"] = app["DAYS_EMPLOYED"] == 365243

    bur_agg = bur.groupby("SK_ID_CURR", as_index=False).agg(
        bureau_record_cnt=("CREDIT_DAY_OVERDUE", "size"),
        bureau_curr_od=("CREDIT_DAY_OVERDUE", lambda s: (s > 0).sum()),
        bureau_amt_od=("AMT_CREDIT_SUM_OVERDUE", lambda s: (s > 0).sum()),
        bureau_max_pos=("AMT_CREDIT_MAX_OVERDUE", lambda s: (s > 0).sum()),
        bureau_max_nn=("AMT_CREDIT_MAX_OVERDUE", "count"),
    )
    df = app.merge(bur_agg, on="SK_ID_CURR", how="left")
    df["bureau_status"] = np.where(
        df["bureau_record_cnt"].isna(),
        "no_bureau_file",
        np.where(df["bureau_curr_od"] > 0, "file_currently_overdue", "file_not_currently_overdue"),
    )
    df["sens2_bucket"] = np.select(
        [
            df["bureau_record_cnt"].isna(),
            df["bureau_max_pos"] > 0,
            df["bureau_max_nn"] == 0,
            df["bureau_max_nn"] < df["bureau_record_cnt"],
        ],
        [
            "1_no_bureau_file",
            "2_file_ever_max_overdue_gt0",
            "3_file_all_null_unknown",
            "4_file_partial_null_no_positive",
        ],
        default="5_file_all_records_verified_zero",
    )

    prv_agg = prv.groupby("SK_ID_CURR", as_index=False).agg(
        prev_app_cnt=("NAME_CONTRACT_STATUS", "size"),
        prev_refused_cnt=("NAME_CONTRACT_STATUS", lambda s: (s == "Refused").sum()),
    )
    df = df.merge(prv_agg, on="SK_ID_CURR", how="left")
    df["prev_app_status"] = np.where(
        df["prev_app_cnt"].isna(),
        "no_previous_application",
        np.where(df["prev_refused_cnt"] > 0, "has_prev_any_refusal", "has_prev_no_refusal"),
    )
    rshare = df["prev_refused_cnt"] / df["prev_app_cnt"]
    df["refusal_share_band"] = np.select(
        [
            df["prev_app_cnt"].isna(),
            df["prev_refused_cnt"] == 0,
            rshare <= 0.25,
            rshare <= 0.50,
            rshare < 1.00,
        ],
        [
            "0_no_prev_app", "1_0pct_refused", "2_gt0_to_25pct",
            "3_gt25_to_50pct", "4_gt50_to_lt100pct",
        ],
        default="5_100pct_refused_small_unreliable",
    )

    df["has_inst"] = df["SK_ID_CURR"].isin(inst_ids)
    df["has_bur"] = df["bureau_record_cnt"].notna()
    df["f_od"] = df["bureau_curr_od"].fillna(0) > 0
    df["f_sp"] = df["SK_ID_CURR"].isin(sp_apps)
    df["f_np"] = df["SK_ID_CURR"].isin(all_null_apps)
    df["red_flag_status"] = np.where(
        df["f_od"] | df["f_sp"] | df["f_np"],
        "any_red_flag",
        np.where(df["has_bur"] & df["has_inst"], "complete_history_no_flag", "incomplete_history_no_flag"),
    )

    # Merge pandas Q4 features onto master df
    df = df.merge(pd_incl, on="SK_ID_CURR", how="left").merge(pd_excl, on="SK_ID_CURR", how="left")
    df["worst_dpd_bucket_incl_sp"] = bucket_from_max_dpd(
        df["max_dpd_incl_sp"], df["has_inst"], df["n_elig_incl_sp"].fillna(0)
    )
    df["r12_worst_dpd_bucket_incl_sp"] = bucket_from_max_dpd(
        df["r12_max_dpd_incl_sp"], df["has_inst"], df["n_elig_incl_sp"].fillna(0)
    )
    df["worst_dpd_bucket_excl_sp"] = bucket_from_max_dpd(
        df["max_dpd_excl_sp"], df["has_inst"], df["n_elig_excl_sp"].fillna(0)
    )

    # Build pure-pandas stratified 200-applicant sample for Part B (NO DuckDB!)
    rng = np.random.default_rng(42)
    def _pick(pool_set, k):
        arr = np.array(sorted(pool_set), dtype=np.int64)
        return list(rng.choice(arr, size=min(k, len(arr)), replace=False))

    sample_200 = sorted(
        set(
            _pick(mv_apps, 50)
            + _pick(sp_apps, 40)
            + _pick(all_null_apps, 30)
            + _pick(za_apps, 20)
            + _pick(inst_ids, 90)
        )
    )[:200]

    # Build pure-pandas Q4.10 grace table
    gp = df[["SK_ID_CURR", "TARGET"]].merge(grace_pd, on="SK_ID_CURR", how="inner")
    gp["b0"] = np.select(
        [gp["sl0"] == 0, gp["sl0"] <= 0.10, gp["sl0"] <= 0.25],
        ["1_0pct_late", "2_gt0_to_10pct", "3_gt10_to_25pct"],
        default="4_gt25pct_late",
    )
    gp["b5"] = np.select(
        [gp["sl5"] == 0, gp["sl5"] <= 0.10, gp["sl5"] <= 0.25],
        ["1_0pct_late", "2_gt0_to_10pct", "3_gt10_to_25pct"],
        default="4_gt25pct_late",
    )
    q410_pd = pd.concat([
        gp.groupby("b0", as_index=False).agg(pd_n=("TARGET", "size"), pd_d=("TARGET", "sum")).assign(k=lambda x: "dpd0|" + x["b0"])[["k", "pd_n", "pd_d"]],
        gp.groupby("b5", as_index=False).agg(pd_n=("TARGET", "size"), pd_d=("TARGET", "sum")).assign(k=lambda x: "dpd5|" + x["b5"])[["k", "pd_n", "pd_d"]],
    ], ignore_index=True)

    # Build pure-pandas Q4.12 overlap table
    df["refusal_group"] = np.select(
        [
            df["prev_app_cnt"].isna(),
            df["prev_refused_cnt"] == 0,
            (df["prev_refused_cnt"] < df["prev_app_cnt"]) & (df["prev_refused_cnt"] / df["prev_app_cnt"] > 0.25),
        ],
        ["0_no_prev", "1_none_refused", "3_gt25_lt100"],
        default="2_other",
    )
    df["late_group"] = np.select(
        [df["share_late_incl_sp"].isna(), df["share_late_incl_sp"] > 0.25],
        ["no_eligible", "late_gt25"],
        default="not_late_gt25",
    )
    q412_pd = df.groupby(["refusal_group", "late_group"], as_index=False).agg(pd_n=("TARGET", "size"), pd_d=("TARGET", "sum"))
    q412_pd["k"] = q412_pd["refusal_group"] + "|" + q412_pd["late_group"]
    q412_pd = q412_pd[["k", "pd_n", "pd_d"]]

    # Build pure-pandas Q4.5 8-measure summary table
    q45_specs = [
        ("1_ever_any_late", df["max_dpd_incl_sp"] > 0),
        ("2_ever_30plus", df["max_dpd_incl_sp"] >= 31),
        ("3_ever_60plus", df["cnt_dpd60_incl_sp"] >= 1),
        ("4_ever_60plus_repeat", df["cnt_dpd60_incl_sp"] >= 2),
        ("5_share_late_gt25pct", df["share_late_incl_sp"] > 0.25),
        ("6_r12_any_late", df["r12_max_dpd_incl_sp"] > 0),
        ("7_r12_60plus", df["r12_cnt_dpd60_incl_sp"] >= 1),
        ("8_r12_share_late_gt25pct", df["r12_share_late_incl_sp"] > 0.25),
    ]
    q45_pd = pd.DataFrame([
        {"k": name, "pd_n": int(mask.sum()), "pd_d": int(df.loc[mask, "TARGET"].sum())}
        for name, mask in q45_specs
    ])

    # =========================================================================
    # SECTION 2: COMPARE AGAINST DUCKDB SQL (READ-ONLY)
    # =========================================================================
    con = duckdb.connect(str(DB_PATH), read_only=True)
    all_ok = True
    rows_out = []

    def check_table(label: str, sql_q: str, pd_res: pd.DataFrame) -> None:
        nonlocal all_ok
        sql_res = con.execute(sql_q).fetchdf()
        sql_res["k"] = sql_res["k"].astype(str)
        sql_res["d"] = sql_res["d"].astype(int)
        m = sql_res.merge(pd_res, on="k", how="outer")
        ok = (m["n"] == m["pd_n"]).all() and (m["d"] == m["pd_d"]).all()
        if not ok:
            all_ok = False
        print(f"  [{'PASS' if ok else 'FAIL'}] {label:<26} cells={len(m)}")
        for _, r in m.sort_values("k").iterrows():
            sr = 100.0 * r["d"] / r["n"]
            pr = 100.0 * r["pd_d"] / r["pd_n"]
            cok = (r["n"] == r["pd_n"]) and (r["d"] == r["pd_d"])
            rows_out.append((label, r["k"], int(r["n"]), int(r["pd_n"]), int(r["d"]), int(r["pd_d"]), sr, pr, cok))
            if not cok:
                print(f"         MISMATCH {r['k']}: sql=({r['n']},{r['d']}) pandas=({r['pd_n']},{r['pd_d']})")

    print("=== PART A: Q1-Q3 HEADLINE TABLES (RAW CSV PANDAS vs DUCKDB) ===")
    q13_checks = [
        ("Q1.1 overall", None, "SELECT 'overall' AS k, COUNT(*) AS n, SUM(TARGET) AS d FROM applicant_base"),
        ("Q1.2 age_band", "age_band", "SELECT age_band AS k, COUNT(*) AS n, SUM(TARGET) AS d FROM applicant_base GROUP BY 1"),
        ("Q1.3 income_band", "income_band", "SELECT income_band AS k, COUNT(*) AS n, SUM(TARGET) AS d FROM applicant_base GROUP BY 1"),
        ("Q1.4 contract_type", "NAME_CONTRACT_TYPE", "SELECT NAME_CONTRACT_TYPE AS k, COUNT(*) AS n, SUM(TARGET) AS d FROM applicant_base GROUP BY 1"),
        ("Q1.5 placeholder", "is_days_employed_placeholder", "SELECT is_days_employed_placeholder AS k, COUNT(*) AS n, SUM(TARGET) AS d FROM applicant_base GROUP BY 1"),
        ("Q2.1 bureau_status", "bureau_status", "SELECT bureau_status AS k, COUNT(*) AS n, SUM(TARGET) AS d FROM applicant_base GROUP BY 1"),
        (
            "Q2.3 sens2_5bucket",
            "sens2_bucket",
            """SELECT CASE WHEN bureau_status='no_bureau_file' THEN '1_no_bureau_file'
                           WHEN bureau_max_overdue_pos_cnt>0 THEN '2_file_ever_max_overdue_gt0'
                           WHEN bureau_max_overdue_non_null_cnt=0 THEN '3_file_all_null_unknown'
                           WHEN bureau_max_overdue_non_null_cnt<bureau_record_cnt THEN '4_file_partial_null_no_positive'
                           ELSE '5_file_all_records_verified_zero' END AS k,
                      COUNT(*) AS n, SUM(TARGET) AS d FROM applicant_base GROUP BY 1""",
        ),
        ("Q3.1 prev_app_status", "prev_app_status", "SELECT prev_app_status AS k, COUNT(*) AS n, SUM(TARGET) AS d FROM applicant_base GROUP BY 1"),
        (
            "Q3.3 refusal_share_band",
            "refusal_share_band",
            """SELECT CASE WHEN prev_app_cnt IS NULL THEN '0_no_prev_app'
                           WHEN prev_refused_cnt=0 THEN '1_0pct_refused'
                           WHEN 1.0*prev_refused_cnt/prev_app_cnt<=0.25 THEN '2_gt0_to_25pct'
                           WHEN 1.0*prev_refused_cnt/prev_app_cnt<=0.50 THEN '3_gt25_to_50pct'
                           WHEN 1.0*prev_refused_cnt/prev_app_cnt<1.00 THEN '4_gt50_to_lt100pct'
                           ELSE '5_100pct_refused_small_unreliable' END AS k,
                      COUNT(*) AS n, SUM(TARGET) AS d FROM applicant_base GROUP BY 1""",
        ),
        ("Q3.5 red_flag_status", "red_flag_status", "SELECT red_flag_status AS k, COUNT(*) AS n, SUM(TARGET) AS d FROM applicant_base GROUP BY 1"),
    ]
    for label, col, sql_q in q13_checks:
        if col is None:
            pd_res = pd.DataFrame({"k": ["overall"], "pd_n": [len(df)], "pd_d": [int(df["TARGET"].sum())]})
        else:
            pd_res = df.groupby(col, as_index=False).agg(pd_n=("TARGET", "size"), pd_d=("TARGET", "sum"))
            pd_res["k"] = pd_res[col].astype(str)
            pd_res = pd_res[["k", "pd_n", "pd_d"]]
        check_table(label, sql_q, pd_res)

    print("\n=== PART B: 05_installments_agg.sql 200-APPLICANT CHECK (20 COLS) ===")
    cols_20 = [
        "n_elig_incl_sp", "max_dpd_incl_sp", "worst_dpd_bucket_incl_sp",
        "cnt_dpd60_incl_sp", "cnt_late_incl_sp", "share_late_incl_sp",
        "n_recent12_incl_sp", "r12_max_dpd_incl_sp", "r12_worst_dpd_bucket_incl_sp",
        "r12_cnt_dpd60_incl_sp", "r12_cnt_late_incl_sp", "r12_share_late_incl_sp",
        "n_elig_excl_sp", "max_dpd_excl_sp", "worst_dpd_bucket_excl_sp",
        "cnt_dpd60_excl_sp", "share_late_excl_sp",
        "r12_max_dpd_excl_sp", "r12_cnt_dpd60_excl_sp", "r12_share_late_excl_sp",
    ]
    id_sql = ",".join(str(x) for x in sample_200)
    sql_200 = con.execute(
        f"SELECT SK_ID_CURR, {', '.join(cols_20)} FROM installments_agg WHERE SK_ID_CURR IN ({id_sql})"
    ).fetchdf()
    pd_200 = df.loc[df["SK_ID_CURR"].isin(sample_200), ["SK_ID_CURR"] + cols_20].copy()
    m200 = sql_200.merge(pd_200, on="SK_ID_CURR", suffixes=("_sql", "_pd"), how="outer")
    part_b_bad = 0
    for c in cols_20:
        sv = m200[f"{c}_sql"]
        pv = m200[f"{c}_pd"]
        if "bucket" in c:
            nb = int((sv.astype(str) != pv.astype(str)).sum())
        else:
            s_f = sv.astype(float)
            p_f = pv.astype(float)
            both_na = s_f.isna() & p_f.isna()
            one_na = s_f.isna() ^ p_f.isna()
            nb = int(one_na.sum() + ((~both_na) & (~one_na) & ((s_f - p_f).abs() > 1e-9)).sum())
        if nb > 0:
            part_b_bad += nb
            all_ok = False
        print(f"  [{'PASS' if nb == 0 else 'FAIL'}] {c:<30} mismatches={nb}")
    print(f"  Part B summary: {len(m200)} applicants x {len(cols_20)} cols | total_mismatches={part_b_bad}")

    print("\n=== PART C: Q4 HEADLINE TABLES (FULL 307,511 RAW CSV PANDAS vs DUCKDB) ===")
    q41_pd = df.groupby("worst_dpd_bucket_incl_sp", as_index=False).agg(pd_n=("TARGET", "size"), pd_d=("TARGET", "sum"))
    q41_pd.rename(columns={"worst_dpd_bucket_incl_sp": "k"}, inplace=True)
    check_table(
        "Q4.1 worst_dpd_incl_sp",
        "SELECT worst_dpd_bucket_incl_sp AS k, COUNT(*) AS n, SUM(TARGET) AS d FROM installments_agg GROUP BY 1",
        q41_pd,
    )
    check_table(
        "Q4.5 8_measures",
        """SELECT '1_ever_any_late' AS k, COUNT(*) AS n, SUM(TARGET) AS d FROM installments_agg WHERE max_dpd_incl_sp > 0
           UNION ALL SELECT '2_ever_30plus', COUNT(*), SUM(TARGET) FROM installments_agg WHERE max_dpd_incl_sp >= 31
           UNION ALL SELECT '3_ever_60plus', COUNT(*), SUM(TARGET) FROM installments_agg WHERE cnt_dpd60_incl_sp >= 1
           UNION ALL SELECT '4_ever_60plus_repeat', COUNT(*), SUM(TARGET) FROM installments_agg WHERE cnt_dpd60_incl_sp >= 2
           UNION ALL SELECT '5_share_late_gt25pct', COUNT(*), SUM(TARGET) FROM installments_agg WHERE share_late_incl_sp > 0.25
           UNION ALL SELECT '6_r12_any_late', COUNT(*), SUM(TARGET) FROM installments_agg WHERE r12_max_dpd_incl_sp > 0
           UNION ALL SELECT '7_r12_60plus', COUNT(*), SUM(TARGET) FROM installments_agg WHERE r12_cnt_dpd60_incl_sp >= 1
           UNION ALL SELECT '8_r12_share_late_gt25pct', COUNT(*), SUM(TARGET) FROM installments_agg WHERE r12_share_late_incl_sp > 0.25""",
        q45_pd,
    )
    check_table(
        "Q4.10 dpd0_vs_dpd5",
        """WITH g AS (
               SELECT SK_ID_CURR,
                      1.0*COUNT(*) FILTER (WHERE dpd>0)/COUNT(*) AS sl0,
                      1.0*COUNT(*) FILTER (WHERE dpd>5)/COUNT(*) AS sl5
               FROM installments_collapsed
               WHERE NOT has_any_null_row AND NOT is_zero_amt_inst
               GROUP BY 1
           ),
           j AS (SELECT a.TARGET, g.sl0, g.sl5 FROM applicant_base a JOIN g USING (SK_ID_CURR))
           SELECT 'dpd0|' || CASE WHEN sl0=0 THEN '1_0pct_late' WHEN sl0<=0.10 THEN '2_gt0_to_10pct' WHEN sl0<=0.25 THEN '3_gt10_to_25pct' ELSE '4_gt25pct_late' END AS k,
                  COUNT(*) AS n, SUM(TARGET) AS d FROM j GROUP BY 1
           UNION ALL
           SELECT 'dpd5|' || CASE WHEN sl5=0 THEN '1_0pct_late' WHEN sl5<=0.10 THEN '2_gt0_to_10pct' WHEN sl5<=0.25 THEN '3_gt10_to_25pct' ELSE '4_gt25pct_late' END AS k,
                  COUNT(*) AS n, SUM(TARGET) AS d FROM j GROUP BY 1""",
        q410_pd,
    )
    check_table(
        "Q4.12 refusal_x_late",
        """SELECT
               CASE WHEN a.prev_app_cnt IS NULL THEN '0_no_prev'
                    WHEN a.prev_refused_cnt = 0 THEN '1_none_refused'
                    WHEN a.prev_refused_cnt < a.prev_app_cnt AND 1.0*a.prev_refused_cnt/a.prev_app_cnt > 0.25 THEN '3_gt25_lt100'
                    ELSE '2_other' END
               || '|' ||
               CASE WHEN i.share_late_incl_sp IS NULL THEN 'no_eligible'
                    WHEN i.share_late_incl_sp > 0.25 THEN 'late_gt25'
                    ELSE 'not_late_gt25' END AS k,
               COUNT(*) AS n, SUM(a.TARGET) AS d
           FROM applicant_base a JOIN installments_agg i USING (SK_ID_CURR)
           GROUP BY 1""",
        q412_pd,
    )
    con.close()

    # Log to logs/reconciliation_log.md
    stamp = datetime.now().strftime("%Y-%m-%d %H:%M")
    log_lines = [
        "",
        f"## Independent raw-CSV pandas vs. DuckDB SQL reconciliation — Q1–Q4 ({stamp})",
        "",
        f"- **Cut-points check:** `p20={p20}, p40={p40}, p60={p60}, p80={p80}`.",
        f"- **Part A + C headline tables:** `{len(rows_out)}` cells across `14` Q1–Q4 headline tables (`data/*.csv` → pure pandas vs. DuckDB).",
        f"- **Part B `05_installments_agg.sql` check:** `{len(m200)}` stratified applicants × `{len(cols_20)}` columns (4 measures, recent-12 window + tie-break, incl. & excl. short-paid) — `{part_b_bad}` mismatches.",
        f"- **Overall result:** **{'ALL 14 TABLES / ' + str(len(rows_out)) + ' CELLS + 200x20 WINDOW CHECK MATCH EXACTLY (PASS)' if all_ok else 'MISMATCH FOUND (FAIL)'}**.",
        "",
        "| table | segment | sql_n | pd_n | sql_def | pd_def | sql_rate | pd_rate | match |",
        "|---|---|---:|---:|---:|---:|---:|---:|---|",
    ]
    for label, k, sn, pn, sd, pd_, sr, pr, cok in rows_out:
        log_lines.append(f"| {label} | {k} | {sn} | {pn} | {sd} | {pd_} | {sr:.2f}% | {pr:.2f}% | {'yes' if cok else 'NO'} |")
    log_lines.append("")
    with LOG_FILE.open("a", encoding="utf-8") as f:
        f.write("\n".join(log_lines))

    print(
        f"\nOverall: {'PASS — ' + str(len(rows_out)) + '/' + str(len(rows_out)) + ' headline cells + 200x20 window check matched exactly!' if all_ok else 'FAILED'}"
    )
    print(f"Logged to {LOG_FILE.relative_to(ROOT)}")
    return 0 if all_ok else 1


if __name__ == "__main__":
    sys.exit(main())
