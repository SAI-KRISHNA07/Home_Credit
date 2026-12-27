"""Runner for sql/01_profile.sql.

Executes every numbered query in sql/01_profile.sql read-only against
home_credit.duckdb, prints formatted results, and writes the full output to
logs/profile_output.txt for auditability.

Usage: python run_01_profile.py
"""

import re
import sys
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parent
DB_PATH = ROOT / "home_credit.duckdb"
SQL_FILE = ROOT / "sql" / "01_profile.sql"
OUT_FILE = ROOT / "logs" / "profile_output.txt"


def split_queries(sql_text: str) -> list[tuple[str, str]]:
    """Split SQL file into (label, statement) pairs, ignoring semicolons in -- comments."""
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
            label = "Query"
            for ln in block.splitlines():
                m = re.match(r"^--\s*(Q\d+\.\d+:.*)$", ln.strip())
                if m:
                    label = m.group(1)
                    break
            # Remove trailing semicolon from the final code statement safely.
            stmt = "\n".join(code_lines).rstrip()
            if stmt.endswith(";"):
                stmt = stmt[:-1]
            queries.append((label, stmt))
    return queries


def main() -> int:
    if not DB_PATH.is_file():
        print(f"Database not found: {DB_PATH}. Run python run_00_load.py first.")
        return 1

    try:
        import duckdb
    except ImportError:
        print("duckdb is not installed in this Python environment.")
        return 1

    sql_text = SQL_FILE.read_text(encoding="utf-8")
    queries = split_queries(sql_text)

    con = duckdb.connect(str(DB_PATH), read_only=True)
    sections = [
        f"Profile run: {datetime.now().strftime('%Y-%m-%d %H:%M:%S')}",
        f"Source SQL:  {SQL_FILE.relative_to(ROOT)}",
        f"Database:    {DB_PATH.name} (read-only)",
        f"Queries run: {len(queries)}",
        "",
    ]
    failures = 0
    for label, stmt in queries:
        try:
            df = con.execute(stmt).fetchdf()
            block = f"=== {label} ===\n{df.to_string(index=False)}\n"
        except Exception as e:
            block = f"=== {label} ===\nFAILED: {e}\n"
            failures += 1
        print(block)
        sections.append(block)

    con.close()
    OUT_FILE.parent.mkdir(parents=True, exist_ok=True)
    OUT_FILE.write_text("\n".join(sections), encoding="utf-8")
    print(f"Full profiling output written to {OUT_FILE.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
