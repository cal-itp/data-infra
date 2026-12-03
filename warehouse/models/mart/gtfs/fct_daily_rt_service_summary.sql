{{
    config(
        materialized='table',
        cluster_by=['service_date']
    )
}}

WITH rt_route_summary AS (
    SELECT *
    FROM {{ ref('fct_daily_schedule_rt_route_direction_summary') }}
    WHERE n_vp_trips > 0 OR n_tu_trips > 0
    -- filter to only where RT was present
    -- this table aggregates across vp_base64_url, tu_base64_url
    -- and handles the fact that trips may not have both tu and vp
    -- but we want to see the quartet together
),

-- add this to make sure we correctly link quartets
dim_provider_gtfs_data AS (
    SELECT
        schedule_gtfs_dataset_key,
        MAX(vehicle_positions_gtfs_dataset_key) AS vp_gtfs_dataset_key,
        MAX(trip_updates_gtfs_dataset_key) AS tu_gtfs_dataset_key,
        _valid_from_service_date,
        _valid_to_service_date,

    FROM `cal-itp-data-infra.mart_transit_database.dim_provider_gtfs_data`--{{ ref('dim_provider_gtfs_data') }}
    GROUP BY 1, 4, 5
),

tu_aggregation AS (
    SELECT
        service_date,
        schedule_gtfs_dataset_key,

        tu_base64_url,
        tu_name,
        tu_gtfs_dataset_key,

        -- trip updates
        SUM(tu_num_distinct_updates) AS tu_num_distinct_updates,
        SUM(n_tu_trips) AS n_tu_trips,
        COUNT(DISTINCT IF(appeared_in_tu IS TRUE, route_id, NULL)) AS n_tu_routes,
        SUM(tu_extract_duration_minutes) AS tu_extract_duration_minutes,
        ROUND(
            SAFE_DIVIDE(SUM(tu_num_distinct_updates),
            SUM(tu_extract_duration_minutes)
        ), 2) AS tu_messages_per_minute,
    FROM rt_route_summary
    WHERE appeared_in_tu
    GROUP BY 1, 2, 3, 4, 5
),

vp_aggregation AS (
    SELECT
        service_date,
        schedule_gtfs_dataset_key,

        vp_gtfs_dataset_key,
        vp_name,
        vp_base64_url,

        -- vehicle positions
        SUM(vp_num_distinct_updates) AS vp_num_distinct_updates,
        SUM(n_vp_trips) AS n_vp_trips,
        COUNT(DISTINCT IF(appeared_in_vp IS TRUE, route_id, NULL)) AS n_vp_routes,
        SUM(vp_extract_duration_minutes) AS vp_extract_duration_minutes,
        ROUND(
            SAFE_DIVIDE(SUM(vp_num_distinct_updates),
            SUM(vp_extract_duration_minutes)
        ), 2) AS vp_messages_per_minute,
    FROM rt_route_summary
    WHERE appeared_in_vp
    GROUP BY 1, 2, 3, 4, 5
),


schedule_aggregation AS (
    SELECT
        service_date,
        schedule_base64_url,
        schedule_name,
        rt_route_summary.schedule_gtfs_dataset_key,
        feed_key,
        dim_provider_gtfs_data.tu_gtfs_dataset_key,
        dim_provider_gtfs_data.vp_gtfs_dataset_key,
        MAX(dim_provider_gtfs_data._valid_from_service_date) AS _valid_from_service_date,

        SUM(n_trips) AS n_trips,
        COUNT(DISTINCT route_id) AS n_routes,

        LOGICAL_OR(appeared_in_tu) AS appeared_in_tu,
        LOGICAL_OR(appeared_in_vp) AS appeared_in_vp,
    FROM rt_route_summary
    INNER JOIN dim_provider_gtfs_data
        ON rt_route_summary.schedule_gtfs_dataset_key = dim_provider_gtfs_data.schedule_gtfs_dataset_key
        AND rt_route_summary.service_date BETWEEN dim_provider_gtfs_data._valid_from_service_date AND dim_provider_gtfs_data._valid_to_service_date
    GROUP BY 1, 2, 3, 4, 5, 6, 7
),

schedule_aggregation_deduped AS (
    SELECT
        *
    FROM schedule_aggregation
    QUALIFY ROW_NUMBER() OVER(
        PARTITION BY service_date, schedule_gtfs_dataset_key
        ORDER BY DATE_DIFF(service_date, _valid_from_service_date, DAY)
    ) = 1
),

summarize_service AS (
    SELECT
        schedule.service_date,
        schedule.schedule_base64_url,
        schedule.schedule_name,
        schedule.schedule_gtfs_dataset_key,
        schedule.feed_key,

        tu.tu_base64_url,
        tu.tu_name,
        tu.tu_gtfs_dataset_key,
        vp.vp_gtfs_dataset_key,
        vp.vp_name,
        vp.vp_base64_url,

        schedule.n_trips,
        schedule.n_routes,
        schedule.appeared_in_tu,
        schedule.appeared_in_vp,

        -- trip updates
        tu.tu_num_distinct_updates,
        tu.n_tu_trips,
        tu.n_tu_routes,
        tu.tu_extract_duration_minutes,
        tu.tu_messages_per_minute,

        -- vehicle positions
        vp.vp_num_distinct_updates,
        vp.n_vp_trips,
        vp.n_vp_routes,
        vp.vp_extract_duration_minutes,
        vp.vp_messages_per_minute,

    FROM schedule_aggregation_deduped AS schedule
    LEFT JOIN tu_aggregation AS tu
        USING (service_date, schedule_gtfs_dataset_key, tu_gtfs_dataset_key)
    LEFT JOIN vp_aggregation AS vp
         USING (service_date, schedule_gtfs_dataset_key, vp_gtfs_dataset_key)
)

SELECT * FROM summarize_service
