-- One row per subscription per month in which it was active at month end.
-- Rule (month-end snapshot): a subscription counts in a month if it started
-- on or before the last day of that month and had not ended by then.

{% set as_of = "cast('" ~ var('mrr_as_of_date') ~ "' as date)" %}

with subscriptions as (

    select * from {{ ref('stg_ravenstack__subscriptions') }}

),

months as (

    select distinct month_start, month_end
    from {{ ref('dim_date') }}

),

-- every calendar month each subscription touches, capped at the as-of date
month_series as (

    select
        subscriptions.subscription_id,
        subscriptions.account_id,
        subscriptions.plan_tier,
        subscriptions.billing_frequency,
        subscriptions.mrr_amount,
        subscriptions.start_date,
        subscriptions.end_date,
        months.month_start,
        months.month_end
    from subscriptions
    inner join months
        on  months.month_start >= date_trunc('month', subscriptions.start_date)
        and months.month_start <= date_trunc('month', least(
                coalesce(subscriptions.end_date, {{ as_of }}),
                {{ as_of }}
            ))

),

-- keep only months where the subscription was active on the last day
active_at_month_end as (

    select *
    from month_series
    where start_date <= month_end
      and (end_date is null or end_date > month_end)

)

select
    {{ dbt_utils.generate_surrogate_key(['subscription_id', 'month_start']) }}
        as subscription_month_key,
    subscription_id,
    account_id,
    month_start,
    month_end,
    plan_tier,
    billing_frequency,
    mrr_amount
from active_at_month_end