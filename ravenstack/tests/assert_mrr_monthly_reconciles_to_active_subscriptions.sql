-- MRR in the as-of month must equal the MRR of every subscription
-- still active on the as-of date. Returns a row only if they differ.
with from_monthly as (

    select coalesce(sum(mrr_amount), 0) as monthly_mrr
    from {{ ref('int_subscriptions_monthly') }}
    where month_start = date_trunc('month', date '{{ var("mrr_as_of_date") }}')

),

from_subscriptions as (

    select coalesce(sum(mrr_amount), 0) as active_mrr
    from {{ ref('stg_ravenstack__subscriptions') }}
    where start_date <= date '{{ var("mrr_as_of_date") }}'
      and (end_date is null or end_date > date '{{ var("mrr_as_of_date") }}')

)

select monthly_mrr, active_mrr
from from_monthly
cross join from_subscriptions
where monthly_mrr <> active_mrr