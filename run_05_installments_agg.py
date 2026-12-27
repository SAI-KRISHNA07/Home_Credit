"""Runner & assertion suite for sql/05_installments_agg.sql.

Materializes installments_agg (1 row per SK_ID_CURR = 307,511) from
installments_collapsed + applicant_base, asserts baseline row count and key
uniqueness, checks bucket totals (NO default-rate Q4 analysis yet — user writes
Q4 predictions and queries first!), and appends assertions to
logs/reconciliation_log.md.

Usage: python run_05_installments_agg.py
"""

import sys
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parent
DB_PATH = ROOT / "home_credit.duckdb"
SQL_FILE = ROOT / "sql" / "05_installments_agg.sql"
LOG_FILE = ROOT / "logs" / "reconciliation_log.md"
BASELINE = 307_511


def main() -> int:
    try:
        import duckdb
    except ImportError:
        print("duckdb is not installed in this Python environment.")
        return 1

    con = duckdb.connect(str(DB_PATH))
    con.execute(SQL_FILE.read_text(encoding="utf-8"))

    rows = con.execute("SELECT COUNT(*) FROM installments_agg").fetchone()[0]
    distinct_keys = con.execute("SELECT COUNT(DISTINCT SK_ID_CURR) FROM installments_agg").fetchone()[0]
    total_defaults = int(con.execute("SELECT SUM(TARGET) FROM installments_agg").fetchone()[0])
    no_hist_cnt = con.execute(
        "SELECT COUNT(*) FROM installments_agg WHERE worst_dpd_bucket_incl_sp = 'no_history'"
    ).fetchone()[0]
    no_elig_incl = con.execute(
        "SELECT COUNT(*) FROM installments_agg WHERE worst_dpd_bucket_incl_sp = 'no_eligible_installments'"
    ).fetchone()[0]
    no_elig_excl = con.execute(
        "SELECT COUNT(*) FROM installments_agg WHERE worst_dpd_bucket_excl_sp = 'no_eligible_installments'"
    ).fetchone()[0]
    null_leak_check = con.execute(
        "SELECT COUNT(*) FROM installments_agg WHERE inst_history_status = 'no_installment_history' AND max_dpd_incl_sp IS NOT NULL"
    ).fetchone()[0]

    # Counts ONLY (no Q4 default rates printed yet — user writes predictions & Q4 first).
    b_incl = con.execute(
        "SELECT worst_dpd_bucket_incl_sp AS bucket, COUNT(*) AS n "
        "FROM installments_agg GROUP BY 1 ORDER BY 1"
    ).fetchdf()
    b_excl = con.execute(
        "SELECT worst_dpd_bucket_excl_sp AS bucket, COUNT(*) AS n "
        "FROM installments_agg GROUP BY 1 ORDER BY 1"
    ).fetchdf()
    con.close()

    assertions = [
        ("installments_agg_rows", BASELINE, rows, rows == BASELINE),
        ("installments_agg_distinct_SK_ID_CURR", BASELINE, distinct_keys, distinct_keys == BASELINE),
        ("installments_agg_total_defaults", 24_825, total_defaults, total_defaults == 24_825),
        ("no_history_bucket_count", 15_868, no_hist_cnt, no_hist_cnt == 15_868),
        ("no_history_dpd_stays_null", 0, null_leak_check, null_leak_check == 0),
        ("worst_dpd_incl_sp_sum", BASELINE, int(b_incl["n"].sum()), int(b_incl["n"].sum()) == BASELINE),
        ("worst_dpd_excl_sp_sum", BASELINE, int(b_excl["n"].sum()), int(b_excl["n"].sum()) == BASELINE),
    ]
    all_ok = all(ok for _, _, _, ok in assertions)

    print("=== ASSERTIONS (installments_agg) ===")
    for name, exp, obs, ok in assertions:
        print(f"  [{'PASS' if ok else 'FAIL'}] {name:<38} expected={exp:>8,}  observed={obs:>8,}")
    print(f"\nApplicants with history but 0 eligible installments: incl_short_paid={no_elig_incl}, excl_short_paid={no_elig_excl}")
    print("\nBucket applicant counts ONLY (no Q4 default rates computed yet):")
    print("\n--- worst_dpd_bucket_incl_sp ---\n" + b_incl.to_string(index=False))
    print("\n--- worst_dpd_bucket_excl_sp ---\n" + b_excl.to_string(index=False))

    stamp = datetime.now().strftime("%Y-%m-%d %H:%M")
    lines = [
        "",
        f"## Day 2, Step 2.4 — `sql/05_installments_agg.sql` ({stamp})",
        "",
        "| assertion | expected | observed | status |",
        "|---|---:|---:|---|",
    ]
    for name, exp, obs, ok in assertions:
        lines.append(f"| {name} | {exp} | {obs} | {'PASS' if ok else 'FAIL'} |")
    lines.extend([
        "",
        f"- Applicants with history but 0 eligible installments: `incl_short_paid = {no_elig_incl}`, `excl_short_paid = {no_elig_excl}`.",
        f"- **Overall:** {'ALL ASSERTIONS PASSED.' if all_ok else 'FAILED.'} *(Q4 default rates intentionally withheld until user writes predictions & Q4.)*",
        "",
    ])
    with LOG_FILE.open("a", encoding="utf-8") as f:
        f.write("\n".join(lines))

    print(f"\nLogged to {LOG_FILE.relative_to(ROOT)}")
    return 0 if all_ok else 1


if __name__ == "__main__":
    sys.exit(main())
