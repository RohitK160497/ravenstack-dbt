with source as (

    select * from {{ source('ravenstack', 'churn_events') }}

),

renamed as (

    select
        -- keys
        churn_event_id,
        account_id,

        -- dates
        cast(churn_date as date) as churn_date,

        -- attributes
        reason_code,
        feedback_text,

        -- money
        cast(refund_amount_usd as decimal(12, 2)) as refund_amount_usd,

        -- flags
        {{ to_boolean('preceding_upgrade_flag') }}   as had_preceding_upgrade,
        {{ to_boolean('preceding_downgrade_flag') }} as had_preceding_downgrade,
        {{ to_boolean('is_reactivation') }}          as is_reactivation

    from source

)

select * from renamed