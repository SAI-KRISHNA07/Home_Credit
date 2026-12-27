"""Runner for sql/00_load.sql.

Loads the four in-scope tables from data/*.csv into home_credit.duckdb,
prints row counts and key-uniqueness checks, and appends the baseline to
logs/reconciliation_log.md.

Usage: python run_00_load.py   (paths resolve relative to this file, so the
working directory does not matter)
"""

import os
import sys
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parent
DATA_DIR = ROOT / "data"
DB_PATH = ROOT / "home_credit.duckdb"
SQL_FILE = ROOT / "sql" / "00_load.sql"
LOG_FILE = ROOT / "logs" / "reconciliation_log.md"

EXPECTED_CSVS = [
    "application_train.csv",
    "bureau.csv",
    "previous_application.csv",
    "installments_payments.csv",
]

# Per-table checks: (table, natural key, applicant key).
# application_train.SK_ID_CURR must be unique: it is the applicant baseline
# that every later join assertion compares against. bureau is keyed by
# SK_ID_BUREAU, previous_application by SK_ID_PREV, installments_payments by
# the (SK_ID_PREV, NUM_INSTALMENT_NUMBER) pair.
KEY_CHECKS = [
    ("application_train", "SK_ID_CURR", "SK_ID_CURR"),
    ("bureau", "SK_ID_BUREAU", "SK_ID_CURR"),
    ("previous_application", "SK_ID_PREV", "SK_ID_CURR"),
    ("installments_payments", "SK_ID_PREV, NUM_INSTALMENT_NUMBER", "SK_ID_CURR"),
]

# One GROUP BY per table yields both the distinct key count and the number of
# key values that appear on more than one row (0 = key is unique).
UNIQUENESS_SQL = """
SELECT COUNT(*) AS distinct_keys,
       COUNT(*) FILTER (WHERE n > 1) AS duplicate_keys
FROM (SELECT COUNT(*) AS n FROM {table} GROUP BY {keys})
"""


def main() -> int:
    missing = [name for name in EXPECTED_CSVS if not (DATA_DIR / name).is_file()]
    if missing:
        print("Missing CSVs in data/: " + ", ".join(missing))
        print(
            "Download the Kaggle 'Home Credit Default Risk' dataset, place the "
            "CSVs in data/, then rerun. Nothing was loaded."
        )
        return 1

    try:
        import duckdb
    except ImportError:
        print("duckdb is not installed. Run: pip install duckdb")
        return 1

    os.chdir(ROOT)  # read_csv paths in 00_load.sql are relative to the repo root
    con = duckdb.connect(str(DB_PATH))
    con.execute(SQL_FILE.read_text(encoding="utf-8"))

    results = []
    for table, keys, applicant_key in KEY_CHECKS:
        rows = con.execute(f"SELECT COUNT(*) FROM {table}").fetchone()[0]
        distinct_keys, duplicate_keys = con.execute(
            UNIQUENESS_SQL.format(table=table, keys=keys)
        ).fetchone()
        applicants = con.execute(
            f"SELECT COUNT(DISTINCT {applicant_key}) FROM {table}"
        ).fetchone()[0]
        results.append((table, rows, keys, distinct_keys, duplicate_keys, applicants))
    con.close()

    header = (
        f"{'table':<24}{'rows':>12}  {'key checked':<34}"
        f"{'distinct':>12}{'dups':>8}  {'applicants':>12}"
    )
    print(header)
    print("-" * len(header))
    for table, rows, keys, dk, dup, applicants in results:
        print(f"{table:<24}{rows:>12,}  {keys:<34}{dk:>12,}{dup:>8,}  {applicants:>12,}")

    baseline = results[0][1]
    print(f"\nApplicant baseline: application_train = {baseline:,} rows.")
    print("Every later join must return exactly this row count; assert it and log it.")

    warnings = []
    if results[0][4] > 0:
        warnings.append(
            "SK_ID_CURR is NOT unique in application_train: the applicant "
            "baseline is compromised. Fix before building any joins."
        )
    for table, rows, keys, dk, dup, applicants in results[1:]:
        if dup > 0:
            warnings.append(f"{table}: {dup:,} duplicate key value(s) on {keys}.")
    for warning in warnings:
        print("WARNING: " + warning)

    # Baseline record for the reconciliation log (append-only, timestamped).
    stamp = datetime.now().strftime("%Y-%m-%d %H:%M")
    log_lines = [
        "",
        f"## Baseline load ({stamp})",
        "",
        "| table | rows | key checked | distinct keys | duplicate keys | distinct SK_ID_CURR |",
        "|---|---:|---|---:|---:|---:|",
    ]
    for table, rows, keys, dk, dup, applicants in results:
        log_lines.append(f"| {table} | {rows} | {keys} | {dk} | {dup} | {applicants} |")
    log_lines.append(
        f"\nApplicant baseline: {baseline} rows (application_train). "
        "All join assertions compare against this."
    )
    with LOG_FILE.open("a", encoding="utf-8") as f:
        f.write("\n".join(log_lines) + "\n")
    print(f"\nBaseline appended to {LOG_FILE.relative_to(ROOT)}")

    return 0


if __name__ == "__main__":
    sys.exit(main())
