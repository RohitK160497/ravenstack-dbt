with source as (

    select * from {{ source('ravenstack', 'accounts') }}

),

renamed as (

    select
        -- keys
        account_id,

        -- attributes
        account_name,
        industry,
        country,
        referral_source,
        plan_tier,
        cast(seats as integer) as seats,

        -- dates: ISO format (YYYY-MM-DD) in this file
        cast(signup_date as date) as signup_date,

        -- flags
        {{ to_boolean('is_trial') }}   as is_trial,
                -- CRM flag: independent of churn events and billing, do not use for metrics
        {{ to_boolean('churn_flag') }} as is_crm_churned

    from source

)

select * from renamed