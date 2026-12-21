# RavenStack SaaS Analytics Engineering & Revenue Intelligence Platform

An end-to-end analytics engineering project on a synthetic B2B SaaS dataset (RavenStack): raw CSVs are modelled with **dbt** into tested staging, intermediate and mart layers that answer revenue, retention and account-health questions.

**Status:** Week 1 complete (dbt + DuckDB pipeline, 12 models, 91 tests). Weeks 2–4 are in progress (see [Roadmap](#roadmap)).

## Stack

| Tool | Use |
|---|---|
| dbt Core 1.12 + dbt-duckdb | transformations, tests, documentation, lineage |
| DuckDB | local analytical database (reads the CSVs in place) |
| dbt_utils | surrogate keys, date spine, extra generic tests |
| Snowflake (Week 2) | same project on a cloud warehouse |
| Tableau Public (Week 4) | dashboard |

## Architecture

![dbt lineage graph](images/lineage_graph.png)

| Layer | Materialization | Models | Purpose |
|---|---|---|---|
| Sources | CSV read in place | 5 | raw RavenStack exports, every column read as text |
| Staging | view | `stg_ravenstack__accounts`, `__subscriptions`, `__feature_usage`, `__churn_events`, `__support_tickets` | rename, cast types, fix formats; one model per source |
| Intermediate | view | `int_subscriptions_monthly` | one row per subscription per month active at month end |
| Marts | table | `dim_date`, `dim_accounts`, `fct_mrr_monthly`, `fct_subscriptions`, `fct_support_tickets`, `mart_account_health` | analysis- and dashboard-ready tables |

## Data issues found and how they are handled

| # | Issue | Evidence | Handling |
|---|---|---|---|
| 1 | Mixed date formats | `subscriptions` uses M/D/YYYY; the other files use ISO dates | parsed explicitly with `strptime`; strict parsing fails the build on any unexpected format |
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

```powershell
git clone <this-repo-url>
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

`profiles.yml` is inside the project and points to a local DuckDB file, so no credentials are needed.

## Roadmap

- **Week 2:** run the same project on the Snowflake free trial; dbt Fundamentals course.
- **Week 3:** MRR and revenue at risk, cohort retention, churn-risk scoring vs the rule-based health flags, a simulated A/B test, and a business recommendations report.
- **Week 4:** Tableau Public dashboard and final README.
