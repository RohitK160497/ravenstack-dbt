-- resolution_time_hours should equal the hours between submitted_at and closed_at.
-- Returns every ticket where it doesn't; the test passes when no rows come back.
select
    ticket_id,
    submitted_at,
    closed_at,
    resolution_time_hours,
    {{ dbt.datediff('submitted_at', 'closed_at', 'hour') }} as computed_hours
from {{ ref('stg_ravenstack__support_tickets') }}
where closed_at is not null
  and resolution_time_hours <> {{ dbt.datediff('submitted_at', 'closed_at', 'hour') }}