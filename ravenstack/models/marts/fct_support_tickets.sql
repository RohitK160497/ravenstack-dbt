-- One row per support ticket, with timing, satisfaction and the
-- account's MRR in the month the ticket was submitted.

with tickets as (

    select * from {{ ref('stg_ravenstack__support_tickets') }}

),

account_mrr as (

    select account_id, month_start, mrr
    from {{ ref('fct_mrr_monthly') }}

)

select
    -- keys
    tickets.ticket_id,
    tickets.account_id,

    -- dates
    tickets.submitted_at,
    tickets.closed_at,
    cast(tickets.submitted_at as date)                         as submitted_date,
    cast(date_trunc('month', tickets.submitted_at) as date)    as submitted_month,

    -- attributes
    tickets.priority,

    -- timing
    tickets.first_response_time_minutes,
    tickets.resolution_time_hours,
    tickets.closed_at is not null                              as is_closed,

    -- satisfaction (null = no survey response, not a zero score)
    tickets.satisfaction_score,
    tickets.satisfaction_score is not null                     as has_satisfaction_score,
    tickets.satisfaction_score <= 3                            as is_low_satisfaction,

    -- escalation
    tickets.is_escalated,

    -- revenue context: what was this customer paying when they raised it?
    coalesce(account_mrr.mrr, 0)                               as account_mrr_at_submission

from tickets
left join account_mrr
    on  account_mrr.account_id = tickets.account_id
    and account_mrr.month_start = cast(date_trunc('month', tickets.submitted_at) as date)