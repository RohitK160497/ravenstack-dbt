-- One row per calendar day, from date_spine_start through the as-of date.

with date_spine as (

    {{ dbt_utils.date_spine(
        datepart = "day",
        start_date = "cast('" ~ var('date_spine_start') ~ "' as date)",
        end_date = "(cast('" ~ var('mrr_as_of_date') ~ "' as date) + interval 1 day)"
    ) }}

),

days as (

    select cast(date_day as date) as date_day
    from date_spine

)

select
    date_day,

    -- calendar parts
    year(date_day)                          as year,
    quarter(date_day)                       as quarter,
    month(date_day)                         as month,
    strftime(date_day, '%B')                as month_name,
    strftime(date_day, '%Y-%m')             as year_month,
    'Q' || quarter(date_day) || ' ' || year(date_day) as year_quarter,
    isodow(date_day)                        as day_of_week,
    strftime(date_day, '%A')                as day_name,

    -- period boundaries
    cast(date_trunc('week', date_day) as date)    as week_start,
    cast(date_trunc('month', date_day) as date)   as month_start,
    last_day(date_day)                            as month_end,
    cast(date_trunc('quarter', date_day) as date) as quarter_start,

    -- flags
    isodow(date_day) in (6, 7)              as is_weekend,
    date_day = last_day(date_day)           as is_month_end

from days