"""Extended per-installment raw-CSV pandas check (gate before Q4).

Re-implements the two-step version-aware collapse in pure pandas from raw
data/installments_payments.csv and compares PER-INSTALLMENT values — including
floats (`due_date`, `completion_date`, `inst_amt`, `total_paid`, `dpd`) AND
boolean flags (`is_all_null_no_payment`, `is_short_paid`, `is_zero_amt_inst`) —
against DuckDB `installments_collapsed`.

Sample covers:
  1. All 200 stratified train applicants from run_02_applicant_base.py
  2. ALL 19 non-NULL multi-version mismatches (3-version edge cases)
  3. The 1 mixed NULL/non-NULL key

Usage: python run_05_pandas_dpd_check.py
"""

import sys
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parent
RAW_INST_CSV = ROOT / "data" / "installments_payments.csv"
DB_PATH = ROOT / "home_credit.duckdb"
LOG_FILE = ROOT / "logs" / "reconciliation_log.md"

TOL = 1e-6


def main() -> int:
    try:
        import duckdb
        import numpy as np
        import pandas as pd
    except ImportError as exc:
        print(f"Missing dependency: {exc}")
        return 1

    con = duckdb.connect(str(DB_PATH), read_only=True)

    # 1. Exact 200 stratified applicants from run_02_applicant_base.py
    sample_200 = [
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

    # 2. ALL 19 non-NULL multi-version mismatches + ALL mixed NULL/non-NULL keys
    edge_keys_df = con.execute(
        """
        SELECT SK_ID_PREV, NUM_INSTALMENT_NUMBER,
               CASE
                   WHEN has_any_null_row AND NOT is_all_null_no_payment THEN 'mixed_null_key'
                   ELSE 'mv_mismatch_3ver'
               END AS edge_type
        FROM installments_collapsed
        WHERE (n_versions > 1 AND NOT has_any_null_row AND ABS(inst_amt - total_paid) >= 0.01)
           OR (has_any_null_row AND NOT is_all_null_no_payment)
        ORDER BY 1, 2
        """
    ).fetchdf()

    mv_edge_cnt = int((edge_keys_df["edge_type"] == "mv_mismatch_3ver").sum())
    mixed_edge_cnt = int((edge_keys_df["edge_type"] == "mixed_null_key").sum())

    # Pull expected DuckDB rows for sample_200 OR any edge key
    id_sql = ",".join(str(x) for x in sample_200)
    edge_prev_sql = ",".join(str(int(x)) for x in edge_keys_df["SK_ID_PREV"].unique())
    sql_df = con.execute(
        f"""
        SELECT
            SK_ID_PREV,
            NUM_INSTALMENT_NUMBER,
            SK_ID_CURR,
            due_date AS sql_due_date,
            completion_date AS sql_completion_date,
            inst_amt AS sql_inst_amt,
            total_paid AS sql_total_paid,
            dpd AS sql_dpd,
            is_all_null_no_payment AS sql_is_all_null,
            is_zero_amt_inst AS sql_is_zero_amt,
            is_short_paid AS sql_is_short_paid
        FROM installments_collapsed
        WHERE SK_ID_CURR IN ({id_sql})
           OR SK_ID_PREV IN ({edge_prev_sql})
        """
    ).fetchdf()
    con.close()

    # Read ONLY needed rows from raw CSV in pandas
    prev_set = set(int(x) for x in sql_df["SK_ID_PREV"].unique())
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
    chunks = []
    for ch in pd.read_csv(RAW_INST_CSV, usecols=usecols, chunksize=500_000):
        hit = ch[ch["SK_ID_PREV"].isin(prev_set)]
        if not hit.empty:
            chunks.append(hit)
    raw = pd.concat(chunks, ignore_index=True)

    # Pure pandas two-step version-aware collapse
    raw["_is_null_row"] = raw["DAYS_ENTRY_PAYMENT"].isna() | raw["AMT_PAYMENT"].isna()
    by_ver = (
        raw.groupby(
            ["SK_ID_PREV", "NUM_INSTALMENT_NUMBER", "NUM_INSTALMENT_VERSION"],
            as_index=False,
        )
        .agg(
            v_due_date=("DAYS_INSTALMENT", "min"),
            v_last_pay_date=("DAYS_ENTRY_PAYMENT", "max"),
            v_inst_amt=("AMT_INSTALMENT", "max"),
            # min_count=1 prevents all-NaN payment groups from silently becoming 0.0
            v_total_paid=("AMT_PAYMENT", lambda s: s.sum(min_count=1)),
            v_null_rows=("_is_null_row", "sum"),
        )
    )

    def collapse_inst(g: pd.DataFrame) -> pd.Series:
        n_ver = len(g)
        nn_paid = g["v_total_paid"].dropna()
        nn_dates = g["v_last_pay_date"].dropna()
        n_nn = len(nn_paid)
        due_date = float(g["v_due_date"].min())
        comp_date = float(nn_dates.max()) if len(nn_dates) > 0 else np.nan
        inst_amt = float(g["v_inst_amt"].sum())
        n_null_rows = int(g["v_null_rows"].sum())
        dedup = (
            n_ver > 1
            and n_nn > 1
            and (nn_paid.max() - nn_paid.min()) < 0.01
            and nn_dates.nunique() == 1
        )
        if n_nn == 0:
            total_paid = np.nan
        elif dedup:
            total_paid = float(nn_paid.max())
        else:
            total_paid = float(nn_paid.sum())
        dpd = (comp_date - due_date) if not np.isnan(comp_date) else np.nan
        return pd.Series(
            {
                "pd_due_date": due_date,
                "pd_completion_date": comp_date,
                "pd_inst_amt": inst_amt,
                "pd_total_paid": total_paid,
                "pd_dpd": dpd,
                "pd_is_all_null": n_nn == 0,
                "pd_is_zero_amt": inst_amt == 0.0,
                "pd_is_short_paid": (n_null_rows == 0 and inst_amt > 0.0 and total_paid < inst_amt - 0.01),
            }
        )

    pd_df = by_ver.groupby(["SK_ID_PREV", "NUM_INSTALMENT_NUMBER"], as_index=False).apply(
        collapse_inst, include_groups=False
    )

    merged = sql_df.merge(pd_df, on=["SK_ID_PREV", "NUM_INSTALMENT_NUMBER"], how="outer", indicator=True)
    key_mismatches = int((merged["_merge"] != "both").sum())

    float_cols = ["due_date", "completion_date", "inst_amt", "total_paid", "dpd"]
    bool_cols = ["is_all_null", "is_zero_amt", "is_short_paid"]

    float_results = []
    for c in float_cols:
        s = merged[f"sql_{c}"].astype(float)
        p = merged[f"pd_{c}"].astype(float)
        both_na = s.isna() & p.isna()
        one_na = s.isna() ^ p.isna()
        diff = (s - p).abs()
        n_bad = int(one_na.sum() + ((~both_na) & (~one_na) & (diff > TOL)).sum())
        max_diff = float(diff[(~both_na) & (~one_na)].max()) if ((~both_na) & (~one_na)).any() else 0.0
        float_results.append((c, n_bad, max_diff))

    bool_results = []
    for c in bool_cols:
        n_bad = int((merged[f"sql_{c}"].astype(bool) != merged[f"pd_{c}"].astype(bool)).sum())
        bool_results.append((c, n_bad))

    # Inspect exact edge keys in merged
    edge_check = merged.merge(edge_keys_df, on=["SK_ID_PREV", "NUM_INSTALMENT_NUMBER"], how="inner")

    all_ok = (
        key_mismatches == 0
        and all(nb == 0 for _, nb, _ in float_results)
        and all(nb == 0 for _, nb in bool_results)
    )

    print(f"=== Extended per-installment raw-CSV pandas check ===")
    print(f"Installments compared: {len(merged):,} (200 stratified applicants + all {mv_edge_cnt} mv mismatches + {mixed_edge_cnt} mixed NULL key)")
    print(f"Key join mismatches:   {key_mismatches}")
    print("\nFloat comparisons (tol = 1e-6):")
    for c, nb, md in float_results:
        print(f"  [{'PASS' if nb == 0 else 'FAIL'}] {c:<18} mismatches={nb}  max_abs_diff={md:.2e}")
    print("\nBoolean flag comparisons:")
    for c, nb in bool_results:
        print(f"  [{'PASS' if nb == 0 else 'FAIL'}] {c:<18} mismatches={nb}")
    print("\nEdge-case keys checked explicitly:")
    print(
        edge_check[
            ["edge_type", "SK_ID_PREV", "NUM_INSTALMENT_NUMBER", "sql_inst_amt", "pd_inst_amt", "sql_total_paid", "pd_total_paid", "sql_dpd", "pd_dpd", "sql_is_all_null", "sql_is_short_paid"]
        ].head(5).to_string(index=False)
    )
    print(f"(Total edge keys verified: {len(edge_check)} = {mv_edge_cnt} mv_mismatch_3ver + {mixed_edge_cnt} mixed_null_key)")

    # Log to reconciliation_log.md
    stamp = datetime.now().strftime("%Y-%m-%d %H:%M")
    lines = [
        "",
        f"## Extended per-installment pandas float & edge-case check ({stamp})",
        "",
        f"- **Scope:** `{len(merged)}` collapsed installments (`200` stratified train applicants + all `{mv_edge_cnt}` non-NULL 3-version mismatches + `{mixed_edge_cnt}` mixed NULL/non-NULL key), re-computed in pure pandas from raw `data/installments_payments.csv`.",
        f"- **Key mismatches:** `{key_mismatches}`",
        "- **Float checks (`tol = 1e-6`):** " + ", ".join(f"`{c}`: `{nb}` bad (max diff `{md:.2e}`)" for c, nb, md in float_results),
        "- **Flag checks:** " + ", ".join(f"`{c}`: `{nb}` bad" for c, nb in bool_results),
        f"- **Result:** **{'PASS' if all_ok else 'FAIL'}** *(tests SQL implementation fidelity; rule validity rests on the separate 99.98% `inst_amt ≈ total_paid` check)*.",
        "",
    ]
    with LOG_FILE.open("a", encoding="utf-8") as f:
        f.write("\n".join(lines))

    print(f"\nLogged to {LOG_FILE.relative_to(ROOT)}")
    return 0 if all_ok else 1


if __name__ == "__main__":
    sys.exit(main())
