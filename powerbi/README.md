# RavenStack Power BI semantic model (PBIP)

A governed Power BI semantic model on the dbt marts, saved as a **Power BI Project (PBIP)** so the model is plain text (TMDL) and reviewable in git.

## Model

Star schema built from the mart exports in `tableau/`:

| Table | Source | Role |
|---|---|---|
| `Accounts` | `accounts.csv` (500) | dimension: industry, health status, risk flags, model risk score |
| `MRR Monthly` | `mrr_monthly.csv` (5,257) | fact: month-end MRR and MRR movements |
| `Subscriptions` | `subscriptions.csv` (5,000) | fact: plan tier, churned subscriptions |
| `Support Tickets` | `support_tickets.csv` (2,000) | fact: response times, CSAT, escalations |
| `Date` | DAX `CALENDAR` 2023-01-01 to 2024-12-31 | marked date table |

Relationships: each fact table to `Accounts` on `account_id` (many-to-one), and `MRR Monthly[month_start]`, `Support Tickets[submitted_date]` and `Subscriptions[start_date]` to `Date[Date]`. Auto date/time is off, so there are no hidden date tables.

## Governed measures (26)

Every measure has a description that states its definition, matching the dbt models. Display folders: Revenue, MRR Movements, Churn, Customers, Accounts, Account Health, Support.

Key definitions: **Month-End MRR** (latest month in context; trials count as 0), **Gross MRR Churn %** = (contraction + churned MRR) / opening MRR, **At-Risk Accounts** = 2 or more of 5 documented risk flags, **Fully Churned Accounts** = accounts that went from paying to 0 (not the unreliable CRM flag).

## Verification

`RavenStack.SemanticModel/DAXQueries/Query 1.dax` evaluates 20 measures; all 20 match [`evaluation/answer_key.csv`](../evaluation/answer_key.csv) (for example Month-End MRR 10,159,608, Gross MRR churn Dec 2024 0.019263, At-Risk MRR 540,676).

The measures were added with the TMDL script in `RavenStack.SemanticModel/TMDLScripts/Script 1.tmdl`.

## Open it

1. Open `RavenStack.pbip` in Power BI Desktop (free).
2. Transform data → Edit parameters → set `DataFolder` to your clone's `tableau\` folder (with trailing backslash), then Refresh.
