-- Each query returns the rows that break a rule. All of them must return nothing.

-- check: every usable bond reaches the fact table exactly once
SELECT s.n AS staged, f.n AS in_fact FROM (SELECT COUNT(*) n FROM stg_bond) s, (SELECT COUNT(*) n FROM fact_purchase) f WHERE s.n <> f.n;
-- check: bond_id is unique
SELECT bond_id FROM fact_purchase GROUP BY bond_id HAVING COUNT(*) > 1;
-- check: money in equals money out
SELECT s.v AS staged, f.v AS in_fact FROM (SELECT SUM(amount_rs) v FROM stg_bond) s, (SELECT SUM(amount_rs) v FROM fact_purchase) f WHERE s.v <> f.v;
-- check: no row with a purchaser or an amount was dropped
SELECT COUNT(*) AS raw_rows FROM raw_purchases WHERE TRIM(purchaser) <> '' OR TRIM(denomination) <> '' HAVING COUNT(*) <> (SELECT COUNT(*) FROM stg_bond);
-- check: only the five legal denominations appear
SELECT DISTINCT amount_rs FROM fact_purchase WHERE amount_rs NOT IN (1000, 10000, 100000, 1000000, 10000000);
-- check: every purchase date exists in the calendar
SELECT DISTINCT purchase_date FROM fact_purchase WHERE purchase_date NOT IN (SELECT date FROM dim_date);
-- check: merged spellings never mix two listed companies, or listed with unlisted
SELECT buyer_key FROM stg_spelling GROUP BY buyer_key HAVING COUNT(DISTINCT COALESCE(isin, 'none')) > 1 OR COUNT(DISTINCT attribution) > 1;
-- check: every matched company exists in the company list
SELECT m.isin FROM raw_matches m LEFT JOIN raw_companies c ON c.isin = m.isin WHERE c.isin IS NULL;
-- check: every alias and display name is used
SELECT buyer_key FROM raw_aliases WHERE buyer_key NOT IN (SELECT buyer_key FROM dim_buyer) UNION SELECT buyer_key FROM raw_display_names WHERE buyer_key NOT IN (SELECT buyer_key FROM dim_buyer);
-- check: buyer names are unique
SELECT buyer_name FROM dim_buyer GROUP BY buyer_name HAVING COUNT(*) > 1;
