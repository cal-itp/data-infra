{{ config(materialized='table') }}

WITH source AS (
    SELECT *
    FROM {{ ref('int_ntd__service_data_and_operating_expenses_time_series_by_mode') }}
),

service_data_and_operating_expenses_time_series_by_mode AS (
    SELECT
        key,
        ntd_id,
        mode,
        year,
        type_of_service,

        upt AS unlinked_passenger_trips,
        vrh AS vehicle_revenue_hours,
        vrm AS vehicle_revenue_miles,
        voms AS vehicles_operated_in_maxiumum_service,
        pmt AS passenger_miles_traveled,
        drm AS directional_route_miles,

        opexp_vo AS operating_expenses_vehicle_operations,
        opexp_vm AS operating_expenses_vehicle_maintenance,
        opexp_nvm AS operating_expenses_nonvehicle_maintenance,
        opexp_ga AS operating_expenses_general_administration,
        opexp_total AS operating_expenses_total,
        fares AS fare_revenue,

        SAFE_DIVIDE(opexp_total, vrh) AS opex_per_vrh,
        SAFE_DIVIDE(opexp_total, vrm) AS opex_per_vrm,
        SAFE_DIVIDE(opexp_total, upt) AS opex_per_upt,
        SAFE_DIVIDE(upt, vrh) AS upt_per_vrh,
        SAFE_DIVIDE(upt, vrm) AS upt_per_vrm,
        SAFE_DIVIDE(fares, opexp_total) AS farebox_recovery_ratio,

        agency_status,
        census_year,
        last_report_year,
        mode_status,
        reporter_type,
        reporting_module,
        uace_code,
        uza_area_sq_miles,
        primary_uza_name,
        uza_population,
        agency_name AS source_agency,
        city AS source_city,
        state AS source_state,
        dt,
        execution_ts

    FROM source
),

fct_service_data_and_operating_expenses_time_series_by_mode AS (
    SELECT
        *,
        LAG(unlinked_passenger_trips) OVER (PARTITION BY ntd_id, mode, type_of_service ORDER BY YEAR) AS upt_prior_year,
        unlinked_passenger_trips - LAG(unlinked_passenger_trips) OVER (PARTITION BY ntd_id, mode, type_of_service ORDER BY YEAR) AS upt_change_1yr,
        ROUND(SAFE_DIVIDE(
          (unlinked_passenger_trips - LAG(unlinked_passenger_trips) OVER (PARTITION BY ntd_id, mode, type_of_service ORDER BY YEAR)),
          LAG(unlinked_passenger_trips) OVER (PARTITION BY ntd_id, mode, type_of_service ORDER BY YEAR)
        ), 4) AS upt_pct_change_1yr,

        {{ generate_ntd_mode_full_name('mode') }} AS mode_full_name,
        {{ generate_ntd_type_of_service_full_name('type_of_service') }} AS type_of_service_full_name,
        {{ generate_ntd_mode_service_type('mode') }} AS service_type,

    FROM service_data_and_operating_expenses_time_series_by_mode
    WHERE key NOT IN ('e41f3812655066d28ec4bbc851545517','f5f160d19e3753e3a99d9ad55b4f2210','7d3e30725b3fa42c6d1722308f9cc855',
        'da108425cb2696446aa1017bca72340f','a31019318eddb35b747ab79470e10017','98692053a5a16aae8ef8e2579f19b8a3',
        'd6809f84a9d19808f8b1f013fc1cd537','c3ae0b0299c10ffa25e1193404762136','564993fcc3a920cc0800005f3af9fd73',
        '73f01d2aa1c268ec1dafbcf1fdaa84fc','5b13563073a95faa05c9da4f77c0b3a8','0fab2ef186a2a74edc98d16427d4d61a'
    )
)

SELECT * FROM fct_service_data_and_operating_expenses_time_series_by_mode
