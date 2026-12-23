# Electoral bond purchases: SQL model and Power BI dashboard

Who bought India's electoral bonds between 12 April 2019 and January 2024, how concentrated the
buying was, and how much came from listed companies. SQL cleans the public disclosure and builds a
star schema. Power BI reports on it.

![Overview page](screenshots/1-overview.png)

## What it shows

- **Few buyers, most of the value.** 23 of 1,235 buyers account for half of Rs 12,155.5 crore. The ten
  largest account for 37.4%.
- **Repeat buyers matter most.** 5.2% of buyers bought in four or more sale windows and account for
  48.7% of the value.
- **Listed companies bought 28.8%.** 114 NSE-listed companies bought Rs 3,498.2 crore, and 32.8% of
  that was bought by majority-owned subsidiaries.
- **Large bonds dominate.** 96.0% of the value was bought in Rs 1 crore bonds.

1 crore = 10 million.

| Page | Question |
|---|---|
| [Overview](screenshots/1-overview.png) | How much was bought, when, and by whom? |
| [Listed companies](screenshots/2-listed-companies.png) | Which sectors and companies, directly or through subsidiaries? |
| [Buyer behaviour](screenshots/3-buyer-behaviour.png) | How do large, small, one-time and repeat buyers differ? |
| [Data and limits](screenshots/4-data-and-limits.png) | What was cleaned, and what can the data not show? |

## How it works

```
data/*.csv  ->  SQLite (sql/01 to 04)  ->  model_data/*.csv  ->  Power BI
```

- `sql/01_staging.sql` parses dates and amounts and merges 1,316 purchaser spellings into 1,235 buyers.
- `sql/02_star_schema.sql` builds `fact_purchase` (one row per bond), `dim_date`, `dim_window` and
  `dim_buyer`. The 22 sale windows are found from gaps between purchase dates.
- `sql/03_checks.sql` holds ten rules that must return no rows. The build stops if one fails.
- `sql/04_analysis.sql` holds eleven analysis queries, saved to `results/`.
- `powerbi/` holds the report as a `.pbix` and as a text project (`.pbip`) whose DAX and layout can be
  read and compared in Git.

## Run it

Python 3.9 or later, with no packages needed for the build:

```
python build.py
python -m pytest
```

Then open `powerbi/ElectoralBonds.pbix` in Power BI Desktop. The data is already inside. To refresh it,
set the `DataFolder` parameter (Transform data > Edit parameters) to the full path of your `model_data`
folder.

## Limits

- The file lists buyers only and has no bond numbers, so it cannot show which party received a bond.
- The charts describe who bought and when. They do not show why.
- The data starts on 12 April 2019, so some "new" buyers may have bought earlier.
- Company matching is strict and counts only reviewed majority-owned subsidiaries, so listed totals are
  a lower bound. Listing status is from November 2026.
- 2023-24 runs only to January 2024.

## Sources

Purchases: State Bank of India data published by the Election Commission of India in March 2024.
Company matching and its source links: [Political_Alpha_Tracker](https://github.com/KalWardin-Dronzer/Political_Alpha_Tracker).
