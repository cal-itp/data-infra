{{ config(materialized="table") }}

WITH source AS (
    SELECT *
    FROM {{ ref('stg_ntd__service_data_and_operating_expenses_time_series_by_mode') }}
),

aggregated AS (
    SELECT
        ntd_id,
        report_year AS year,
        mode,
        type_of_service,

        -- Retain agency and service attributes from UPT records,
        -- consistent with the legacy fact model.
        ANY_VALUE(IF(field = 'Unlinked Passenger Trips', agency_name, NULL)) AS agency_name,
        ANY_VALUE(IF(field = 'Unlinked Passenger Trips', agency_status, NULL)) AS agency_status,
        ANY_VALUE(IF(field = 'Unlinked Passenger Trips', census_year, NULL)) AS census_year,
        ANY_VALUE(IF(field = 'Unlinked Passenger Trips', city, NULL)) AS city,
        ANY_VALUE(IF(field = 'Unlinked Passenger Trips', last_report_year, NULL)) AS last_report_year,
        ANY_VALUE(IF(field = 'Unlinked Passenger Trips', mode_status, NULL)) AS mode_status,
        ANY_VALUE(IF(field = 'Unlinked Passenger Trips', reporter_type, NULL)) AS reporter_type,
        ANY_VALUE(IF(field = 'Unlinked Passenger Trips', reporting_module, NULL)) AS reporting_module,
        ANY_VALUE(IF(field = 'Unlinked Passenger Trips', state, NULL)) AS state,
        ANY_VALUE(IF(field = 'Unlinked Passenger Trips', uace_code, NULL)) AS uace_code,
        ANY_VALUE(IF(field = 'Unlinked Passenger Trips', uza_area_sq_miles, NULL)) AS uza_area_sq_miles,
        ANY_VALUE(IF(field = 'Unlinked Passenger Trips', primary_uza_name, NULL)) AS primary_uza_name,
        ANY_VALUE(IF(field = 'Unlinked Passenger Trips', uza_population, NULL)) AS uza_population,

        -- Aggregate across state NTD IDs and pivot metrics.
        CAST(SUM(IF(field = 'Directional Route Miles', value, NULL)) AS INT64) AS drm,
        CAST(SUM(IF(field = 'Fares', value, NULL)) AS INT64) AS fares,
        CAST(SUM(IF(field = 'Operating Expenses - General Administration', value, NULL)) AS INT64) AS opexp_ga,
        CAST(SUM(IF(field = 'Operating Expenses - Facility Maintenance', value, NULL)) AS INT64) AS opexp_nvm,
        CAST(SUM(IF(field = 'Operating Expenses', value, NULL)) AS INT64) AS opexp_total,
        CAST(SUM(IF(field = 'Operating Expenses - Vehicle Maintenance', value, NULL)) AS INT64) AS opexp_vm,
        CAST(SUM(IF(field = 'Operating Expenses - Vehicle Operations', value, NULL)) AS INT64) AS opexp_vo,
        CAST(SUM(IF(field = 'Passenger Miles Traveled', value, NULL)) AS INT64) AS pmt,
        CAST(SUM(IF(field = 'Unlinked Passenger Trips', value, NULL)) AS INT64) AS upt,
        CAST(SUM(IF(field = 'Vehicles Operated in Maximum Service', value, NULL)) AS INT64) AS voms,
        CAST(SUM(IF(field = 'Vehicle Revenue Hours', value, NULL)) AS INT64) AS vrh,
        CAST(SUM(IF(field = 'Vehicle Revenue Miles', value, NULL)) AS INT64) AS vrm,

        dt,
        execution_ts
    FROM source
    GROUP BY
        ntd_id,
        year,
        mode,
        type_of_service,
        dt,
        execution_ts
    -- Preserve the UPT-based row population of the legacy fact model.
    HAVING COUNTIF(field = 'Unlinked Passenger Trips') > 0
),

prepare_key AS (
    SELECT
        *,
        CAST(SAFE_CAST(ntd_id AS INT64) AS STRING) AS legacy_ntd_id,
        CONCAT('_', CAST(year AS STRING)) AS legacy_year
    FROM aggregated
),

int_ntd__service_data_and_operating_expenses_time_series_by_mode AS (
    SELECT
        {{ dbt_utils.generate_surrogate_key([
            'legacy_ntd_id',
            'legacy_year',
            'mode',
            'type_of_service'
        ]) }} AS key,
        agency_name,
        agency_status,
        census_year,
        city,
        last_report_year,
        mode,
        mode_status,
        ntd_id,
        reporter_type,
        reporting_module,
        type_of_service,
        state,
        uace_code,
        uza_area_sq_miles,
        primary_uza_name,
        uza_population,
        year,
        drm,
        fares,
        opexp_ga,
        opexp_nvm,
        opexp_total,
        opexp_vm,
        opexp_vo,
        pmt,
        upt,
        voms,
        vrh,
        vrm,
        dt,
        execution_ts
    FROM prepare_key
)

SELECT * FROM int_ntd__service_data_and_operating_expenses_time_series_by_mode
