with source as (

    select * from {{ source('ravenstack', 'support_tickets') }}

),

renamed as (

    select
        -- keys
        ticket_id,
        account_id,

        -- timestamps: submitted_at has no time part, closed_at does
        cast(submitted_at as timestamp) as submitted_at,
        cast(closed_at as timestamp)    as closed_at,

        -- attributes
        priority,

        -- measures
        cast(resolution_time_hours as decimal(10, 2)) as resolution_time_hours,
        cast(first_response_time_minutes as integer)   as first_response_time_minutes,
        cast(cast(satisfaction_score as decimal(4, 1)) as integer) as satisfaction_score,

        -- flags
        {{ to_boolean('escalation_flag') }} as is_escalated

    from source

)

select * from renamed