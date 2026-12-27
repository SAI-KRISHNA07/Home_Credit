# Data Dictionary

Covers **only the columns planned for use** across the four in-scope DuckDB tables in `home_credit.duckdb`. Every column name and DuckDB type is verified directly via `DESCRIBE` (2026-12-21), and every count/quirk comes from [logs/profile_output.txt](file:///c:/Users/akhil/Downloads/Home%20Credit/logs/profile_output.txt) (`sql/01_profile.sql`, `2026-12-22 04:26:35` + `Q5.5` sync `D-17`).

> **Scope guard:** `bureau_balance`, `credit_card_balance`, and `POS_CASH_balance` are out of scope and not loaded. `CODE_GENDER` is listed solely to document its profiling check and **explicit exclusion from recommendations**.

---

## 1. `application_train` (`307,511` rows — baseline, 1 row per `SK_ID_CURR`)

All rows represent **already-approved and funded loans** (selection bias: rejected applicants have no outcome).

| Column | DuckDB Type | Meaning | NULLs (`%`) | Verified Quirks / Handling |
|---|---|---|---:|---|
| `SK_ID_CURR` | `BIGINT` | Unique applicant / loan ID (primary key) | `0` (`0.00%`) | `307,511` distinct, `0` duplicates. Baseline for all join assertions. |
| `TARGET` | `BIGINT` | Repayment outcome (`1` = default, `0` = non-default) | `0` (`0.00%`) | `24,825` ones (`8.0729%`), `282,686` zeros (`91.9271%`). |
| `NAME_CONTRACT_TYPE` | `VARCHAR` | Loan product type | `0` (`0.00%`) | `Cash loans` (`278,232`), `Revolving loans` (`29,279`). Clean. |
| `AMT_INCOME_TOTAL` | `DOUBLE` | Applicant stated income | `0` (`0.00%`) | Extreme right skew: min `25,650`, median `147,150`, p99 `472,500`, max **`117,000,000`** (`SK_ID_CURR = 114967`, `TARGET = 1`). Heavy clustering at round numbers (`135,000`, `225,000`). Use `QUANTILE_CONT` cut-points (`99k / 135k / 162k / 225k`) and label as **"income bands from quintile cut-points"**, not equal fifths. |
| `AMT_CREDIT` | `DOUBLE` | Credit amount of the loan | `0` (`0.00%`) | Range `45,000`–`4,050,000`; median `513,531`. |
| `AMT_ANNUITY` | `DOUBLE` | Loan annuity payment | `12` (`0.0039%`) | Range `1,615.5`–`258,025.5`; median `24,903`. |
| `DAYS_BIRTH` | `BIGINT` | Client age in days relative to application | `0` (`0.00%`) | Negative day counts. Convert via `AGE_YEARS = -DAYS_BIRTH / 365.25` (range `20.50`–`69.07` years). Group into 10-year half-open bands. |
| `DAYS_EMPLOYED` | `BIGINT` | Days employed relative to application | `0` (`0.00%`) | Negative day counts normally (`-17,912` to `0`). **Placeholder `365243`** on **`55,374` rows (`18.01%`)**, all `Pensioner` (`55,352`) or `Unemployed` (`22`), `5.3996%` default rate vs. `8.6596%` for normal negative (`252,135`). `2` rows equal `0` (`1` default = `50.00%`, tiny sample). Rule: set `365243` to `NULL` + flag + own segment. |
| `NAME_INCOME_TYPE` | `VARCHAR` | Income source category | `0` (`0.00%`) | 8 categories; rare ones: `Unemployed` (`22`), `Student` (`18`), `Businessman` (`10`), `Maternity leave` (`5`). Flag small counts. |
| `NAME_EDUCATION_TYPE` | `VARCHAR` | Highest education level | `0` (`0.00%`) | 5 categories; `Academic degree` is small (`164`). |
| `NAME_FAMILY_STATUS` | `VARCHAR` | Family / marital status | `0` (`0.00%`) | Junk value `Unknown` (`2` rows). Keep visible, do not merge silently. |
| `NAME_HOUSING_TYPE` | `VARCHAR` | Housing situation | `0` (`0.00%`) | 6 categories; smallest `Co-op apartment` (`1,122`). |
| `OCCUPATION_TYPE` | `VARCHAR` | Applicant occupation | `96,391` (`31.35%`) | High NULL share; keep missing as its own category if segmented. |
| `ORGANIZATION_TYPE` | `VARCHAR` | Employer organization type | `0` (`0.00%`) | Contains **`XNA`** (`55,374` rows — verified **exact 1:1 overlap** with `DAYS_EMPLOYED = 365243`: `0` mismatches) and `Other` (`16,683`). |
| `FLAG_OWN_CAR` | `VARCHAR` | Car ownership flag (`Y`/`N`) | `0` (`0.00%`) | Clean (`N`: `202,924`; `Y`: `104,587`). |
| `FLAG_OWN_REALTY` | `VARCHAR` | House/flat ownership flag (`Y`/`N`) | `0` (`0.00%`) | Clean (`Y`: `213,312`; `N`: `94,199`). |
| `CODE_GENDER` | `VARCHAR` | Gender *(protected attribute)* | `0` (`0.00%`) | **`XNA`** on `4` rows. **Excluded from all recommendations and policy rules** (`AGENTS.md`). |

---

## 2. `bureau` (`1,716,428` rows — many per `SK_ID_CURR`, `305,811` distinct applicants)

External credit-bureau records reported prior to application. Coverage vs. `application_train`: **`263,491` matched**, **`44,020` no bureau file (`14.3%`)**, **`42,320` non-train IDs** (`application_test`, excluded).

| Column | DuckDB Type | Meaning | NULLs (`%`) | Verified Quirks / Handling |
|---|---|---|---:|---|
| `SK_ID_BUREAU` | `BIGINT` | Unique bureau record ID (primary key) | `0` (`0.00%`) | `1,716,428` distinct, `0` duplicates. |
| `SK_ID_CURR` | `BIGINT` | Applicant ID (foreign key) | `0` (`0.00%`) | Median `4`, p95 `14`, max `116` rows per train applicant (fan-out risk — aggregate before joining). |
| `CREDIT_ACTIVE` | `VARCHAR` | Status of external credit | `0` (`0.00%`) | `Closed` (`1,079,273`), `Active` (`630,607`), `Sold` (`6,527`), `Bad debt` (`21`). |
| `CREDIT_CURRENCY` | `VARCHAR` | Currency of bureau credit | `0` (`0.00%`) | 4 currencies; `99.92%` is `currency 1` (`1,715,020`). |
| `CREDIT_TYPE` | `VARCHAR` | Type of bureau credit | `0` (`0.00%`) | 15 categories incl. `Unknown type of loan` (`555`) and single-row types. |
| `DAYS_CREDIT` | `BIGINT` | Days before application credit was opened | `0` (`0.00%`) | Negative/zero (`-2,922` to `0`, median `-987`). |
| `CREDIT_DAY_OVERDUE` | `BIGINT` | **Days past due at application time** | `0` (`0.00%`) | **Primary overdue field.** `4,217` rows `> 0` (`0.25%`); flags **`3,397` train applicants (`1.10%`)**. Non-flagged file holders (`260,094`) are **`file_not_currently_overdue`** (NOT "never overdue"). |
| `AMT_CREDIT_SUM_OVERDUE` | `DOUBLE` | Current amount overdue on bureau credit | `0` (`0.00%`) | **Sensitivity check #1.** `4,158` rows `> 0` (`0.24%`); flags `3,334` train applicants (`16.1968%` default rate). |
| `AMT_CREDIT_MAX_OVERDUE` | `DOUBLE` | Historical max amount overdue | **`1,124,488` (`65.51%`)** | **Sensitivity check #2.** **`NULL` = unknown, NOT zero.** `121,290` rows `> 0` (`20.49%` of `591,940` non-NULL); flags `70,440` train applicants (`9.4960%`). Keep **`79,605` all-NULL applicants (`7.4681%`)** as separate `file_max_overdue_unknown` bucket. Max `115,987,185`. |
| `CNT_CREDIT_PROLONG` | `BIGINT` | Times credit was prolonged | `0` (`0.00%`) | `9,114` rows `> 0` (`0.53%`), max `9`. |
| `AMT_CREDIT_SUM` | `DOUBLE` | Total credit amount of bureau record | `13` (`0.0008%`) | Median `125,518.5`, max `585,000,000`. |

---

## 3. `previous_application` (`1,670,214` rows — many per `SK_ID_CURR`, `338,857` distinct applicants)

Earlier Home Credit loan applications and decision outcomes (no repayment outcome inside this table). Coverage vs. `application_train`: **`291,057` matched**, **`16,454` no previous application (`5.4%`)**, **`47,800` non-train IDs**.

| Column | DuckDB Type | Meaning | NULLs (`%`) | Verified Quirks / Handling |
|---|---|---|---:|---|
| `SK_ID_PREV` | `BIGINT` | Unique previous application ID (primary key) | `0` (`0.00%`) | `1,670,214` distinct, `0` duplicates. |
| `SK_ID_CURR` | `BIGINT` | Applicant ID (foreign key) | `0` (`0.00%`) | Median `4`, p95 `13`, max `73` rows per train applicant (fan-out risk — aggregate before joining). |
| `NAME_CONTRACT_STATUS` | `VARCHAR` | Outcome of previous application | `0` (`0.00%`) | `Approved` (`1,036,781`), `Canceled` (`316,319`), `Refused` (`290,678`), `Unused offer` (`26,436`). Keep `no_previous_application` separate from `has_prev_no_refusal`. |
| `NAME_CONTRACT_TYPE` | `VARCHAR` | Product type of previous application | `0` (`0.00%`) | Contains **`XNA`** (`346` rows). |
| `CODE_REJECT_REASON` | `VARCHAR` | Reason for refusal (if refused) | `0` (`0.00%`) | Contains **`XAP`** (`1,353,093`, not applicable) and **`XNA`** (`5,244`). |
| `NAME_CLIENT_TYPE` | `VARCHAR` | New vs. repeat client at time of previous app | `0` (`0.00%`) | Contains **`XNA`** (`1,941` rows). |
| `DAYS_DECISION` | `BIGINT` | Days before current app decision was made | `0` (`0.00%`) | Negative (`-2,922` to `-1`); `0` occurrences of `365243`. |
| `AMT_APPLICATION` | `DOUBLE` | Amount requested | `0` (`0.00%`) | Clean (0 NULLs). |
| `AMT_CREDIT` | `DOUBLE` | Final approved credit amount | `1` (`0.0001%`) | Essentially complete. |
| `AMT_ANNUITY` | `DOUBLE` | Annuity of previous loan | `372,235` (`22.29%`) | Typically NULL for non-approved/revolving records. |
| `CNT_PAYMENT` | `DOUBLE` | Term (number of payments) | `372,230` (`22.29%`) | Same pattern as `AMT_ANNUITY`. |
| `DAYS_FIRST_DRAWING`, `DAYS_FIRST_DUE`, `DAYS_LAST_DUE_1ST_VERSION`, `DAYS_LAST_DUE`, `DAYS_TERMINATION` | `DOUBLE` | Previous loan lifecycle dates (relative days) | `673,065` (`40.30%`) each | **Sentinel `365243`** present in all five (`934,444`; `40,645`; `93,864`; `211,221`; `225,913`). `DAYS_LAST_DUE_1ST_VERSION` also has positive future dates up to `2,389`. Set `365243` to `NULL` + flag if used. |

---

## 4. `installments_payments` (`13,605,401` raw rows → `12,861,994` collapsed installments)

Repayment history for previous Home Credit loans. Coverage vs. `application_train`: **`291,643` matched**, **`15,868` no installment history (`5.2%`)**, **`47,944` non-train IDs**. *(Note: `291,643 > 291,057` — some applicants appear in `installments_payments` without appearing in `previous_application`.)*

| Column | DuckDB Type | Meaning | NULLs (`%`) | Verified Quirks / Handling |
|---|---|---|---:|---|
| `SK_ID_PREV` | `BIGINT` | Previous loan ID | `0` (`0.00%`) | Part of collapsed installment key **`(SK_ID_PREV, NUM_INSTALMENT_NUMBER)`**. |
| `NUM_INSTALMENT_NUMBER` | `BIGINT` | Installment sequence number within loan | `0` (`0.00%`) | Together with `SK_ID_PREV`: `12,861,994` distinct keys, **`730,634` duplicate groups** (`0` exact 7-column copies; `640,737` same-version split payments, `89,882` multi-version, `15` NULL-containing). |
| `NUM_INSTALMENT_VERSION` | `DOUBLE` | Schedule version (**among matched rows**, `0` = revolving loans) | `0` (`0.00%`) | *Source:* `HomeCredit_columns_description.csv` is **not present** in this repo; checked by joining `installments_payments` to `previous_application` on `SK_ID_PREV` — **among matched rows**, 100% of `version = 0` (`2,994,511`) are `Revolving loans`, and 100% of `version > 0` are `Consumer loans` (`5,581,818`) or `Cash loans` (`3,778,246`). **However, `1,087,987` of `version = 0` rows (`26.6%`) and `162,839` of `version > 0` rows have NO match in `previous_application`** (`1,250,826` unmatched rows total) — so **never filter `installments_payments` through `previous_application`**. **Critical trap:** on `89,593 / 89,594` same-payment multi-version pairs, `AMT_INSTALMENT` is split across versions while `AMT_PAYMENT` is repeated on both rows. Use the materialized `installments_collapsed` table built in `sql/02_applicant_base.sql` (two-step version-aware collapse, `docs/metric_definitions.md` §5). |
| `SK_ID_CURR` | `BIGINT` | Applicant ID (foreign key) | `0` (`0.00%`) | Median `25`, p95 `130`, max `372` raw rows per train applicant (severe fan-out risk — aggregate before joining). |
| `DAYS_INSTALMENT` | `DOUBLE` | Scheduled due date (relative days) | `0` (`0.00%`) | Negative (`-2,922` to `-1`). `303` multi-key groups differ in due date; collapse uses `MIN(DAYS_INSTALMENT)`. |
| `DAYS_ENTRY_PAYMENT` | `DOUBLE` | Actual payment entry date (relative days) | `2,905` (`0.0214%`) | Always NULL together with `AMT_PAYMENT` (`2,890` all-NULL collapsed installments, `1` mixed key; **`1,075` train applicants default at `18.1395%`** vs. `8.1499%`). Keep flagged and report both ways; **never convert to 0**. |
| `AMT_INSTALMENT` | `DOUBLE` | Scheduled installment amount | `0` (`0.00%`) | `264` collapsed installments equal `0` (`290` raw rows) — excluded from share-late denominator. Sum across distinct versions in collapse. |
| `AMT_PAYMENT` | `DOUBLE` | Amount actually paid on row | `2,905` (`0.0214%`) | Always NULL together with `DAYS_ENTRY_PAYMENT`. Row-level `AMT_PAYMENT < AMT_INSTALMENT` is misleading (`1.3M` split-payment rows vs. **`2,934`** true short-paid collapsed installments). |
