-- =====================================================
-- Fraud Detection and Transaction Risk Analytics
-- Dataset: PaySim (6.36M transactions) | Database: MySQL 8
-- =====================================================

-- Table structure:
-- CREATE TABLE transactions (txn_id INT AUTO_INCREMENT PRIMARY KEY, step INT, type VARCHAR(20), amount DECIMAL(15,2), nameOrig VARCHAR(20), oldbalanceOrg DECIMAL(15,2), newbalanceOrig DECIMAL(15,2), nameDest VARCHAR(20), oldbalanceDest DECIMAL(15,2), newbalanceDest DECIMAL(15,2), isFraud TINYINT, isFlaggedFraud TINYINT);
-- Indexes: nameOrig, nameDest, step

USE fraud_db;

-- Q1: Fraud rate by transaction type
SELECT type,
       COUNT(*)                                AS total_txns,
       SUM(isFraud)                            AS fraud_txns,
       ROUND(100 * SUM(isFraud) / COUNT(*), 4) AS fraud_rate_pct
FROM transactions
GROUP BY type
ORDER BY fraud_rate_pct DESC;

-- Q2: "Emptied account" pattern (fraudsters drain the whole balance)
SELECT isFraud,
       COUNT(*) AS txns,
       SUM(CASE WHEN oldbalanceOrg > 0 AND newbalanceOrig = 0 THEN 1 ELSE 0 END) AS emptied_accounts,
       ROUND(100 * SUM(CASE WHEN oldbalanceOrg > 0 AND newbalanceOrig = 0 THEN 1 ELSE 0 END) / COUNT(*), 2) AS emptied_pct
FROM transactions
WHERE type IN ('TRANSFER', 'CASH_OUT')
GROUP BY isFraud;

-- Q3: Risk segments by amount band (CTEs)
WITH banded AS (
    SELECT isFraud,
           CASE
               WHEN amount < 10000   THEN '1. Under 10K'
               WHEN amount < 100000  THEN '2. 10K - 100K'
               WHEN amount < 500000  THEN '3. 100K - 500K'
               WHEN amount < 1000000 THEN '4. 500K - 1M'
               ELSE '5. Over 1M'
           END AS amount_band
    FROM transactions
    WHERE type IN ('TRANSFER', 'CASH_OUT')
),
band_stats AS (
    SELECT amount_band,
           COUNT(*)     AS total_txns,
           SUM(isFraud) AS fraud_txns
    FROM banded
    GROUP BY amount_band
)
SELECT amount_band, total_txns, fraud_txns,
       ROUND(100 * fraud_txns / total_txns, 3) AS fraud_rate_pct
FROM band_stats
ORDER BY amount_band;

-- Q4: Fraud rate by hour of day (CTE)
WITH time_parts AS (
    SELECT isFraud,
           (step - 1) % 24 AS hour_of_day
    FROM transactions
)
SELECT hour_of_day,
       COUNT(*)     AS total_txns,
       SUM(isFraud) AS fraud_txns,
       ROUND(100 * SUM(isFraud) / COUNT(*), 4) AS fraud_rate_pct
FROM time_parts
GROUP BY hour_of_day
ORDER BY hour_of_day;

-- Q5: JOIN with an amount-band lookup table (range join)
CREATE TABLE IF NOT EXISTS amount_bands (
    band_name VARCHAR(20),
    min_amt   DECIMAL(15,2),
    max_amt   DECIMAL(15,2)
);
TRUNCATE amount_bands;
INSERT INTO amount_bands VALUES
('Low',      0,       50000),
('Medium',   50000,   200000),
('High',     200000,  1000000),
('Critical', 1000000, 999999999999);

SELECT b.band_name,
       COUNT(*)       AS total_txns,
       SUM(t.isFraud) AS fraud_txns,
       ROUND(100 * SUM(t.isFraud) / COUNT(*), 3) AS fraud_rate_pct
FROM transactions t
JOIN amount_bands b
  ON t.amount >= b.min_amt AND t.amount < b.max_amt
WHERE t.type IN ('TRANSFER', 'CASH_OUT')
GROUP BY b.band_name
ORDER BY MIN(b.min_amt);

-- Q6: Self-join to trace fraud chains (TRANSFER followed by CASH_OUT from the receiving account)
SELECT f.txn_id        AS transfer_id,
       f.nameDest      AS mule_account,
       f.amount        AS transfer_amount,
       c.txn_id        AS cashout_id,
       c.amount        AS cashout_amount,
       c.isFraud       AS cashout_is_fraud,
       c.step - f.step AS hours_gap
FROM transactions f
JOIN transactions c
  ON c.nameOrig = f.nameDest
 AND c.type = 'CASH_OUT'
 AND c.step >= f.step
WHERE f.type = 'TRANSFER'
  AND f.isFraud = 1
ORDER BY hours_gap
LIMIT 50;

-- Q7: Daily fraud trend: running total, LAG, 3-day moving average (window functions)
WITH daily AS (
    SELECT FLOOR((step - 1) / 24) + 1 AS day_no,
           COUNT(*)     AS total_txns,
           SUM(isFraud) AS fraud_txns
    FROM transactions
    GROUP BY FLOOR((step - 1) / 24) + 1
)
SELECT day_no, total_txns, fraud_txns,
       SUM(fraud_txns) OVER (ORDER BY day_no)              AS running_fraud,
       LAG(fraud_txns) OVER (ORDER BY day_no)              AS prev_day_fraud,
       fraud_txns - LAG(fraud_txns) OVER (ORDER BY day_no) AS day_change,
       ROUND(AVG(fraud_txns) OVER (ORDER BY day_no
             ROWS BETWEEN 2 PRECEDING AND CURRENT ROW), 1) AS moving_avg_3d
FROM daily
ORDER BY day_no;

-- Q8: Top 3 largest fraud transactions per type (ROW_NUMBER + PARTITION BY)
WITH ranked AS (
    SELECT txn_id, type, amount, nameOrig, nameDest,
           ROW_NUMBER() OVER (PARTITION BY type ORDER BY amount DESC) AS rn
    FROM transactions
    WHERE isFraud = 1
)
SELECT * FROM ranked WHERE rn <= 3;

-- Q9: Amount deciles with NTILE (slow: 1-2 minutes)
WITH scored AS (
    SELECT isFraud, amount,
           NTILE(10) OVER (ORDER BY amount) AS amount_decile
    FROM transactions
    WHERE type IN ('TRANSFER', 'CASH_OUT')
)
SELECT amount_decile,
       COUNT(*)     AS total_txns,
       SUM(isFraud) AS fraud_txns,
       ROUND(100 * SUM(isFraud) / COUNT(*), 3) AS fraud_rate_pct,
       ROUND(MIN(amount), 2) AS min_amount,
       ROUND(MAX(amount), 2) AS max_amount
FROM scored
GROUP BY amount_decile
ORDER BY amount_decile;