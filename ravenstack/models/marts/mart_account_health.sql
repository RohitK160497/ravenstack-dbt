-- One row per account: recent revenue, usage, support and churn signals
-- as of mrr_as_of_date, combined into transparent risk flags.
-- "Recent" = the last health_window_days days (default 90).

{% set as_of = "date '" ~ var('mrr_as_of_date') ~ "'" %}
{% set window_start = "(" ~ as_of ~ " - interval " ~ var('health_window_days') ~ " day)" %}

with accounts as (

    select * from {{ ref('dim_accounts') }}

),

-- revenue trend: current MRR vs. three month-ends earlier
mrr_trend as (

    select
        account_id,
        max(mrr) filter (
            where month_start = date_trunc('month', {{ as_of }}) - interval 3 month
        ) as mrr_3m_ago,
        count(*) filter (
            where mrr_movement in ('contraction', 'churn')
              and month_start > date_trunc('month', {{ as_of }}) - interval 6 month
        ) as contraction_months_6m
    from {{ ref('fct_mrr_monthly') }}
    group by account_id

),

-- product usage in the recent window (usage links via subscription)
usage_recent as (

    select
        subscriptions.account_id,
        count(*)                          as usage_events,
        sum(usage.usage_count)            as usage_count,
        sum(usage.error_count)            as error_count,
        count(distinct usage.feature_name) as distinct_features,
        max(usage.usage_date)             as last_usage_date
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
        count(*)                                   as tickets,
        count(*) filter (where is_escalated)       as escalations,
        count(*) filter (where is_low_satisfaction) as low_csat_tickets,
        avg(satisfaction_score)                    as avg_csat
    from {{ ref('fct_support_tickets') }}
    where submitted_date > {{ window_start }}
      and submitted_date <= {{ as_of }}
    group by account_id

),

-- churn events: lifetime and recent
churn as (

    select
        account_id,
        count(*)                                              as churn_events_total,
        count(*) filter (where churn_date > {{ window_start }}) as churn_events_recent,
        max(churn_date)                                       as last_churn_date,
        arg_max(reason_code, churn_date)                      as last_churn_reason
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
        coalesce(mrr_trend.mrr_3m_ago, 0)                     as mrr_3m_ago,
        accounts.current_mrr - coalesce(mrr_trend.mrr_3m_ago, 0) as mrr_change_3m,
        coalesce(mrr_trend.contraction_months_6m, 0)          as contraction_months_6m,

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

flagged as (

    select
        *,

        -- risk flags: each one is a simple, explainable rule
        mrr_change_3m < 0                                     as flag_mrr_declining,
        usage_events_recent < quantile_cont(usage_events_recent, 0.25) over ()
                                                              as flag_low_usage,
        escalations_recent > 0                                as flag_recent_escalation,
        low_csat_tickets_recent > 0                           as flag_low_csat,
        churn_events_recent >= 2                              as flag_repeat_churn_events

    from combined

),

scored as (

    select
        *,
        flag_mrr_declining::int
          + flag_low_usage::int
          + flag_recent_escalation::int
          + flag_low_csat::int
          + flag_repeat_churn_events::int as risk_flag_count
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