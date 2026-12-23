-- One row per calendar day, from date_spine_start through the as-of date.

with date_spine as (

    {{ dbt_utils.date_spine(
        datepart = "day",
        start_date = "cast('" ~ var('date_spine_start') ~ "' as date)",
        end_date = dbt.dateadd('day', 1, "cast('" ~ var('mrr_as_of_date') ~ "' as date)")
    ) }}

),

days as (

    select cast(date_day as date) as date_day
    from date_spine

),

parts as (

    select
        date_day,
        extract(year from date_day)          as year,
        extract(quarter from date_day)       as quarter,
        extract(month from date_day)         as month,
        {{ iso_day_of_week('date_day') }}    as day_of_week
    from days

)

select
    date_day,

    -- calendar parts
    year,
    quarter,
    month,
    case month
        when 1 then 'January'   when 2 then 'February' when 3 then 'March'
        when 4 then 'April'     when 5 then 'May'      when 6 then 'June'
        when 7 then 'July'      when 8 then 'August'   when 9 then 'September'
        when 10 then 'October'  when 11 then 'November' when 12 then 'December'
    end                                                       as month_name,
    cast(year as varchar) || '-' || lpad(cast(month as varchar), 2, '0') as year_month,
    'Q' || cast(quarter as varchar) || ' ' || cast(year as varchar)       as year_quarter,
    day_of_week,
    case day_of_week
        when 1 then 'Monday'   when 2 then 'Tuesday' when 3 then 'Wednesday'
        when 4 then 'Thursday' when 5 then 'Friday'  when 6 then 'Saturday'
        when 7 then 'Sunday'
    end                                                       as day_name,

    -- period boundaries
    cast(date_trunc('week', date_day) as date)    as week_start,
    cast(date_trunc('month', date_day) as date)   as month_start,
    last_day(date_day)                            as month_end,
    cast(date_trunc('quarter', date_day) as date) as quarter_start,

    -- flags
    day_of_week in (6, 7)                   as is_weekend,
    date_day = last_day(date_day)           as is_month_end

from parts