{#
  Small helpers for the few places where DuckDB and Snowflake SQL differ.
  adapter.dispatch picks <adapter>__<name> when it exists (duckdb__...),
  otherwise default__<name> (used by Snowflake).
#}

{# Parse text like 1/5/2024 or 12/31/2023 into a date #}
{% macro parse_mdy_date(column_name) %}
    {{ return(adapter.dispatch('parse_mdy_date')(column_name)) }}
{% endmacro %}

{% macro default__parse_mdy_date(column_name) %}
    to_date({{ column_name }}, 'MM/DD/YYYY')
{% endmacro %}

{% macro duckdb__parse_mdy_date(column_name) %}
    strptime({{ column_name }}, '%m/%d/%Y')::date
{% endmacro %}


{# ISO day of week: Monday = 1 ... Sunday = 7 #}
{% macro iso_day_of_week(column_name) %}
    {{ return(adapter.dispatch('iso_day_of_week')(column_name)) }}
{% endmacro %}

{% macro default__iso_day_of_week(column_name) %}
    dayofweekiso({{ column_name }})
{% endmacro %}

{% macro duckdb__iso_day_of_week(column_name) %}
    isodow({{ column_name }})
{% endmacro %}