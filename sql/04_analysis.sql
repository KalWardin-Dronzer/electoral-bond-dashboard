-- The questions behind the dashboard. Each result is saved to results/<name>.csv.
-- Values are in Rs crore (1 crore = 10 million).

-- query: 01_headline
SELECT COUNT(*) AS bonds,
       ROUND(SUM(amount_rs) / 1e7, 1) AS value_crore,
       COUNT(DISTINCT buyer_id) AS buyers,
       COUNT(DISTINCT window_id) AS sale_windows,
       ROUND(100.0 * SUM(CASE WHEN amount_rs = 10000000 THEN amount_rs END) / SUM(amount_rs), 1) AS pct_value_in_1_crore_bonds
FROM fact_purchase;

-- query: 02_value_by_window
SELECT w.window_id, w.window_label, w.first_day, w.last_day,
       ROUND(SUM(f.amount_rs) / 1e7, 1) AS value_crore,
       ROUND(SUM(SUM(f.amount_rs)) OVER (ORDER BY w.window_id) / 1e7, 1) AS running_total_crore,
       RANK() OVER (ORDER BY SUM(f.amount_rs) DESC) AS size_rank
FROM fact_purchase f JOIN dim_window w USING (window_id)
GROUP BY w.window_id ORDER BY w.window_id;

-- query: 03_value_by_fiscal_year
WITH fy AS (
    SELECT d.fiscal_year, SUM(f.amount_rs) / 1e7 AS v, COUNT(DISTINCT f.window_id) AS sale_windows
    FROM fact_purchase f JOIN dim_date d ON d.date = f.purchase_date GROUP BY d.fiscal_year)
SELECT fiscal_year, sale_windows, ROUND(v, 1) AS value_crore,
       ROUND(100.0 * (v / LAG(v) OVER (ORDER BY fiscal_year) - 1), 1) AS pct_change
FROM fy ORDER BY fiscal_year;

-- query: 04_buyer_concentration
WITH ranked AS (
    SELECT buyer_id, SUM(amount_rs) AS v,
           ROW_NUMBER() OVER (ORDER BY SUM(amount_rs) DESC, buyer_id) AS rn
    FROM fact_purchase GROUP BY buyer_id),
cumulative AS (
    SELECT rn, v, SUM(v) OVER (ORDER BY rn) AS running, SUM(v) OVER () AS total FROM ranked)
SELECT rn AS top_n_buyers, ROUND(running / 1e7, 1) AS value_crore, ROUND(100.0 * running / total, 1) AS pct_of_value
FROM cumulative
WHERE rn IN (1, 5, 10, 20, 50, 100)
   OR rn = (SELECT MIN(rn) FROM cumulative WHERE running >= 0.5 * total)
ORDER BY rn;

-- query: 05_top_buyers
SELECT b.buyer_name, b.spellings, b.listed_company, COUNT(*) AS bonds,
       COUNT(DISTINCT f.window_id) AS windows_used, ROUND(SUM(f.amount_rs) / 1e7, 1) AS value_crore
FROM fact_purchase f JOIN dim_buyer b USING (buyer_id)
GROUP BY b.buyer_id ORDER BY SUM(f.amount_rs) DESC LIMIT 20;

-- query: 06_buyers_by_size
SELECT b.size_band, COUNT(DISTINCT b.buyer_id) AS buyers, ROUND(SUM(f.amount_rs) / 1e7, 1) AS value_crore,
       ROUND(100.0 * COUNT(DISTINCT b.buyer_id) / (SELECT COUNT(*) FROM dim_buyer), 1) AS pct_of_buyers,
       ROUND(100.0 * SUM(f.amount_rs) / SUM(SUM(f.amount_rs)) OVER (), 1) AS pct_of_value
FROM fact_purchase f JOIN dim_buyer b USING (buyer_id)
GROUP BY b.size_band ORDER BY b.size_band;

-- query: 07_new_and_returning_buyers
WITH buyer_window AS (
    SELECT buyer_id, window_id, SUM(amount_rs) AS v,
           MIN(window_id) OVER (PARTITION BY buyer_id) AS first_window
    FROM fact_purchase GROUP BY buyer_id, window_id)
SELECT w.window_id, w.window_label,
       SUM(first_window = bw.window_id) AS new_buyers,
       SUM(first_window < bw.window_id) AS returning_buyers,
       ROUND(100.0 * SUM(CASE WHEN first_window < bw.window_id THEN v ELSE 0 END) / SUM(v), 1) AS pct_value_from_returning
FROM buyer_window bw JOIN dim_window w ON w.window_id = bw.window_id
GROUP BY w.window_id ORDER BY w.window_id;

-- query: 08_one_time_and_repeat_buyers
WITH per_buyer AS (
    SELECT buyer_id, COUNT(DISTINCT window_id) AS windows, SUM(amount_rs) AS v FROM fact_purchase GROUP BY buyer_id)
SELECT CASE WHEN windows = 1 THEN '1 window' WHEN windows <= 3 THEN '2-3 windows' ELSE '4+ windows' END AS windows_used,
       COUNT(*) AS buyers, ROUND(SUM(v) / 1e7, 1) AS value_crore,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS pct_of_buyers,
       ROUND(100.0 * SUM(v) / SUM(SUM(v)) OVER (), 1) AS pct_of_value
FROM per_buyer GROUP BY 1 ORDER BY 1;

-- query: 09_listed_companies
SELECT b.listed_company, b.nse_symbol, b.sector, COUNT(*) AS bonds,
       ROUND(SUM(CASE WHEN b.attribution = 'In its own name' THEN f.amount_rs ELSE 0 END) / 1e7, 4) AS own_name_crore,
       ROUND(SUM(CASE WHEN b.attribution = 'Through a subsidiary' THEN f.amount_rs ELSE 0 END) / 1e7, 4) AS subsidiary_crore,
       ROUND(SUM(f.amount_rs) / 1e7, 4) AS value_crore,
       RANK() OVER (PARTITION BY b.sector ORDER BY SUM(f.amount_rs) DESC) AS rank_in_sector
FROM fact_purchase f JOIN dim_buyer b USING (buyer_id)
WHERE b.is_listed = 'Yes'
GROUP BY b.nse_symbol ORDER BY SUM(f.amount_rs) DESC;

-- query: 10_listed_by_sector
SELECT b.sector, COUNT(DISTINCT b.nse_symbol) AS companies, ROUND(SUM(f.amount_rs) / 1e7, 1) AS value_crore,
       ROUND(100.0 * SUM(f.amount_rs) / SUM(SUM(f.amount_rs)) OVER (), 1) AS pct_of_listed
FROM fact_purchase f JOIN dim_buyer b USING (buyer_id)
WHERE b.is_listed = 'Yes'
GROUP BY b.sector ORDER BY SUM(f.amount_rs) DESC;

-- query: 11_name_cleaning
SELECT (SELECT COUNT(*) FROM raw_purchases) AS raw_rows,
       (SELECT COUNT(*) FROM raw_purchases) - (SELECT COUNT(*) FROM stg_bond) AS blank_rows_removed,
       (SELECT COUNT(*) FROM stg_spelling) AS purchaser_spellings,
       (SELECT COUNT(*) FROM dim_buyer) AS buyers_after_cleaning,
       (SELECT COUNT(*) FROM dim_buyer WHERE spellings > 1) AS buyers_with_several_spellings;
