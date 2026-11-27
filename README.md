## Fraud Detection and Transaction Risk Analytics

End-to-end fraud analytics project: SQL analysis of 6.36M transactions, machine learning models to flag high-risk transactions, and an interactive Power BI dashboard.

Tech stack: SQL (MySQL 8), Python (pandas, scikit-learn, XGBoost), Power BI, DAX

## Dashboard

![Dashboard](powerbi/Dashboard.png)

## Dataset

[PaySim: Synthetic Financial Datasets For Fraud Detection](https://www.kaggle.com/datasets/ealaxi/paysim1) (Kaggle). 6,362,620 transactions, 8,213 fraud cases (0.13%). The CSV is not included because of its size.

## Project workflow

1. SQL analysis (`sql/fraud_analysis.sql`): joins, CTEs and window functions on the full dataset
2. Feature engineering and EDA (`notebooks/03_features_eda.ipynb`)
3. Modelling: Random Forest and XGBoost, evaluated on precision, recall and PR-AUC
4. Power BI dashboard with DAX measures for fraud rate, risk segments, precision and recall

## Key findings (SQL)

-  Fraud occurs only in `TRANSFER` (0.77% fraud rate) and `CASH_OUT` (0.18%). `CASH_IN`, `DEBIT` and `PAYMENT` have none.
- 97.55% of fraudulent transactions emptied the sender's account, versus 42.72% of legitimate transfers and cash-outs.
- Transactions over 1M have a 2.07% fraud rate and hold about one-third of all fraud cases.
- Fraud volume stays steady at roughly 250 to 280 cases per day, so the fraud rate spikes on low-volume days.
- A self-join to trace TRANSFER-to-CASH_OUT chains found almost no linked activity, so the models rely on transaction-level features.

## Models

Features were engineered on `TRANSFER` and `CASH_OUT` transactions (2.77M rows), with a stratified 80/20 train-test split. Results on the test set (554,082 transactions, 1,643 fraud cases):

| Model | Precision | Recall | F1 | PR-AUC | False positives | Missed fraud |
|---|---|---|---|---|---|---|
| Random Forest (14 features) | 0.9976 | 0.997 | 0.9973 | 0.9981 | 4 | 5 |
| Random Forest (12 features) | 1.0000 | 0.997 | 0.9985 | 0.9981 | 0 | 5 |
| XGBoost (12 features) | 0.9951 | 0.997 | 0.9960 | 0.9981 | 8 | 5 |

- Both models catch 1,638 of 1,643 frauds. XGBoost trained about 8x faster (0.7 vs 5.7 minutes).
- The top feature is the amount-to-balance ratio (importance 0.47), followed by the sender's old balance and the emptied-account flag.

![PR curve](models/pr_curve.png)

## Limitations

PaySim is simulated data, and its fraud follows simple rules (draining the account into an empty destination). The near-perfect scores reflect that, so real-world performance would be lower. The dashboard shows the 554,082 test-set transactions, so its rates differ slightly from the SQL results on the full dataset (for example 2.14% vs 2.07% for transactions over 1M).

## How to run

1. Download the PaySim CSV from Kaggle into `data/paysim.csv`
2. `pip install -r requirements.txt`
3. Load the data into MySQL with `notebooks/02_load_mysql.ipynb` (replace `YOUR_PASSWORD`)
4. Run the queries in `sql/fraud_analysis.sql`
5. Run `notebooks/03_features_eda.ipynb` for features, models and the prediction export