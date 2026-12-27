-- 00_load.sql
-- Loads the four in-scope tables from data/*.csv into DuckDB.
-- Executed by run_00_load.py, which creates home_credit.duckdb in the repo
-- root, prints row counts and key-uniqueness checks, and appends the
-- baseline to logs/reconciliation_log.md.
--
-- Scope guard: only these four tables are loaded. bureau_balance (~27M rows),
-- credit_card_balance and POS_CASH_balance are out of scope
-- (01_Project_Master_Brief.md, section 4.1).
--
-- Rerunnable: CREATE OR REPLACE rebuilds the tables in place.
-- CSV paths are relative to the repo root; the runner chdirs there first.

CREATE OR REPLACE TABLE application_train AS
SELECT * FROM read_csv_auto('data/application_train.csv', header = true);

-- One row per prior bureau record; many rows per SK_ID_CURR.
CREATE OR REPLACE TABLE bureau AS
SELECT * FROM read_csv_auto('data/bureau.csv', header = true);

-- One row per previous application; many rows per SK_ID_CURR.
CREATE OR REPLACE TABLE previous_application AS
SELECT * FROM read_csv_auto('data/previous_application.csv', header = true);

-- One row per installment of a previous loan; many rows per SK_ID_CURR
-- (natural key: SK_ID_PREV + NUM_INSTALMENT_NUMBER).
CREATE OR REPLACE TABLE installments_payments AS
SELECT * FROM read_csv_auto('data/installments_payments.csv', header = true);