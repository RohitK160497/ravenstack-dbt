"""Export the dbt marts to CSV files for the Tableau Public dashboard.

Tableau Public cannot connect to DuckDB, so this script writes the tables the
dashboard needs into the tableau/ folder. Re-run it after every `dbt build`
so the dashboard always matches the tested models.

Run from the repository root:
    python scripts/export_for_tableau.py
"""
import os
from pathlib import Path

import duckdb

REPO = Path(__file__).resolve().parent.parent
DBT_PROJECT = REPO / "ravenstack"
OUT = REPO / "tableau"
RISK_SCORES = REPO / "analysis" / "outputs" / "churn_risk_scores.csv"
AS_OF = "2024-12-01"   # last month-end in the data

EXPORTS = {
    # One row per account per month: MRR, movements and account attributes
    "mrr_monthly": """
        select
            m.account_id,
            a.account_name,
            a.industry,
            a.country,
            m.month_start,
            m.month_end,
            m.active_subscriptions,
            m.paid_subscriptions,
            m.previous_mrr,
            m.mrr,
            m.arr,
            m.mrr_change,
            m.mrr_movement,
            m.new_mrr,
            m.expansion_mrr,
            m.contraction_mrr,
            m.churned_mrr,
            m.reactivation_mrr
        from fct_mrr_monthly as m
        inner join dim_accounts as a using (account_id)
        order by m.month_start, m.account_id
    """,

    # One row per cohort per month since first payment (same logic as notebook 2)
    "cohort_retention": f"""
        with firsts as (
            select account_id, first_paid_month
            from dim_accounts
            where first_paid_month is not null
        ),
        account_months as (
            select
                m.account_id,
                date_trunc('quarter', f.first_paid_month)             as cohort,
                date_diff('month', f.first_paid_month, m.month_start) as months_since_start,
                m.mrr
            from fct_mrr_monthly as m
            inner join firsts as f using (account_id)
            where m.month_start >= f.first_paid_month
        ),
        starting as (
            select account_id, mrr as start_mrr
            from account_months
            where months_since_start = 0
        ),
        observable as (
            select
                account_months.*,
                starting.start_mrr,
                date_diff('month', cohort + interval 2 month, date '{AS_OF}') as max_full_age
            from account_months
            inner join starting using (account_id)
        ),
        aggregated as (
            select
                cohort,
                months_since_start,
                count(*) filter (where mrr > 0) as active_accounts,
                sum(mrr)                        as mrr,
                sum(least(mrr, start_mrr))      as mrr_capped_at_start
            from observable
            where months_since_start <= max_full_age
            group by cohort, months_since_start
        )
        select
            cast(cohort as date)                                         as cohort,
            strftime(cohort, '%Y') || ' Q' || quarter(cohort)          as cohort_label,
            months_since_start,
            active_accounts,
            first_value(active_accounts) over cohort_window              as cohort_accounts,
            mrr,
            first_value(mrr) over cohort_window                          as cohort_start_mrr,
            active_accounts / first_value(active_accounts) over cohort_window as logo_retention,
            mrr_capped_at_start / first_value(mrr) over cohort_window    as gross_revenue_retention,
            mrr / first_value(mrr) over cohort_window                    as net_revenue_retention
        from aggregated
        window cohort_window as (partition by cohort order by months_since_start)
        order by cohort, months_since_start
    """,

    # One row per account: attributes, health flags and model risk score
    "accounts": f"""
        select
            a.account_id,
            a.account_name,
            a.industry,
            a.country,
            a.referral_source,
            a.signup_date,
            a.first_paid_month,
            a.started_with_trial,
            a.total_subscriptions,
            a.active_subscriptions,
            a.current_mrr,
            a.current_arr,
            h.health_status,
            h.risk_flag_count,
            h.flag_mrr_declining,
            h.flag_low_usage,
            h.flag_recent_escalation,
            h.flag_low_csat,
            h.flag_repeat_churn_events,
            h.tickets_recent,
            h.usage_events_recent,
            r.risk_score,
            r.risk_decile,
            r.expected_mrr_loss_3m,
            r.risk_decile >= 9 as is_model_top_20pct
        from dim_accounts as a
        inner join mart_account_health as h using (account_id)
        left join read_csv('{RISK_SCORES.as_posix()}') as r using (account_id)
        order by r.risk_score desc nulls last
    """,

    # One row per subscription
    "subscriptions": """
        select
            s.subscription_id,
            s.account_id,
            a.industry,
            s.plan_tier,
            s.billing_frequency,
            s.seats,
            s.mrr_amount,
            s.start_date,
            s.end_date,
            s.start_month,
            s.lifetime_days,
            s.is_trial,
            s.is_auto_renew,
            s.is_churned,
            s.is_active,
            s.usage_events,
            s.distinct_features_used
        from fct_subscriptions as s
        inner join dim_accounts as a using (account_id)
        order by s.start_date
    """,

    # One row per support ticket
    "support_tickets": """
        select
            ticket_id,
            account_id,
            submitted_date,
            submitted_month,
            priority,
            first_response_time_minutes,
            resolution_time_hours,
            satisfaction_score,
            is_low_satisfaction,
            is_escalated,
            account_mrr_at_submission
        from fct_support_tickets
        order by submitted_date
    """,
}

if __name__ == "__main__":
    OUT.mkdir(exist_ok=True)
    # The dbt staging views read ../data relative to the dbt project folder,
    # so run from there in case any query touches a view.
    os.chdir(DBT_PROJECT)
    with duckdb.connect("ravenstack.duckdb", read_only=True) as con:
        for name, sql in EXPORTS.items():
            path = OUT / f"{name}.csv"
            con.sql(sql).write_csv(str(path))
            rows = con.sql(f"select count(*) from read_csv('{path.as_posix()}')").fetchall()[0][0]
            print(f"{name + '.csv':<24} {rows:>6,} rows")
