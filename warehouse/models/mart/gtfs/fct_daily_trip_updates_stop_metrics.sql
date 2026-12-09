{{
    config(
        materialized='view',
        partition_by={
            'field': 'service_date',
            'data_type': 'date',
            'granularity': 'day'
        },
        cluster_by=['tu_base64_url', 'tu_name', 'schedule_base64_url', 'schedule_name'],
    )
}}

WITH daily_tu_stop_metrics AS (
    SELECT
        tu.*,
        rt_feeds.tu_name,

    FROM {{ ref('fct_trip_updates_stop_metrics') }} AS tu
    -- fct_trip_updates_stop_metrics not be present for each date, only 1 week per month
    INNER JOIN {{ ref('fct_daily_rt_service_summary') }} AS rt_feeds
        ON tu.service_date = rt_feeds.service_date
        AND tu.base64_url = rt_feeds.tu_base64_url
),

scheduled_stops AS (
    SELECT
        stops.key,
        stops.service_date,
        stops.feed_key,
        feeds.gtfs_dataset_key AS schedule_gtfs_dataset_key,
        feeds.base64_url AS schedule_base64_url,
        feeds.gtfs_dataset_name AS schedule_name,
        feeds._feed_valid_from,

        stop_id,
        stop_name,
        stop_key,
        pt_geom,

    FROM {{ ref('fct_daily_scheduled_stops') }}  AS stops
    INNER JOIN {{ ref('fct_daily_schedule_feeds')}} AS feeds
        ON stops.service_date = feeds.date
        AND stops.feed_key = feeds.feed_key
),

-- join tu with scheduled stops (tu is the one with fewer dates, do inner join)
tu_join AS (
    SELECT
        scheduled_stops.*,
        daily_tu_stop_metrics.* EXCEPT(service_date, schedule_base64_url, stop_id),
    FROM daily_tu_stop_metrics
    INNER JOIN scheduled_stops
        ON daily_tu_stop_metrics.service_date = scheduled_stops.service_date
        AND daily_tu_stop_metrics.schedule_base64_url = scheduled_stops.schedule_base64_url
        AND daily_tu_stop_metrics.stop_id = scheduled_stops.stop_id
)

SELECT * FROM tu_join
