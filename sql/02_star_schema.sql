-- Star schema for Power BI: fact_purchase + dim_date, dim_window, dim_buyer.

-- Bonds were sold only in short windows. Find them from the dates alone (gaps and islands):
-- a gap of more than 10 days since the previous purchase date starts a new window.
DROP TABLE IF EXISTS dim_window;
CREATE TABLE dim_window AS
WITH days AS (SELECT DISTINCT purchase_date FROM stg_bond),
flagged AS (
    SELECT purchase_date,
           CASE WHEN JULIANDAY(purchase_date)
                     - JULIANDAY(LAG(purchase_date) OVER (ORDER BY purchase_date)) <= 10
                THEN 0 ELSE 1 END AS starts_window
    FROM days
),
numbered AS (
    SELECT purchase_date, SUM(starts_window) OVER (ORDER BY purchase_date) AS window_id
    FROM flagged
)
SELECT
    window_id,
    SUBSTR('JanFebMarAprMayJunJulAugSepOctNovDec',
           3 * CAST(STRFTIME('%m', MIN(purchase_date)) AS INTEGER) - 2, 3)
        || ' ' || STRFTIME('%Y', MIN(purchase_date)) AS window_label,
    MIN(purchase_date) AS first_day,
    MAX(purchase_date) AS last_day,
    COUNT(*)           AS purchase_days
FROM numbered
GROUP BY window_id;

-- A full calendar, because Power BI time intelligence needs every day. Indian fiscal years (Apr-Mar).
DROP TABLE IF EXISTS dim_date;
CREATE TABLE dim_date AS
WITH RECURSIVE calendar(d) AS (
    SELECT '2019-04-01'
    UNION ALL
    SELECT DATE(d, '+1 day') FROM calendar WHERE d < '2024-03-31'
)
SELECT
    d AS date,
    CAST(STRFTIME('%Y', d) AS INTEGER) AS calendar_year,
    CAST(STRFTIME('%m', d) AS INTEGER) AS month_no,
    CASE WHEN STRFTIME('%m', d) >= '04'
         THEN 'FY' || STRFTIME('%Y', d) || '-' || SUBSTR(STRFTIME('%Y', d, '+1 year'), 3, 2)
         ELSE 'FY' || STRFTIME('%Y', d, '-1 year') || '-' || SUBSTR(STRFTIME('%Y', d), 3, 2)
    END AS fiscal_year
FROM calendar;

DROP TABLE IF EXISTS dim_buyer;
CREATE TABLE dim_buyer AS
WITH totals AS (
    SELECT buyer_key,
           COUNT(*)         AS spellings,
           SUM(amount_rs)   AS amount_rs,
           MAX(isin)        AS isin,
           MAX(attribution) AS attribution
    FROM stg_spelling
    GROUP BY buyer_key
),
main_spelling AS (   -- the spelling that carries the most money names the buyer
    SELECT buyer_key, purchaser,
           ROW_NUMBER() OVER (PARTITION BY buyer_key ORDER BY amount_rs DESC, purchaser) AS rn
    FROM stg_spelling
),
activity AS (   -- when each buyer first appears, and in how many sale windows it bought
    SELECT s.buyer_key, MIN(w.window_id) AS first_window_id, COUNT(DISTINCT w.window_id) AS windows_used
    FROM stg_bond b
    JOIN stg_spelling s ON s.purchaser = b.purchaser
    JOIN dim_window w   ON b.purchase_date BETWEEN w.first_day AND w.last_day
    GROUP BY s.buyer_key
)
SELECT
    ROW_NUMBER() OVER (ORDER BY t.amount_rs DESC, t.buyer_key) AS buyer_id,
    t.buyer_key,
    COALESCE(d.buyer_name, s.purchaser)                        AS buyer_name,
    t.spellings,
    CASE WHEN c.isin IS NULL THEN 'No' ELSE 'Yes' END          AS is_listed,
    COALESCE(c.name, 'Not a listed company')                   AS listed_company,
    COALESCE(c.nse_symbol, '')                                 AS nse_symbol,
    CASE WHEN c.isin IS NULL THEN 'Not a listed company'
         WHEN c.sector = ''  THEN 'No sector label'
         ELSE c.sector END                                     AS sector,
    t.attribution,
    CASE WHEN t.amount_rs >= 1000000000 THEN '1. Rs 100 crore or more'
         WHEN t.amount_rs >=  100000000 THEN '2. Rs 10 to 100 crore'
         WHEN t.amount_rs >=   10000000 THEN '3. Rs 1 to 10 crore'
         ELSE '4. Under Rs 1 crore' END                        AS size_band,
    a.first_window_id,
    CASE WHEN a.windows_used = 1 THEN '1 window'
         WHEN a.windows_used <= 3 THEN '2-3 windows'
         ELSE '4+ windows' END                                 AS repeat_band
FROM totals t
JOIN main_spelling s          ON s.buyer_key = t.buyer_key AND s.rn = 1
JOIN activity a               ON a.buyer_key = t.buyer_key
LEFT JOIN raw_display_names d ON d.buyer_key = t.buyer_key
LEFT JOIN raw_companies c     ON c.isin      = t.isin;

DROP TABLE IF EXISTS fact_purchase;
CREATE TABLE fact_purchase AS
SELECT b.bond_id, b.purchase_date, w.window_id, d.buyer_id, b.amount_rs
FROM stg_bond b
JOIN stg_spelling s ON s.purchaser = b.purchaser
JOIN dim_buyer d    ON d.buyer_key = s.buyer_key
JOIN dim_window w   ON b.purchase_date BETWEEN w.first_day AND w.last_day;
