-- Total MRR per month in the fact must equal the total in
-- int_subscriptions_monthly. Returns months that differ.
with fact as (

    select month_start, sum(mrr) as mrr
    from {{ ref('fct_mrr_monthly') }}
    group by month_start

),

source as (

    select month_start, sum(mrr_amount) as mrr
    from {{ ref('int_subscriptions_monthly') }}
    group by month_start

)

select
    coalesce(fact.month_start, source.month_start) as month_start,
    fact.mrr   as fact_mrr,
    source.mrr as source_mrr
from fact
full outer join source
    on fact.month_start = source.month_start
where coalesce(fact.mrr, 0) <> coalesce(source.mrr, 0)