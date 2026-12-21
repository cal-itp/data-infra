{{ config(materialized = 'table',
    post_hook="{{ payments_enghouse_row_access_policy() }}") }}

WITH taps AS (
    SELECT * FROM {{ ref('stg_enghouse__taps') }}
),

ticket_results AS (
    SELECT
        ticket_results.*,
        -- ride time is the tap time; fall back to created_dttm when the tap is missing
        COALESCE(taps.terminal_date, ticket_results.created_dttm) AS ride_timestamp,
        -- mapping and schedule dates are Pacific calendar dates
        DATE(COALESCE(taps.terminal_date, ticket_results.created_dttm), "America/Los_Angeles") AS ride_date_pacific
    FROM {{ ref('stg_enghouse__ticket_results') }} AS ticket_results
    LEFT JOIN taps
        ON ticket_results.tap_id = taps.tap_id
),

payments_entity_mapping AS (
    SELECT
        * EXCEPT(enghouse_operator_id),
        enghouse_operator_id AS operator_id
    FROM {{ ref('payments_entity_mapping_enghouse') }}
),

fct_daily_schedule_feeds AS (
    SELECT * FROM {{ ref('fct_daily_schedule_feeds') }}
),

dim_gtfs_datasets AS (
    SELECT * FROM {{ ref('dim_gtfs_datasets') }}
),

dim_orgs AS (
    SELECT * FROM {{ ref('dim_organizations') }}
),

dim_agency AS (
    SELECT * FROM {{ ref('dim_agency') }}
),

dim_routes AS (
    SELECT * FROM {{ ref('dim_routes') }}
),

participants_to_routes_and_agency AS (
    SELECT
        map.operator_id,
        map.organization_source_record_id,
        map._in_use_from,
        map._in_use_until,
        feeds.date,
        routes.route_id,
        routes.route_short_name,
        routes.route_long_name,
        agency.agency_id,
        agency.agency_name,
    FROM payments_entity_mapping AS map
    LEFT JOIN dim_gtfs_datasets AS gtfs
        ON map.gtfs_dataset_source_record_id = gtfs.source_record_id
    LEFT JOIN fct_daily_schedule_feeds AS feeds
        ON gtfs.key = feeds.gtfs_dataset_key
    LEFT JOIN dim_routes AS routes
        ON feeds.feed_key = routes.feed_key
    LEFT JOIN dim_agency AS agency
        ON routes.agency_id = agency.agency_id
            AND routes.feed_key = agency.feed_key
),

join_orgs AS (
    SELECT

        ticket_results.operator_id,
        ticket_results.id,
        ticket_results.ticket_id,
        ticket_results.station_name,
        ticket_results.amount,
        ticket_results.nominal_amount,
        ticket_results.clearing_id,
        ticket_results.reason,
        ticket_results.tap_id,
        ticket_results.ticket_type,
        ticket_results.created_dttm,
        ticket_results.line,
        ticket_results.start_station,
        ticket_results.end_station,
        ticket_results.end_dttm,
        ticket_results.ticket_code,
        ticket_results.dt,
        ticket_results._line_number,

        taps.mapping_terminal_id,
        taps.mapping_merchant_id,
        taps.terminal,
        taps.token,
        taps.masked_pan,
        taps.server_date,
        taps.terminal_date,
        taps.tx_number,
        taps.tx_status,
        taps.payment_reference,
        taps.terminal_spdh_code,
        taps.denylist_version,
        taps.currency,
        taps.par,
        taps.fare_mode,
        taps.fare_type,
        taps.fare_value,
        taps.fare_description,
        taps.fare_linked_id,
        taps.gps_longitude,
        taps.gps_latitude,
        taps.gps_altitude,
        taps.vehicle_public_number,
        taps.vehicle_name,
        taps.stop_id,
        taps.stop_name,
        taps.platform_id,
        taps.platform_name,
        taps.zone_id,
        taps.zone_name,
        taps.line_public_number,
        taps.line_name,
        taps.line_direction,
        taps.trip_public_number,
        taps.trip_name,
        taps.service_public_number,
        taps.service_name,
        taps.driver_id,

        dim_orgs.name AS organization_name,
        direct_map.organization_source_record_id,

        -- Common transaction info
        routes.route_long_name,
        routes.route_short_name,
        routes.agency_id,
        routes.agency_name

    FROM ticket_results
    LEFT JOIN taps
        ON ticket_results.tap_id = taps.tap_id
    LEFT JOIN participants_to_routes_and_agency AS routes
        ON routes.operator_id = ticket_results.operator_id
            AND ticket_results.ride_date_pacific = routes.date
            AND routes.route_id = taps.line_public_number
            AND ticket_results.ride_date_pacific
                BETWEEN CAST(routes._in_use_from AS DATE)
                AND CAST(routes._in_use_until AS DATE)
    LEFT JOIN payments_entity_mapping AS direct_map
        ON ticket_results.operator_id = direct_map.operator_id
            AND ticket_results.ride_date_pacific
                BETWEEN CAST(direct_map._in_use_from AS DATE)
                AND CAST(direct_map._in_use_until AS DATE)
    LEFT JOIN dim_orgs
        ON direct_map.organization_source_record_id = dim_orgs.source_record_id
        AND ticket_results.ride_timestamp BETWEEN dim_orgs._valid_from AND dim_orgs._valid_to
),

fct_payments_rides_enghouse AS (
    SELECT
        operator_id,
        id,
        ticket_id,
        station_name,
        amount,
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
        dt,
        _line_number,
        mapping_terminal_id,
        mapping_merchant_id,
        terminal,
        token,
        masked_pan,
        server_date,
        terminal_date,
        tx_number,
        tx_status,
        payment_reference,
        terminal_spdh_code,
        denylist_version,
        currency,
        par,
        fare_mode,
        fare_type,
        fare_value,
        fare_description,
        fare_linked_id,
        gps_longitude,
        gps_latitude,
        gps_altitude,
        vehicle_public_number,
        vehicle_name,
        stop_id,
        stop_name,
        platform_id,
        platform_name,
        zone_id,
        zone_name,
        line_public_number,
        line_name,
        line_direction,
        trip_public_number,
        trip_name,
        service_public_number,
        service_name,
        driver_id,
        organization_name,
        organization_source_record_id,
        route_long_name,
        route_short_name,
        agency_id,
        agency_name
    FROM join_orgs
)

SELECT * FROM fct_payments_rides_enghouse
