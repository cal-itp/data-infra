WITH source AS (
    SELECT * FROM {{ source('external_enghouse', 'ticket_results') }}
),

clean_columns AS (
    SELECT
        {{ trim_make_empty_string_null('operator_id') }} AS operator_id,
        {{ trim_make_empty_string_null('id') }} AS id,
        {{ trim_make_empty_string_null('ticket_id') }} AS ticket_id,
        {{ trim_make_empty_string_null('station_name') }} AS station_name,
        ROUND(SAFE_CAST(amount AS NUMERIC) / 100.0, 2) AS amount,
        ROUND(SAFE_CAST(nominal_amount AS NUMERIC) / 100.0, 2) AS nominal_amount,
        {{ trim_make_empty_string_null('clearing_id') }} AS clearing_id,
        {{ trim_make_empty_string_null('reason') }} AS reason,
        {{ trim_make_empty_string_null('tap_id') }} AS tap_id,
        {{ trim_make_empty_string_null('ticket_type') }} AS ticket_type,
        {{ parse_enghouse_timestamp('created_dttm') }} AS created_dttm,
        {{ trim_make_empty_string_null('line') }} AS line,
        {{ trim_make_empty_string_null('start_station') }} AS start_station,
        {{ trim_make_empty_string_null('end_station') }} AS end_station,
        {{ parse_enghouse_timestamp('end_dttm') }} AS end_dttm,
        {{ trim_make_empty_string_null('ticket_code') }} AS ticket_code,
        agency,
        dt,
        SAFE_CAST(_line_number AS INT64) AS _line_number,
        {{ dbt_utils.generate_surrogate_key(['id', 'operator_id']) }} AS _payments_key,
        {{ dbt_utils.generate_surrogate_key(['operator_id', 'id', 'ticket_id', 'station_name', 'amount', 'nominal_amount', 'clearing_id',
            'reason', 'tap_id', 'ticket_type', 'created_dttm', 'line', 'start_station', 'end_station', 'start_dttm',
            'end_dttm', 'ticket_code']) }} AS _content_hash
    FROM source
),

deduplicated AS (
    SELECT * FROM (
        SELECT
            *,
            ROW_NUMBER() OVER (
                PARTITION BY id, operator_id
                ORDER BY (created_dttm IS NOT NULL) DESC, dt ASC
            ) AS row_num
        FROM clean_columns
    )
    WHERE row_num = 1
),

stg_enghouse__ticket_results AS (
    SELECT
        operator_id,
        id,
        ticket_id,
        station_name,
        amount,
        nominal_amount,
        clearing_id,
        reason,
        tap_id,
        ticket_type,
        created_dttm,
        line,
        start_station,
        end_station,
        end_dttm,
        ticket_code,
        agency,
        dt,
        _line_number,
        _payments_key,
        _content_hash
    FROM deduplicated
)

SELECT * FROM stg_enghouse__ticket_results
