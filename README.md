# RavenStack SaaS Analytics Engineering & Revenue Intelligence Platform

[![dbt build](https://github.com/RohitK160497/ravenstack-dbt/actions/workflows/dbt-build.yml/badge.svg)](https://github.com/RohitK160497/ravenstack-dbt/actions/workflows/dbt-build.yml)

**Live dashboard:** [Tableau Public – RavenStack SaaS Revenue Intelligence](https://public.tableau.com/app/profile/rohit.khilare/viz/RavenStackSaaSRevenueIntelligence/Revenue)

An end-to-end analytics engineering project on a synthetic B2B SaaS dataset (RavenStack): raw CSVs are modelled with **dbt** into tested staging, intermediate and mart layers that answer revenue, retention and account-health questions.

**Status:** Weeks 1–5 complete. The same dbt project (12 models, 91 tests) builds on **DuckDB** locally and on **Snowflake**, with identical results; four analysis notebooks turn the marts into business recommendations, a three-page Tableau Public dashboard presents them, and an AI evaluation shows the governed layer raising answer accuracy from 80% to 100%.

📄 **[Read the findings and recommendations report →](REPORT.md)**

## Stack

| Tool | Use |
|---|---|
| dbt Core 1.12 (dbt-duckdb, dbt-snowflake) | transformations, tests, documentation, lineage |
| DuckDB | local development target (reads the CSVs in place) |
| Snowflake | cloud warehouse target (same models, same tests) |
| dbt_utils | surrogate keys, date spine, extra generic tests |
| Tableau Public | three-page dashboard (revenue, retention, risk) |
| Power BI (PBIP / TMDL) | governed semantic model with documented measures |

## Architecture

![dbt lineage graph](images/lineage_graph.png)

| Layer | Materialization | Models | Purpose |
|---|---|---|---|
| Sources | CSV read in place | 5 | raw RavenStack exports, every column read as text |
| Staging | view | `stg_ravenstack__accounts`, `__subscriptions`, `__feature_usage`, `__churn_events`, `__support_tickets` | rename, cast types, fix formats; one model per source |
| Intermediate | view | `int_subscriptions_monthly` | one row per subscription per month active at month end |
| Marts | table | `dim_date`, `dim_accounts`, `fct_mrr_monthly`, `fct_subscriptions`, `fct_support_tickets`, `mart_account_health` | analysis- and dashboard-ready tables |

## Runs on DuckDB and Snowflake

One dbt project, two targets in `profiles.yml`: `dev` (DuckDB, the default) and `snowflake`.

| | DuckDB (`dbt build`) | Snowflake (`dbt build --target snowflake`) |
|---|---|---|
| Raw data | CSVs read in place (`external_location`) | `RAVENSTACK.RAW`, loaded by `scripts/load_raw_to_snowflake.py` (stage + `COPY INTO`, all columns as text) |
| Output | local `ravenstack.duckdb` | `RAVENSTACK.ANALYTICS` |
| Result | 12 models, 91 tests pass | 12 models, 91 tests pass |

**Cross-database SQL.** Most differences are handled with portable SQL (`sum(case ...)` instead of `filter`, a range join to `dim_date` instead of `generate_series`, `percentile_cont`, `max_by`) and dbt's built-in `dbt.dateadd` / `dbt.datediff`. The two real syntax differences use `adapter.dispatch` macros in `macros/cross_database.sql`: `parse_mdy_date` (`strptime` vs `to_date`) and `iso_day_of_week` (`isodow` vs `dayofweekiso`).

**Reconciliation across platforms** (as of 2024-12-31):

| Check | DuckDB | Snowflake |
|---|---|---|
| December 2024 MRR | $10,159,608 | $10,159,608 |
| `fct_mrr_monthly` rows | 5,257 | 5,257 |
| MRR movements (new / expansion / contraction / churn / reactivation) | 2,520,665 / 8,171,641 / −524,123 / −18,507 / 9,932 | identical |
| At-risk accounts / at-risk MRR | 41 / $540,676 | 41 / $540,676 |

**Snowflake security and cost setup**

- dbt connects as a dedicated `TYPE = SERVICE` user with **key-pair authentication**; no password exists. The private key stays on the developer machine; `profiles.yml` only reads its path and the account from environment variables.
- **Least-privilege roles:** `LOADER` can create and load tables in `RAW`; `TRANSFORMER` can read `RAW` and build in `ANALYTICS`. dbt cannot modify raw data.
- **Cost guardrails:** an X-Small warehouse with 60-second auto-suspend, capped by a resource monitor that suspends it after 30 credits.

## Data issues found and how they are handled

| # | Issue | Evidence | Handling |
|---|---|---|---|
| 1 | Mixed date formats | `subscriptions` uses M/D/YYYY; the other files use ISO dates | parsed explicitly by the `parse_mdy_date` macro (`strptime` on DuckDB, `to_date` on Snowflake); strict parsing fails the build on any unexpected format |
| 2 | Mixed boolean casing | `TRUE/FALSE` and `True/False` in every file | `to_boolean` macro; unknown values become NULL and fail `not_null` tests |
| 3 | 21 duplicate `usage_id`s | each shared ID belongs to two different events (different subscriptions and dates); random 6-hex IDs predict ~19 collisions in 25,000 rows | all 25,000 rows kept; surrogate key `usage_key` added; source test warns at 1–21 duplicates and fails above 21 |
| 4 | Unreliable account `churn_flag` | flags 110 accounts, but `churn_events` covers 352; flagged and unflagged accounts have churn events at almost the same rate (68% vs 71%); all 500 accounts still hold an active subscription | renamed `is_crm_churned`, documented, never used in metrics |
| 5 | Subscription churn is consistent | subscription `churn_flag` matches `end_date` on 5,000 / 5,000 rows | revenue churn defined from billing (`end_date`); test enforces `is_churned = (end_date is not null)` |
| 6 | Trials carry $0 MRR | 778 trial subscriptions, all $0 | first version classified 60 trial→paid conversions as "reactivation" (62 → 2 after fix); `new` = first month with MRR > 0, pre-payment months labelled `trial` |
| 7 | Signup plan tier does not reflect revenue | by account signup tier, Basic accounts pay the most | revenue segmented by each subscription's own `plan_tier` (Enterprise $5,844 vs Basic $561 average MRR) |
| 8 | Satisfaction scores only 3–5 | no 1s or 2s in 1,175 scored tickets; 825 tickets unscored | "low satisfaction" = score < 4 (CSAT convention); unscored tickets stay NULL, never counted as satisfied |
| 9 | Ticket submit time has no time part | `resolution_time_hours` equals hours from midnight of the submit date to `closed_at` | custom test checks this on every closed ticket |
| 10 | Very short subscriptions | 152 subscriptions start and end within one calendar month | invisible in month-end MRR by definition; flagged `is_under_one_month` in `fct_subscriptions` |

## Key definitions

- **MRR** is a month-end snapshot: a subscription counts in a month if it started on or before the last day of the month and had not ended by then.
- **MRR movements** (per account, month over month): `new`, `expansion`, `contraction`, `churn` (MRR falls to 0), `reactivation`, `retained`, `trial`, `inactive`.
- **Gross MRR lost** = contraction + churn. Accounts hold ~10 concurrent subscriptions, so revenue is lost mainly through contraction, not full logo churn.
- **As-of date** is a project variable (`mrr_as_of_date`, default `2024-12-31`), so every "current" figure can be recomputed for another date.
- **Account health**: five rule-based flags over the last 90 days (MRR declining vs 3 months ago, usage below the 25th percentile, any escalation, any score < 4, 2+ churn events). 0 flags = healthy, 1 = watch, 2+ = at risk.

## Testing

91 tests run on every `dbt build`: keys (`unique`, `not_null`), referential integrity (`relationships`), accepted values, row-count equality between layers, and business rules (ARR = MRR × 12, end date ≥ start date). Reconciliation tests tie the layers together:

- month-end MRR in the as-of month equals the MRR of all active subscriptions;
- `fct_mrr_monthly` equals `int_subscriptions_monthly` month by month;
- the MRR bridge balances every month (opening + movements = closing);
- the sum of `dim_accounts.current_mrr` equals the fact table.

## Analysis (Week 3)

| Notebook | Question |
|---|---|
| [`01_revenue_at_risk`](analysis/01_revenue_at_risk.ipynb) | Is growth healthy, and where is revenue at risk? (MRR bridge, gross/net MRR churn, quick ratio) |
| [`02_cohort_retention`](analysis/02_cohort_retention.ipynb) | Do customers keep and grow their revenue? (logo, gross and net revenue retention by cohort) |
| [`03_churn_risk_model`](analysis/03_churn_risk_model.ipynb) | What predicts contraction, and does the health score work? (time-based logistic regression vs rules) |
| [`04_ab_test_simulation`](analysis/04_ab_test_simulation.ipynb) | Can priority support SLAs be A/B tested? (power analysis and simulation) |

The full write-up is in **[REPORT.md](REPORT.md)**. Notebooks read the marts through a read-only helper (`analysis/db.py`); install their dependencies with `pip install -r requirements-analysis.txt`.

## Dashboard (Week 4)

Published on **[Tableau Public](https://public.tableau.com/app/profile/rohit.khilare/viz/RavenStackSaaSRevenueIntelligence/Revenue)**. Each chart title states its finding.

**Revenue:** MRR grew to $10.16M, but gross MRR churn rose from 0.43% (Jul 2024) to 1.93% (Dec 2024).

![Revenue dashboard](images/dashboard_revenue.png)

**Retention:** every quarterly cohort keeps 91%+ of its starting MRR; Enterprise is 79% of the $1.18M lost to churned subscriptions.

![Retention dashboard](images/dashboard_retention.png)

**Risk:** 10 of the 15 accounts with the highest model-expected 3-month loss look "healthy" under the rule flags; ticket priority barely changes first-response time (86–91 min).

![Risk dashboard](images/dashboard_risk.png)

The dashboard reads the CSVs in `tableau/`, produced from the marts by `python scripts/export_for_tableau.py`. The packaged workbook is `tableau/ravenstack_dashboard.twbx` (opens in the free Tableau Public desktop app).

## Power BI semantic model (PBIP)

The same metric definitions also live in a governed **Power BI semantic model**, saved as a Power BI Project ([`powerbi/`](powerbi)) so the model is plain-text TMDL in git:

- **Star schema:** `Accounts` dimension; `MRR Monthly`, `Subscriptions` and `Support Tickets` facts; a marked `Date` table; auto date/time off.
- **26 measures with descriptions** that match the dbt definitions (Month-End MRR, Gross MRR Churn %, Quick Ratio, At-Risk MRR %, and others), grouped in display folders.
- **Verified:** a DAX query checks 20 measures against the evaluation answer key, and all 20 match.

See [`powerbi/README.md`](powerbi/README.md) for the model and how to open it.

## AI evaluation: governed vs raw data (Week 5)

Can an AI assistant answer business questions correctly, and does a governed dbt layer help? I wrote **30 business questions** with **verified SQL answers** computed from the tested marts, then had the same model (Claude Opus 5.5 in Claude Code) answer all 30 under two conditions:

| Condition | What the AI could see |
|---|---|
| **Raw** | Only the 5 source CSVs: no definitions, no models |
| **Governed** | The dbt project through the [dbt MCP server](https://github.com/dbt-labs/dbt-mcp): documented models, tested marts and lineage |

The AI saw only the question text. The answer key was moved out of the project during the runs, and each run started in its own folder.

| Condition | Correct | Accuracy | Wrong | Declined | Invented numbers |
|---|---|---|---|---|---|
| Raw CSVs | 24 / 30 | **80%** | 1 | 5 | 0 |
| Governed (dbt MCP) | 30 / 30 | **100%** | 0 | 0 | 0 |

**Where governance mattered (6 questions):**
- **Account risk (Q17–Q21):** with raw data the AI correctly declined, because nothing defines "at risk". With the governed layer it used the documented health rules in `mart_account_health` and answered all five.
- **Gross MRR churn (Q09):** with raw data the AI chose its own definition and reported **6.79%**; the governed definition gives **1.93%**, so the raw answer was 3.5x too high.

**What both conditions got right:** neither invented a figure for the three unanswerable questions (CAC, a June 2025 forecast, gross margin), and both flagged the unreliable CRM churn flag (22% flagged, but all 110 accounts still paying).

**Limitations:** one run per condition with one model; all 30 questions in a single session; I wrote the questions, so they reflect what this project defines. Text answers are graded by keyword rules (see `score_runs.py`); Q10 is credited to the raw run because it named the right month, even though it used its own churn definition.

**Files:** [`questions.yml`](evaluation/questions.yml) (questions, SQL, definitions, traps) · [`answer_key.csv`](evaluation/answer_key.csv) · [`eval_prompt.txt`](evaluation/eval_prompt.txt) (exact prompt) · [`runs/`](evaluation/runs) (both answer files) · [`results.csv`](evaluation/results.csv) (per-question grades) · [`mcp.example.json`](evaluation/mcp.example.json) (dbt MCP config).

**Reproduce:** `dbt build`, then `python evaluation/build_answer_key.py`; run the prompt in Claude Code with and without `mcp.example.json` (paths filled in); save each `answers.csv` to `evaluation/runs/<condition>_answers.csv`; then `python evaluation/score_runs.py`.

## Early findings (Week 1)

- **MRR is $10.16M in December 2024** ($121.9M ARR), built from zero in January 2023: +$8.17M expansion, +$2.52M new, +$9.9K reactivation, −$524K contraction, −$18.5K churn.
- **Growth is expansion-led.** Existing accounts adding subscriptions drove 3× more MRR than new customers.
- **Only 2 accounts fully churned in 24 months**; churn shows up as contraction instead.
- **Subscription tier sets price, not usage.** Enterprise subscriptions pay ~10× Basic but show the same usage (~5 events per subscription).
- **Support priority does not change handling.** Urgent tickets wait 86 minutes for a first response and 34.6 hours for resolution, about the same as low-priority tickets.
- **41 accounts (8%) are at risk, holding $540,676 MRR (5.3%).** At-risk accounts are smaller than average (~$13.2K vs ~$20.3K MRR).

RavenStack is a synthetic dataset, so some patterns (for example the independence of the CRM churn flag) likely come from how it was generated. The handling above is what the same evidence would call for in a real company.

## How to run

Requires Python 3.10–3.12 and Git.

**Locally on DuckDB** (no accounts or credentials needed):

```powershell
git clone https://github.com/RohitK160497/ravenstack-dbt.git
cd ravenstack-dbt
python -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install -r requirements.txt
cd ravenstack
dbt deps
dbt build
dbt docs generate
dbt docs serve --port 8080
```

**On Snowflake** (optional):

1. Generate a key pair: `python scripts/generate_snowflake_keypair.py` (writes to `~/.snowflake/`, outside the repo).
2. In Snowflake, create the warehouse, database, schemas, `LOADER` / `TRANSFORMER` roles and a `TYPE = SERVICE` user with the public key.
3. Set `SNOWFLAKE_ACCOUNT` and `SNOWFLAKE_PRIVATE_KEY_PATH` as environment variables.
4. Load the raw data: `python scripts/load_raw_to_snowflake.py`
5. Build: `dbt build --target snowflake`

## Roadmap

- ~~**Week 2:** run the same project on Snowflake~~ ✅ done; dbt Fundamentals course completed (see below).
- ~~**Week 3:** revenue at risk, cohort retention, churn-risk model, simulated A/B test, recommendations report~~ ✅ done.
- ~~**Week 4:** Tableau Public dashboard and final README~~ ✅ done.
- ~~**CI:** GitHub Actions runs `dbt deps` + `dbt build` (DuckDB, all 103 nodes) on every push and pull request~~ ✅ done ([workflow](.github/workflows/dbt-build.yml)).
- ~~**Learning:** dbt Fundamentals course (dbt Labs)~~ ✅ completed.
- ~~**Week 5:** AI evaluation, governed (dbt MCP) vs raw data, 30 questions with a verified answer key~~ ✅ done: 100% vs 80%.
- ~~**Power BI semantic model:** 26 governed measures in PBIP/TMDL, verified against the answer key~~ ✅ done.
