"""Runner for sql/06_analysis_q1_q4.sql (all Q1-Q4 queries).

Executes every numbered query read-only against home_credit.duckdb, enforces:
  - ZERO 'UNEXPECTED' bucket labels anywhere
  - SUM(n) = 307,511 on every full-population query (and exact expected
    subtotals on eligible-only / multi-variant UNION ALL queries)
Prints formatted tables and writes full timestamped output to
logs/analysis_q1_q4_output.txt.

Usage: python run_06_analysis_q1_q4.py
"""

import re
import sys
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parent
DB_PATH = ROOT / "home_credit.duckdb"
SQL_FILE = ROOT / "sql" / "06_analysis_q1_q4.sql"
OUT_FILE = ROOT / "logs" / "analysis_q1_q4_output.txt"

BASELINE = 307_511
ELIG_POP = 291_632

# Exact expected sum(n) checks by query ID prefix
EXPECTED_SUM_N = {
    "Q1.1": BASELINE,
    "Q1.2": BASELINE,
    "Q1.3": BASELINE,
    "Q1.4": BASELINE,
    "Q1.5": BASELINE,
    "Q1.6": BASELINE,
    "Q2.1": BASELINE,
    "Q2.2": BASELINE,
    "Q2.2b": BASELINE,
    "Q2.3": BASELINE * 3,  # 3 UNION ALL definitions
    "Q3.1": BASELINE,
    "Q3.2": BASELINE,
    "Q3.3": BASELINE,
    "Q3.4": BASELINE,
    "Q3.5": BASELINE,
    "Q4.1": BASELINE,
    "Q4.2": BASELINE,
    "Q4.3": BASELINE,
    "Q4.4": BASELINE,
    "Q4.4b": BASELINE,
    "Q4.6": BASELINE * 2,  # incl + excl short-paid
    "Q4.7": BASELINE,
    "Q4.8": ELIG_POP,
    "Q4.9": ELIG_POP,
    "Q4.10": ELIG_POP * 2,  # dpd>0 + dpd>5
    "Q4.11": ELIG_POP,
    "Q4.12": BASELINE,
}


def split_queries(sql_text: str) -> list[tuple[str, str, str]]:
    """Split SQL file into (qid, label, statement) pairs, ignoring ';' in -- comments."""
    queries = []
    buf: list[str] = []
    for line in sql_text.splitlines():
        buf.append(line)
        stripped = line.split("--", 1)[0].rstrip()
        if stripped.endswith(";"):
            block = "\n".join(buf).strip()
            buf = []
            code_lines = [
                ln for ln in block.splitlines()
                if ln.strip() and not ln.strip().startswith("--")
            ]
            if not code_lines:
                continue
            qid, label = "Q?", "Query"
            for ln in block.splitlines():
                m = re.match(r"^--\s*(Q\d+\.\d+[a-z]?):(.*)$", ln.strip())
                if m:
                    qid = m.group(1)
                    label = f"{qid}:{m.group(2)}"
                    break
            stmt = "\n".join(code_lines).rstrip()
            if stmt.endswith(";"):
                stmt = stmt[:-1]
            queries.append((qid, label, stmt))
    return queries


def main() -> int:
    if not DB_PATH.is_file():
        print(f"Database not found: {DB_PATH}.")
        return 1

    try:
        import duckdb
    except ImportError:
        print("duckdb is not installed in this Python environment.")
        return 1

    queries = split_queries(SQL_FILE.read_text(encoding="utf-8"))
    con = duckdb.connect(str(DB_PATH), read_only=True)

    sections = [
        f"Analysis run: {datetime.now().strftime('%Y-%m-%d %H:%M:%S')}",
        f"Source SQL:   {SQL_FILE.relative_to(ROOT)}",
        f"Database:     {DB_PATH.name} (read-only)",
        f"Queries run:  {len(queries)}",
        "",
    ]

    failures = []
    for qid, label, stmt in queries:
        df = con.execute(stmt).fetchdf()
        # Check zero 'UNEXPECTED' labels in any string column
        for col in df.select_dtypes(include="object").columns:
            if (df[col].astype(str) == "UNEXPECTED").any():
                failures.append(f"{qid}: found 'UNEXPECTED' in column {col}")
        # Check SUM(n)
        if qid in EXPECTED_SUM_N and "n" in df.columns:
            obs = int(df["n"].sum())
            exp = EXPECTED_SUM_N[qid]
            if obs != exp:
                failures.append(f"{qid}: SUM(n) expected={exp:,} observed={obs:,}")
        block = f"=== {label} ===\n{df.to_string(index=False)}\n"
        print(block)
        sections.append(block)

    con.close()
    OUT_FILE.parent.mkdir(parents=True, exist_ok=True)
    OUT_FILE.write_text("\n".join(sections), encoding="utf-8")

    print(f"\nFull Q1-Q4 output written to {OUT_FILE.relative_to(ROOT)}")
    if failures:
        print("ASSERTION FAILURES:")
        for f in failures:
            print("  [FAIL] " + f)
        return 1
    print(f"All sum(n) and UNEXPECTED=0 assertions PASSED across {len(queries)} queries.")

    return 0


if __name__ == "__main__":
    sys.exit(main())
