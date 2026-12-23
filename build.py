"""Build bonds.sqlite from data/, run the checks and queries in sql/, export CSVs for Power BI.

    python build.py        (Python 3.9+, standard library only)
"""
import csv
import re
import sqlite3
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
SOURCES = {  # table: (file, column names in the database)
    "raw_purchases": ("purchases.csv", ["purchase_date", "purchaser", "denomination"]),
    "raw_companies": ("companies.csv", None),
    "raw_matches": ("purchaser_matches.csv", None),
    "raw_audit": ("match_audit.csv", None),
    "raw_aliases": ("buyer_aliases.csv", None),
    "raw_display_names": ("buyer_display_names.csv", None),
}
EXPORTS = {
    "fact_purchase": "SELECT * FROM fact_purchase ORDER BY bond_id",
    "dim_date": "SELECT * FROM dim_date ORDER BY date",
    "dim_window": "SELECT * FROM dim_window ORDER BY window_id",
    "dim_buyer": "SELECT * FROM dim_buyer ORDER BY buyer_id",
    "load_summary": """
        SELECT 1 AS step_no, 'Rows in the raw file' AS step, COUNT(*) AS rows_count FROM raw_purchases
        UNION ALL SELECT 2, 'Blank rows removed', (SELECT COUNT(*) FROM raw_purchases) - COUNT(*) FROM stg_bond
        UNION ALL SELECT 3, 'Bonds loaded', COUNT(*) FROM fact_purchase
        UNION ALL SELECT 4, 'Purchaser spellings', COUNT(*) FROM stg_spelling
        UNION ALL SELECT 5, 'Buyers after name cleaning', COUNT(*) FROM dim_buyer
        ORDER BY step_no""",
    "match_decisions": """
        SELECT CASE decision WHEN 'same_company' THEN 'Same company, other spelling or former name'
                             WHEN 'subsidiary' THEN 'Majority-owned subsidiary'
                             ELSE 'Rejected: not a listed company' END AS decision,
               COUNT(*) AS purchasers, ROUND(SUM(s.amount_rs) / 1e7, 2) AS value_crore
        FROM raw_audit a JOIN stg_spelling s ON s.purchaser = a.purchaser GROUP BY 1""",
}


def named_blocks(path, tag):
    """Split a SQL file into (name, statement) pairs marked '-- <tag>: name'."""
    parts = re.split(rf"^-- {tag}: (.+)$", path.read_text(encoding="utf-8"), flags=re.M)[1:]
    return list(zip((n.strip() for n in parts[::2]), parts[1::2]))


def write_csv(path, cursor):
    path.parent.mkdir(exist_ok=True)
    with path.open("w", newline="", encoding="utf-8") as f:
        writer = csv.writer(f, lineterminator="\n")
        writer.writerow(c[0] for c in cursor.description)
        writer.writerows(cursor)


def build(db_path=ROOT / "bonds.sqlite"):
    if db_path != ":memory:":
        Path(db_path).unlink(missing_ok=True)
    db = sqlite3.connect(db_path)
    for table, (file, columns) in SOURCES.items():
        with (ROOT / "data" / file).open(encoding="utf-8-sig", newline="") as f:
            reader = csv.reader(f)
            header = next(reader)
            columns = columns or header
            db.execute(f"CREATE TABLE {table} (row_no INTEGER PRIMARY KEY, {', '.join(c + ' TEXT' for c in columns)})")
            db.executemany(f"INSERT INTO {table} ({', '.join(columns)}) VALUES ({', '.join('?' * len(columns))})",
                           (row[:len(columns)] for row in reader if row))
    for script in ("01_staging.sql", "02_star_schema.sql"):
        db.executescript((ROOT / "sql" / script).read_text(encoding="utf-8"))
    db.commit()
    return db


def run_checks(db):
    """Return {check name: offending rows} for every rule in 03_checks.sql."""
    return {name: db.execute(sql).fetchall() for name, sql in named_blocks(ROOT / "sql" / "03_checks.sql", "check")}


if __name__ == "__main__":
    db = build()
    failed = {name: rows for name, rows in run_checks(db).items() if rows}
    for name, rows in failed.items():
        print(f"FAILED  {name}: {rows[:5]}")
    if failed:
        sys.exit(1)
    for name, sql in named_blocks(ROOT / "sql" / "04_analysis.sql", "query"):
        write_csv(ROOT / "results" / f"{name}.csv", db.execute(sql))
    for name, sql in EXPORTS.items():
        write_csv(ROOT / "model_data" / f"{name}.csv", db.execute(sql))
    print("All checks passed. Wrote results/ and model_data/.")
