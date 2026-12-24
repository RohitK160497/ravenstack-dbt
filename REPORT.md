# RavenStack: Revenue Findings and Recommendations

**Data as of:** 31 December 2024 · **Scope:** 500 accounts, 5,000 subscriptions, 25,000 usage events, 2,000 support tickets, 600 churn events (Jan 2023 – Dec 2024)
**Built with:** dbt models (12 models, 91 tests, identical results on DuckDB and Snowflake) and four analysis notebooks in [`analysis/`](analysis/).

> RavenStack is a synthetic dataset. Some patterns (for example net revenue retention of 450–680%) are far outside what real SaaS companies report and are flagged as such below. The reasoning and recommendations are what the same evidence would call for in a real company.

## Executive summary

1. **Revenue is growing fast, but the loss rate is rising faster.** MRR reached **$10.16M** in December 2024 (+18–20% per month, driven by expansion), while gross MRR churn rose from **0.43% to 1.93%** per month in six months.
2. **Customers rarely leave; add-on subscriptions do.** Logo retention is ~100% and customers keep 92–100% of their starting revenue. The revenue that ends is mostly subscriptions added after the first purchase, and **78% of lost MRR came from Enterprise subscriptions**.
3. **The current account health score does not work.** It predicts contraction worse than chance (ROC AUC 0.48) and points customer success at small accounts, while the evidence shows **large, multi-subscription accounts** are the ones that lose revenue.
4. **Support prioritisation is not happening.** Urgent tickets wait as long as low-priority ones (first response 86 vs 91 minutes; resolution 34.6 vs 36.3 hours).
5. **Expected MRR loss over the next three months is about $464K.** A simple risk ranking finds accounts that contract at **1.85× the average rate**.

### Recommended actions

| # | Action | Owner | Expected effect |
|---|---|---|---|
| 1 | Track **gross MRR churn** monthly as a headline KPI, next to growth | Finance / RevOps | early warning on the rising loss rate |
| 2 | Add **renewal tracking for add-on and Enterprise subscriptions** | Customer Success | protect the 78% of lost MRR that comes from Enterprise |
| 3 | **Retire the rule-based health score**; rank accounts by exposure (MRR, subscription count) and support-ticket volume | Customer Success / Analytics | top 10% contract at 1.85× the average rate |
| 4 | **Roll out priority-based support SLAs** and monitor before/after | Support | fix a process where priority currently changes nothing |
| 5 | **Raise the CSAT survey response rate** above 59% | Support | make customer-facing metrics measurable |
| 6 | Fix the **data issues** that mislead reporting (CRM churn flag, signup tier, trial handling) | Data / RevOps | trustworthy KPIs |

## Findings

Each finding follows the same structure: **question → analysis → result → implication → action**.

### 1. Is revenue growth healthy?

- **Analysis:** monthly MRR bridge (opening MRR + new + expansion + reactivation − contraction − churn = closing MRR), reconciled by a dbt test every month. Notebook: [`01_revenue_at_risk`](analysis/01_revenue_at_risk.ipynb).
- **Result:**
  - MRR grew from zero in January 2023 to **$10,159,608** in December 2024 ($121.9M ARR): +$8.17M expansion, +$2.52M new, +$9.9K reactivation, −$524K contraction, −$18.5K churn.
  - Growth is **18–20% per month** and accelerating; most of each month's gain is expansion from existing accounts.
  - **Gross MRR churn quadrupled** in six months (0.43% → 1.93%) and the **quick ratio fell from 41.9 to 11.4**.
  - Net MRR churn of about −14% per month implies the existing base grows ~5× a year, which is unrealistic and a feature of the synthetic data.
- **Implication:** the headline growth hides a loss rate that is rising faster than the revenue base. A quick ratio of 11 is still strong, but the trend is what matters.
- **Action:** report gross MRR churn and the quick ratio monthly alongside growth, and investigate any month where gross churn rises again.

### 2. Where is revenue being lost?

- **Analysis:** cohort retention by quarter of first payment (logo retention, gross and net revenue retention), and lost MRR by subscription tier. Notebooks: [`02_cohort_retention`](analysis/02_cohort_retention.ipynb), [`01_revenue_at_risk`](analysis/01_revenue_at_risk.ipynb).
- **Result:**
  - **Logo retention is ~100%** in every cohort; only 2 accounts fully churned in 24 months.
  - **Gross revenue retention stays at 92–100%**: customers keep almost all of the revenue they started with.
  - Since gross MRR churn is rising while starting revenue is preserved, **the revenue that ends is mostly expansion revenue**, i.e. subscriptions added after the first purchase.
  - **78% of lost MRR ($926K of $1.18M) came from Enterprise subscriptions**, although end rates are similar across tiers (7–12%), because Enterprise subscriptions cost ~10× more (average $5,844 vs $561 MRR for Basic).
  - New customers start larger every quarter (average starting MRR $2.0K in 2023 Q1 → $11.7K in 2024 Q4), and newer cohorts do not retain worse.
- **Implication:** "is the customer still active?" is the wrong question here. Revenue risk sits in individual add-on subscriptions, especially Enterprise ones.
- **Action:** track renewal dates and usage of add-on and Enterprise subscriptions; give customer success a renewal list, not only an account health list.

### 3. Does the current health score identify accounts at risk?

- **Analysis:** the five rule-based flags in `mart_account_health` (declining MRR, low usage, escalation, low CSAT, repeat churn events) were recomputed at every month-end and tested against what actually happened in the following three months. Notebook: [`03_churn_risk_model`](analysis/03_churn_risk_model.ipynb).
- **Result:**
  - Today the rules mark **41 accounts (8%) at risk, holding $540,676 MRR (5.3%)**, mostly small accounts.
  - Tested out of time, the rules **predict contraction worse than chance** (ROC AUC 0.48); the 10% of accounts with the most flags contracted *less* often than average (11.7% vs 13.3%).
  - The small-account bias comes from the **low-usage flag, which counts total usage events**: accounts with fewer subscriptions naturally log fewer events. Once usage is measured per subscription and size is controlled for, usage has no significant effect (odds ratio 0.81, 95% CI 0.60–1.11).
- **Implication:** the health score sends customer success to the wrong accounts. Only 3 of the 41 rule-based at-risk accounts are among the model's top 100 riskiest, and 81 of those 100 are rated "healthy".
- **Action:** retire the current health score and replace it with the evidence-based ranking in finding 4.

### 4. What actually predicts revenue contraction?

- **Analysis:** logistic regression on monthly account snapshots (Jul 2023 – Dec 2024), predicting contraction in the next three months, using only information available at each snapshot. Trained on Jul 2023 – Mar 2024, tested on Jun – Sep 2024 (time-based split with a two-month gap). Notebook: [`03_churn_risk_model`](analysis/03_churn_risk_model.ipynb).
- **Result:**

  | Method | ROC AUC | Contraction rate in top 10% | Lift |
  |---|---|---|---|
  | Rule-based flags | 0.48 | 11.7% | 0.88× |
  | **Subscription count only** | **0.63** | **24.7%** | **1.85×** |
  | Full logistic regression (11 features) | 0.60 | 22.7% | 1.70× |

  - **Account size drives risk**: MRR (odds ratio 1.38 per standard deviation) and subscription count. Each subscription has a similar chance of ending, so accounts with more subscriptions lose revenue more often.
  - **Support ticket volume is the only behavioural signal** that matters (odds ratio 1.25); CSAT, escalations, error rates and churn history show no effect.
  - The full model does not beat the one-feature baseline out of time: extra features added noise.
  - When an account contracts it loses **20.4%** of its MRR on average; **expected MRR loss over the next three months is $463,703**.
- **Implication:** in this data, revenue loss is mainly a matter of exposure, not visible customer behaviour. A simple, explainable ranking is as good as a complex model.
- **Action:** rank accounts by MRR and subscription count, flag rising ticket volume, and review the top 10% each month (risk scores in [`analysis/outputs/churn_risk_scores.csv`](analysis/outputs/churn_risk_scores.csv)). Next step: model risk per subscription (renewal level), which removes the exposure effect.

### 5. Is support prioritisation working?

- **Analysis:** response time, resolution time, CSAT and escalation rate by ticket priority (`fct_support_tickets`). Notebook: [`01_revenue_at_risk`](analysis/01_revenue_at_risk.ipynb) and the dbt exploration.
- **Result:** urgent tickets get a first response in **86 minutes** and are resolved in **34.6 hours**; low-priority tickets take **91 minutes** and **36.3 hours**. CSAT (3.97 vs 4.02) and escalation rates (4.5% vs 4.7%) are also the same.
- **Implication:** priority is recorded but not acted on. Combined with finding 4 (ticket volume signals risk), urgent issues at large accounts wait as long as minor ones.
- **Action:** introduce priority-based SLAs (see finding 6 for how to measure the change).

### 6. Can we A/B test priority SLAs?

- **Analysis:** power analysis on real ticket volumes (Jul – Dec 2024) and a **simulated** experiment. Notebook: [`04_ab_test_simulation`](analysis/04_ab_test_simulation.ipynb).
- **Result:**
  - Volume is low: **43.5 high/urgent tickets per month**, only 25.2 with a CSAT score. Today 38.3% are resolved within 24 hours and 31.1% of scored tickets have low satisfaction.
  - Detecting a 5-point improvement would take **70–102 months**; a 15-point improvement **8–10 months**.
  - **Revenue impact cannot be A/B tested**: a 3-point reduction in contraction needs 1,809 accounts per group; RavenStack has 500 in total.
  - In a simulated test with a true +10-point effect, the readout was +9.4 points (95% CI +2.4 to +16.3, p = 0.009); across 2,000 simulations the design detected the effect 79.8% of the time and produced a false win in 5.4% of no-effect tests.
- **Implication:** at RavenStack's size, only large effects on operational metrics are testable, and revenue effects are not testable at all.
- **Action:** roll out priority SLAs as a low-risk fix and compare before/after against low/medium-priority tickets (resolution within 24 hours as the primary metric; low/medium resolution time as a guardrail). If a formal test is required, design it for a ≥15-point effect over ~8 months, randomise by account and fix the sample size in advance. Raise the CSAT response rate (59%) so customer-facing metrics become measurable.

### 7. Which data issues would mislead decisions?

- **Analysis:** profiling and dbt tests during modelling (see the [README](README.md#data-issues-found-and-how-they-are-handled)).
- **Result:**
  - The **CRM churn flag** (110 accounts) is unrelated to churn events and billing: flagged and unflagged accounts have churn events at almost the same rate (68% vs 71%), and all 500 accounts still pay.
  - The **signup plan tier** does not reflect revenue (Basic signups pay the most today); the subscription's own tier does.
  - **Trials carry $0 MRR**; counting from the first row instead of the first payment misclassified 60 trial conversions as reactivations.
  - **Satisfaction scores range only 3–5**, so "low satisfaction" must mean below 4.
- **Implication:** each issue, uncorrected, would produce a confident and wrong KPI (churn rate, revenue by tier, reactivation rate, CSAT).
- **Action:** retire or fix the CRM churn flag at the source, segment revenue by subscription tier, keep the trial-aware definition of "new", and review the CSAT survey scale.

## Limitations

- **Synthetic data:** several patterns (net revenue retention of 450–680%, no effect of auto-renew, the independence of the CRM churn flag) are unlikely in a real company. Conclusions about *method* transfer; specific magnitudes should not be quoted as industry evidence.
- **Short history:** two years of data, with most revenue in 2024; out-of-time testing uses only four test months.
- **Snapshot MRR:** subscriptions shorter than one calendar month (152) are invisible in month-end MRR.
- **The A/B test is simulated:** only the baselines and volumes are real.
