-- One row per subscription per month in which it was active at month end.
-- Rule (month-end snapshot): a subscription counts in a month if it started
-- on or before the last day of that month and had not ended by then.

with subscriptions as (

    select * from {{ ref('stg_ravenstack__subscriptions') }}

),

-- every calendar month each subscription touches, capped at the as-of date
month_series as (

    select
        subscription_id,
        account_id,
        plan_tier,
        billing_frequency,
        mrr_amount,
        start_date,
        end_date,
        unnest(generate_series(
            date_trunc('month', start_date),
            date_trunc('month', least(
                coalesce(end_date, date '{{ var("mrr_as_of_date") }}'),
                date '{{ var("mrr_as_of_date") }}'
            )),
            interval 1 month
        ))::date as month_start
    from subscriptions

),

-- keep only months where the subscription was active on the last day
active_at_month_end as (

    select
        *,
        last_day(month_start) as month_end
    from month_series
    where start_date <= last_day(month_start)
      and (end_date is null or end_date > last_day(month_start))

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