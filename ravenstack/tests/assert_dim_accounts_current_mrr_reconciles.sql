-- Sum of current_mrr across accounts must equal total MRR in the
-- as-of month of fct_mrr_monthly. Returns a row only if they differ.
with dim as (

    select sum(current_mrr) as dim_mrr
    from {{ ref('dim_accounts') }}

),

fact as (

    select coalesce(sum(mrr), 0) as fact_mrr
    from {{ ref('fct_mrr_monthly') }}
    where month_start = date_trunc('month', date '{{ var("mrr_as_of_date") }}')

)

select dim_mrr, fact_mrr
from dim
cross join fact
where dim_mrr <> fact_mrr