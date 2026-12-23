-- One row per account per month, from the account's first active month
-- through the as-of month. Classifies each month's MRR change.

with subscription_months as (

    select * from {{ ref('int_subscriptions_monthly') }}

),

months as (

    select distinct month_start
    from {{ ref('dim_date') }}

),

-- total MRR per account per month (only months with active subscriptions)
account_mrr as (

    select
        account_id,
        month_start,
        sum(mrr_amount)                            as mrr,
        count(*)                                   as active_subscriptions,
        sum(case when mrr_amount > 0 then 1 else 0 end) as paid_subscriptions
    from subscription_months
    group by account_id, month_start

),

-- dense grid: every month from the account's first active month onward,
-- so months with zero MRR exist and churn / reactivation can be detected
account_months as (

    select
        firsts.account_id,
        months.month_start
    from (
        select account_id, min(month_start) as first_month
        from account_mrr
        group by account_id
    ) as firsts
    inner join months
        on months.month_start >= firsts.first_month

),

filled as (

    select
        account_months.account_id,
        account_months.month_start,
        coalesce(account_mrr.mrr, 0)                  as mrr,
        coalesce(account_mrr.active_subscriptions, 0) as active_subscriptions,
        coalesce(account_mrr.paid_subscriptions, 0)   as paid_subscriptions
    from account_months
    left join account_mrr
        on  account_mrr.account_id = account_months.account_id
        and account_mrr.month_start = account_months.month_start

),

with_previous as (

    select
        *,
        coalesce(lag(mrr) over (
            partition by account_id order by month_start
        ), 0) as previous_mrr,

        -- has this account paid anything in any EARLIER month?
        -- (trial subscriptions carry $0 MRR, so the first row is not
        --  necessarily the first paying month)
        coalesce(max(mrr) over (
            partition by account_id order by month_start
            rows between unbounded preceding and 1 preceding
        ), 0) > 0 as has_paid_before
    from filled

),

classified as (

    select
        *,
        mrr - previous_mrr as mrr_change,
        case
            when previous_mrr = 0 and mrr > 0 and not has_paid_before then 'new'
            when previous_mrr = 0 and mrr > 0                         then 'reactivation'
            when previous_mrr > 0 and mrr = 0                         then 'churn'
            when mrr > previous_mrr                                   then 'expansion'
            when mrr < previous_mrr                                   then 'contraction'
            when mrr > 0                                              then 'retained'
            when not has_paid_before and active_subscriptions > 0     then 'trial'
            else 'inactive'
        end as mrr_movement
    from with_previous

)

select
    {{ dbt_utils.generate_surrogate_key(['account_id', 'month_start']) }}
        as account_month_key,
    account_id,
    month_start,
    last_day(month_start) as month_end,
    active_subscriptions,
    paid_subscriptions,
    previous_mrr,
    mrr,
    mrr * 12 as arr,
    mrr_change,
    mrr_movement,

    -- one column per movement, so a month's MRR bridge is a simple sum
    case when mrr_movement = 'new'          then mrr_change else 0 end as new_mrr,
    case when mrr_movement = 'expansion'    then mrr_change else 0 end as expansion_mrr,
    case when mrr_movement = 'contraction'  then mrr_change else 0 end as contraction_mrr,
    case when mrr_movement = 'churn'        then mrr_change else 0 end as churned_mrr,
    case when mrr_movement = 'reactivation' then mrr_change else 0 end as reactivation_mrr

from classified