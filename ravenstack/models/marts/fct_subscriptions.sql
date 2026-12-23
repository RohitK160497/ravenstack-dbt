-- One row per subscription: terms, lifecycle, recognized revenue
-- and feature usage, as of mrr_as_of_date.

with subscriptions as (

    select * from {{ ref('stg_ravenstack__subscriptions') }}

),

subscription_months as (

    select
        subscription_id,
        count(*)        as months_counted,
        sum(mrr_amount) as month_end_mrr_total
    from {{ ref('int_subscriptions_monthly') }}
    group by subscription_id

),

usage as (

    select
        subscription_id,
        count(*)                     as usage_events,
        sum(usage_count)             as total_usage_count,
        sum(usage_duration_secs)     as total_usage_secs,
        sum(error_count)             as total_errors,
        count(distinct feature_name) as distinct_features_used,
        max(usage_date)              as last_usage_date
    from {{ ref('stg_ravenstack__feature_usage') }}
    group by subscription_id

)

select
    -- keys
    subscriptions.subscription_id,
    subscriptions.account_id,

    -- terms
    subscriptions.plan_tier,
    subscriptions.billing_frequency,
    subscriptions.seats,
    subscriptions.mrr_amount,
    subscriptions.arr_amount,

    -- dates
    subscriptions.start_date,
    subscriptions.end_date,
    cast(date_trunc('month', subscriptions.start_date) as date) as start_month,
    {{ dbt.datediff(
        "subscriptions.start_date",
        "coalesce(subscriptions.end_date, cast('" ~ var('mrr_as_of_date') ~ "' as date))",
        "day"
    ) }} as lifetime_days,

    -- flags
    subscriptions.is_trial,
    subscriptions.is_upgrade,
    subscriptions.is_downgrade,
    subscriptions.is_auto_renew,
    subscriptions.is_churned,
    subscriptions.end_date is null                        as is_active,
    coalesce(subscription_months.months_counted, 0) = 0   as is_under_one_month,

    -- recognized revenue (sum of month-end MRR snapshots)
    coalesce(subscription_months.months_counted, 0)       as months_counted,
    coalesce(subscription_months.month_end_mrr_total, 0)  as month_end_mrr_total,

    -- usage
    coalesce(usage.usage_events, 0)                       as usage_events,
    coalesce(usage.total_usage_count, 0)                  as total_usage_count,
    coalesce(usage.total_usage_secs, 0)                   as total_usage_secs,
    coalesce(usage.total_errors, 0)                       as total_errors,
    coalesce(usage.distinct_features_used, 0)             as distinct_features_used,
    usage.last_usage_date

from subscriptions
left join subscription_months
    on subscription_months.subscription_id = subscriptions.subscription_id
left join usage
    on usage.subscription_id = subscriptions.subscription_id