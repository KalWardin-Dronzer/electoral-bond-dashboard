-- Clean the raw disclosure and give every buyer one name.
-- Input : raw_purchases, raw_matches, raw_companies, raw_aliases, raw_display_names, raw_audit
-- Output: stg_bond (one row per bond), stg_spelling (one row per purchaser spelling)

DROP TABLE IF EXISTS stg_bond;
CREATE TABLE stg_bond AS
WITH months(mon, mm) AS (
    VALUES ('Jan','01'),('Feb','02'),('Mar','03'),('Apr','04'),('May','05'),('Jun','06'),
           ('Jul','07'),('Aug','08'),('Sep','09'),('Oct','10'),('Nov','11'),('Dec','12')
)
SELECT
    ROW_NUMBER() OVER (ORDER BY r.row_no)                                   AS bond_id,
    '20' || SUBSTR(TRIM(r.purchase_date), 8, 2) || '-' || m.mm || '-'
         || SUBSTR(TRIM(r.purchase_date), 1, 2)                             AS purchase_date,
    TRIM(r.purchaser)                                                       AS purchaser,
    CAST(REPLACE(r.denomination, ',', '') AS INTEGER)                       AS amount_rs
FROM raw_purchases r
JOIN months m ON m.mon = SUBSTR(TRIM(r.purchase_date), 4, 3)
WHERE TRIM(r.purchaser) <> ''
  AND CAST(REPLACE(r.denomination, ',', '') AS INTEGER) > 0;

-- One buyer appears under several spellings ("PVT LTD" / "PRIVATE LIMITED", "&" / "AND",
-- stray spaces and full stops). Reduce each spelling to a key, then apply the reviewed aliases.
DROP TABLE IF EXISTS stg_spelling;
CREATE TABLE stg_spelling AS
WITH spelling AS (
    SELECT purchaser, COUNT(*) AS bonds, SUM(amount_rs) AS amount_rs
    FROM stg_bond
    GROUP BY purchaser
),
expanded AS (
    SELECT *,
        REPLACE(REPLACE(REPLACE(REPLACE(
            CASE WHEN UPPER(purchaser) LIKE 'M/S%' THEN SUBSTR(UPPER(purchaser), 4) ELSE UPPER(purchaser) END,
            ' P LTD', ' PVT LTD'), ' P. LTD', ' PVT LTD'), '(P) LTD', ' PVT LTD'), '&', 'AND') AS s1
    FROM spelling
),
squeezed AS (
    SELECT *,
        REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(
            s1, ' ', ''), '.', ''), ',', ''), '-', ''), '''', ''), '(', ''), ')', ''), '/', ''),
            CHAR(160), ''), 'PVT', 'PRIVATE'), 'LTD', 'LIMITED') AS s2
    FROM expanded
),
stripped AS (
    SELECT *,
        CASE
            WHEN s2 LIKE '%PRIVATELIMITED' AND LENGTH(s2) > 16 THEN SUBSTR(s2, 1, LENGTH(s2) - 14)
            WHEN s2 LIKE '%LIMITED'        AND LENGTH(s2) > 9  THEN SUBSTR(s2, 1, LENGTH(s2) - 7)
            WHEN s2 LIKE '%PRIVATE'        AND LENGTH(s2) > 9  THEN SUBSTR(s2, 1, LENGTH(s2) - 7)
            ELSE s2
        END AS cleaned_key
    FROM squeezed
)
SELECT
    s.purchaser,
    s.bonds,
    s.amount_rs,
    COALESCE(a.buyer_key, s.cleaned_key) AS buyer_key,
    m.isin,
    CASE
        WHEN m.route = 'subsidiary' THEN 'Through a subsidiary'
        WHEN m.route IS NOT NULL    THEN 'In its own name'
        ELSE 'Not a listed company'
    END AS attribution
FROM stripped s
LEFT JOIN raw_aliases a ON a.cleaned_key = s.cleaned_key
LEFT JOIN raw_matches m ON m.purchaser   = s.purchaser;
