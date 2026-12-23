with source as (

    select * from {{ source('ravenstack', 'subscriptions') }}

),

renamed as (

    select
        -- keys
        subscription_id,
        account_id,

        -- dates: this file uses M/D/YYYY, so parse it explicitly
        {{ parse_mdy_date('start_date') }} as start_date,
        {{ parse_mdy_date('end_date') }}   as end_date,

        -- attributes
        plan_tier,
        billing_frequency,
        cast(seats as integer) as seats,

        -- money
        cast(mrr_amount as decimal(12, 2)) as mrr_amount,
        cast(arr_amount as decimal(12, 2)) as arr_amount,

        -- flags: values arrive as TRUE/FALSE and True/False
        {{ to_boolean('is_trial') }}        as is_trial,
        {{ to_boolean('upgrade_flag') }}    as is_upgrade,
        {{ to_boolean('downgrade_flag') }}  as is_downgrade,
        {{ to_boolean('churn_flag') }}      as is_churned,
        {{ to_boolean('auto_renew_flag') }} as is_auto_renew

    from source

)

select * from renamed