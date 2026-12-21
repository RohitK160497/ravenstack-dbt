{% macro to_boolean(column_name) %}
    case lower(trim({{ column_name }}))
        when 'true'  then true
        when 'false' then false
    end
{% endmacro %}