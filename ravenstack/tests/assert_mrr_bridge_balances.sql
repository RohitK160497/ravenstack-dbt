-- MRR bridge: for every month, last month's closing MRR
-- + new + expansion + contraction + churned + reactivation
-- must equal this month's closing MRR. Returns months that don't balance.
with monthly as (

    select
        month_start,
        sum(mrr)               as closing_mrr,
        sum(new_mrr)           as new_mrr,
        sum(expansion_mrr)     as expansion_mrr,
        sum(contraction_mrr)   as contraction_mrr,
        sum(churned_mrr)       as churned_mrr,
        sum(reactivation_mrr)  as reactivation_mrr
    from {{ ref('fct_mrr_monthly') }}
    group by month_start

),

bridged as (

    select
        *,
        coalesce(lag(closing_mrr) over (order by month_start), 0) as opening_mrr
    from monthly

)

select *
from bridged
where opening_mrr + new_mrr + expansion_mrr + contraction_mrr
      + churned_mrr + reactivation_mrr <> closing_mrr