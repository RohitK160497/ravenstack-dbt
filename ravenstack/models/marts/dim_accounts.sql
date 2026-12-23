-- One row per account: descriptive attributes plus subscription and
-- revenue lifecycle facts as of mrr_as_of_date.

{% set as_of_month = "date_trunc('month', cast('" ~ var('mrr_as_of_date') ~ "' as date))" %}

with accounts as (

    select * from {{ ref('stg_ravenstack__accounts') }}

),

subscriptions as (

    select
        account_id,
        count(*)                                              as total_subscriptions,
        sum(case when end_date is null then 1 else 0 end)     as active_subscriptions,
        sum(case when end_date is not null then 1 else 0 end) as ended_subscriptions,
        sum(case when is_trial then 1 else 0 end)             as trial_subscriptions,
        min(start_date)                                       as first_subscription_date
    from {{ ref('stg_ravenstack__subscriptions') }}
    group by account_id

),

mrr_history as (

    select
        account_id,
        min(case when mrr_movement = 'new' then month_start end)     as first_paid_month,
        sum(case when mrr > 0 then 1 else 0 end)                     as paying_months,
        max(mrr)                                                     as peak_mrr,
        max(case when mrr_movement = 'trial' then 1 else 0 end) = 1  as started_with_trial,
        max(case when month_start = {{ as_of_month }} then mrr end)  as current_mrr
    from {{ ref('fct_mrr_monthly') }}
    group by account_id

)

select
    -- keys
    accounts.account_id,

    -- attributes (as recorded at signup)
    accounts.account_name,
    accounts.industry,
    accounts.country,
    accounts.referral_source,
    accounts.plan_tier          as signup_plan_tier,
    accounts.seats              as signup_seats,
    accounts.signup_date,
    accounts.is_trial           as signed_up_as_trial,
    accounts.is_crm_churned,

    -- subscription lifecycle
    coalesce(subscriptions.total_subscriptions, 0)  as total_subscriptions,
    coalesce(subscriptions.active_subscriptions, 0) as active_subscriptions,
    coalesce(subscriptions.ended_subscriptions, 0)  as ended_subscriptions,
    coalesce(subscriptions.trial_subscriptions, 0)  as trial_subscriptions,
    subscriptions.first_subscription_date,

    -- revenue lifecycle
    mrr_history.first_paid_month,
    coalesce(mrr_history.paying_months, 0)          as paying_months,
    coalesce(mrr_history.started_with_trial, false) as started_with_trial,
    coalesce(mrr_history.peak_mrr, 0)               as peak_mrr,
    coalesce(mrr_history.current_mrr, 0)            as current_mrr,
    coalesce(mrr_history.current_mrr, 0) * 12       as current_arr,
    coalesce(mrr_history.current_mrr, 0) > 0        as is_paying_customer

from accounts
left join subscriptions
    on subscriptions.account_id = accounts.account_id
left join mrr_history
    on mrr_history.account_id = accounts.account_id