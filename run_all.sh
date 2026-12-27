#!/usr/bin/env bash
# End-to-end reproducible runner for Home Credit Portfolio Health Analysis.
# Prerequisites: Python 3.10+, duckdb, pandas, matplotlib, and the 4 Kaggle CSVs
# placed in data/ (application_train.csv, bureau.csv, previous_application.csv,
# installments_payments.csv).
set -euo pipefail

cd "$(dirname "$0")"

python run_00_load.py
python run_01_profile.py
python run_02_applicant_base.py
python run_05_pandas_dpd_check.py
python run_05_installments_agg.py
python run_06_analysis_q1_q4.py
python run_07_reconcile_q1_q4.py
python build_charts.py

echo "Pipeline complete. Outputs: home_credit.duckdb, logs/*, docs/charts/*.png"
