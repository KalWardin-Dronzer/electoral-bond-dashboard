"""Run with: python -m pytest -q"""
import csv
import sqlite3
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
import build  # noqa: E402


@pytest.fixture(scope="module")
def db():
    return build.build(":memory:")


def one(db, sql):
    return db.execute(sql).fetchone()


def test_all_sql_checks_pass(db):
    checks = build.run_checks(db)
    assert len(checks) == 10
    assert {name: rows for name, rows in checks.items() if rows} == {}


def test_totals_match_the_published_disclosure(db):
    bonds, rupees = one(db, "SELECT COUNT(*), SUM(amount_rs) FROM fact_purchase")
    assert (bonds, rupees) == (18871, 121_555_132_000)


def test_listed_companies_match_the_political_alpha_tracker_repo(db):
    """Every company's bond count, value and dates must equal that repo's results/connections.csv."""
    with (ROOT / "tests" / "expected_listed_companies.csv").open(encoding="utf-8") as f:
        expected = {r["nse_symbol"]: (int(r["bonds"]), r["first"], r["last"], float(r["total_crore"]))
                    for r in csv.DictReader(f)}
    actual = {row[0]: row[1:] for row in db.execute("""
        SELECT b.nse_symbol, COUNT(*), MIN(f.purchase_date), MAX(f.purchase_date), SUM(f.amount_rs) / 1e7
        FROM fact_purchase f JOIN dim_buyer b USING (buyer_id)
        WHERE b.is_listed = 'Yes' GROUP BY b.nse_symbol""")}
    assert len(expected) == 114
    assert {k: v[:3] for k, v in actual.items()} == {k: v[:3] for k, v in expected.items()}
    # That file is rounded to two decimals of a crore, so allow half a unit in the last place.
    assert all(abs(actual[k][3] - expected[k][3]) <= 0.005 + 1e-9 for k in expected)


def test_sale_windows_do_not_overlap_and_are_short(db):
    rows = db.execute("SELECT first_day, last_day, JULIANDAY(last_day) - JULIANDAY(first_day) FROM dim_window ORDER BY window_id").fetchall()
    assert len(rows) == 22
    assert all(a[1] < b[0] for a, b in zip(rows, rows[1:]))
    assert max(r[2] for r in rows) <= 14


def test_spellings_of_one_buyer_are_merged(db):
    assert one(db, """SELECT COUNT(DISTINCT buyer_key), COUNT(*) FROM stg_spelling
                      WHERE purchaser LIKE 'MEGHA ENGINEERING%'""") == (1, 3)


def test_similar_but_different_names_stay_apart(db):
    n, = one(db, """SELECT COUNT(DISTINCT buyer_key) FROM stg_spelling
                    WHERE purchaser LIKE 'SANDEEP AGGARWAL%'""")
    assert n == 2


def test_a_broken_table_is_caught():
    db = build.build(":memory:")
    db.execute("DELETE FROM fact_purchase WHERE bond_id = 1")
    assert {name for name, rows in build.run_checks(db).items() if rows} >= {
        "every usable bond reaches the fact table exactly once", "money in equals money out"}
