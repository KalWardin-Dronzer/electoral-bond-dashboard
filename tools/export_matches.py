"""Export purchaser -> listed company matches from the Political_Alpha_Tracker repo.

The fuzzy matching and the 276 reviewed decisions live in that repo. This writes its
answer as one small table, so everything after matching can be done in SQL.

    python tools/export_matches.py "<path to Political_Alpha_Tracker>"
"""
import csv
import sys
from pathlib import Path

repo = Path(sys.argv[1]).resolve()
sys.path.insert(0, str(repo))
from src.connections import attribute, load_match_audit  # noqa: E402
from src.data.bonds import load_bond_purchases  # noqa: E402
from src.data.companies import company_key, load_companies, load_donor_cins  # noqa: E402

companies = load_companies()
isin = dict(zip(companies.apply(company_key, axis=1), companies["isin"]))
found = attribute(load_bond_purchases(), companies, load_donor_cins(), load_match_audit(), "group")
rows = found[["purchaser", "company", "route"]].drop_duplicates().sort_values("purchaser")
assert not rows["purchaser"].duplicated().any(), "a purchaser matched two companies"

out = Path(__file__).resolve().parents[1] / "data" / "purchaser_matches.csv"
with out.open("w", newline="", encoding="utf-8") as f:
    w = csv.writer(f)
    w.writerow(["purchaser", "isin", "route"])
    w.writerows((r.purchaser, isin[r.company], r.route) for r in rows.itertuples())
print(f"{len(rows)} purchaser names matched to {rows['company'].nunique()} listed companies")
