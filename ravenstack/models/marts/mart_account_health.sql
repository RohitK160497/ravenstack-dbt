-- One row per account: recent revenue, usage, support and churn signals
-- as of mrr_as_of_date, combined into transparent risk flags.
-- "Recent" = the last health_window_days days (default 90).

{% set as_of = "cast('" ~ var('mrr_as_of_date') ~ "' as date)" %}
{% set as_of_month = "date_trunc('month', " ~ as_of ~ ")" %}
{% set window_start = dbt.dateadd('day', -1 * var('health_window_days'), as_of) %}

with accounts as (

    select * from {{ ref('dim_accounts') }}

),

-- revenue trend: current MRR vs. three month-ends earlier
mrr_trend as (

    select
        account_id,
        max(case
            when month_start = {{ dbt.dateadd('month', -3, as_of_month) }} then mrr
        end) as mrr_3m_ago,
        sum(case
            when mrr_movement in ('contraction', 'churn')
             and month_start > {{ dbt.dateadd('month', -6, as_of_month) }} then 1
            else 0
        end) as contraction_months_6m
    from {{ ref('fct_mrr_monthly') }}
    group by account_id

),

-- product usage in the recent window (usage links via subscription)
usage_recent as (

    select
        subscriptions.account_id,
        count(*)                           as usage_events,
        sum(usage.usage_count)             as usage_count,
        sum(usage.error_count)             as error_count,
        count(distinct usage.feature_name) as distinct_features,
        max(usage.usage_date)              as last_usage_date
    from {{ ref('stg_ravenstack__feature_usage') }} as usage
    inner join {{ ref('stg_ravenstack__subscriptions') }} as subscriptions
        on subscriptions.subscription_id = usage.subscription_id
    where usage.usage_date > {{ window_start }}
      and usage.usage_date <= {{ as_of }}
    group by subscriptions.account_id

),

-- support in the recent window
support_recent as (

    select
        account_id,
        count(*)                                               as tickets,
        sum(case when is_escalated then 1 else 0 end)          as escalations,
        sum(case when is_low_satisfaction then 1 else 0 end)   as low_csat_tickets,
        avg(satisfaction_score)                                as avg_csat
    from {{ ref('fct_support_tickets') }}
    where submitted_date > {{ window_start }}
      and submitted_date <= {{ as_of }}
    group by account_id

),

-- churn events: lifetime and recent
churn as (

    select
        account_id,
        count(*)                                                       as churn_events_total,
        sum(case when churn_date > {{ window_start }} then 1 else 0 end) as churn_events_recent,
        max(churn_date)                                                as last_churn_date,
        max_by(reason_code, churn_date)                                as last_churn_reason
    from {{ ref('stg_ravenstack__churn_events') }}
    where churn_date <= {{ as_of }}
    group by account_id

),

combined as (

    select
        accounts.account_id,
        accounts.account_name,
        accounts.industry,
        accounts.country,
        accounts.active_subscriptions,

        -- revenue
        accounts.current_mrr,
        coalesce(mrr_trend.mrr_3m_ago, 0)                        as mrr_3m_ago,
        accounts.current_mrr - coalesce(mrr_trend.mrr_3m_ago, 0) as mrr_change_3m,
        coalesce(mrr_trend.contraction_months_6m, 0)             as contraction_months_6m,

        -- usage
        coalesce(usage_recent.usage_events, 0)                as usage_events_recent,
        coalesce(usage_recent.usage_count, 0)                 as usage_count_recent,
        coalesce(usage_recent.error_count, 0)                 as errors_recent,
        coalesce(usage_recent.distinct_features, 0)           as distinct_features_recent,
        usage_recent.last_usage_date,

        -- support
        coalesce(support_recent.tickets, 0)                   as tickets_recent,
        coalesce(support_recent.escalations, 0)               as escalations_recent,
        coalesce(support_recent.low_csat_tickets, 0)          as low_csat_tickets_recent,
        round(support_recent.avg_csat, 2)                     as avg_csat_recent,

        -- churn history
        coalesce(churn.churn_events_total, 0)                 as churn_events_total,
        coalesce(churn.churn_events_recent, 0)                as churn_events_recent,
        churn.last_churn_date,
        churn.last_churn_reason

    from accounts
    left join mrr_trend      on mrr_trend.account_id      = accounts.account_id
    left join usage_recent   on usage_recent.account_id   = accounts.account_id
    left join support_recent on support_recent.account_id = accounts.account_id
    left join churn          on churn.account_id          = accounts.account_id

),

-- the 25th percentile of recent usage across all accounts
usage_cutoff as (

    select percentile_cont(0.25) within group (order by usage_events_recent) as p25_usage
    from combined

),

flagged as (

    select
        combined.*,

        -- risk flags: each one is a simple, explainable rule
        combined.mrr_change_3m < 0                            as flag_mrr_declining,
        combined.usage_events_recent < usage_cutoff.p25_usage as flag_low_usage,
        combined.escalations_recent > 0                       as flag_recent_escalation,
        combined.low_csat_tickets_recent > 0                  as flag_low_csat,
        combined.churn_events_recent >= 2                     as flag_repeat_churn_events

    from combined
    cross join usage_cutoff

),

scored as (

    select
        *,
        case when flag_mrr_declining       then 1 else 0 end
      + case when flag_low_usage           then 1 else 0 end
      + case when flag_recent_escalation   then 1 else 0 end
      + case when flag_low_csat            then 1 else 0 end
      + case when flag_repeat_churn_events then 1 else 0 end as risk_flag_count
    from flagged

)

select
    *,
    case
        when risk_flag_count >= 2 then 'at_risk'
        when risk_flag_count = 1  then 'watch'
        else 'healthy'
    end as health_status
from scored