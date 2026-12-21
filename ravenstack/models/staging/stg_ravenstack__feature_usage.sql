with source as (

    select * from {{ source('ravenstack', 'feature_usage') }}

),

renamed as (

    select
        -- keys
        -- usage_id is NOT unique: 21 ids are each shared by two different
        -- events (random 6-hex ids colliding). Build a key that is unique.
        {{ dbt_utils.generate_surrogate_key([
            'usage_id', 'subscription_id', 'usage_date', 'feature_name'
        ]) }} as usage_key,
        usage_id,
        subscription_id,

        -- dates
        cast(usage_date as date) as usage_date,

        -- attributes
        feature_name,

        -- measures
        cast(usage_count as integer)         as usage_count,
        cast(usage_duration_secs as integer) as usage_duration_secs,
        cast(error_count as integer)         as error_count,

        -- flags
        {{ to_boolean('is_beta_feature') }} as is_beta_feature

    from source

)

select * from renamed