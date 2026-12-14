{{
    config(
        materialized='view',
        partition_by={
            'field': 'month_first_day',
            'data_type': 'date',
            'granularity': 'month'
        },
        cluster_by=['month_first_day', 'tu_base64_url', 'tu_name'],
    )
}}

WITH daily_tu_stops AS (
    SELECT
        DATE_TRUNC(service_date, MONTH) AS month_first_day,
        EXTRACT(YEAR FROM service_date) AS year,
        EXTRACT(MONTH FROM service_date) AS month,
        {{ generate_day_type('service_date') }} AS day_type,
        *,
    FROM {{ ref('fct_daily_trip_updates_stop_metrics') }}
),

prediction_error_by_operator AS (
    {{ get_percentiles_by_group(
        'daily_tu_stops',
        ('month_first_day', 'day_type', 'base64_url', 'schedule_base64_url', 'stop_id'),
        array_col='prediction_error_by_minute_array',
        decimals=1)
    }}
),

scaled_prediction_error_by_operator AS (
    {{ get_percentiles_by_group(
        'daily_tu_stops',
        ('month_first_day', 'day_type', 'base64_url', 'schedule_base64_url', 'stop_id'),
        array_col='scaled_prediction_error_by_minute_array',
        decimals=3)
    }}
),

-- select only positive values for array (only do it on unscaled)
prediction_errors_subset AS ( -- noqa: L045
	SELECT
		month_first_day,
		day_type,
		base64_url,
		schedule_base64_url,
        stop_id,
	    ARRAY(
            SELECT pe FROM UNNEST(prediction_error_by_minute_array) AS pe WHERE pe > 0
        ) AS pos_prediction_error,
	    ARRAY(
            SELECT pe FROM UNNEST(prediction_error_by_minute_array) AS pe WHERE pe < 0
        ) AS neg_prediction_error,
	FROM daily_tu_stops
),

pos_prediction_errors AS (
    {{ get_percentiles_by_group(
        'prediction_errors_subset',
        ('month_first_day', 'day_type',
        'base64_url', 'schedule_base64_url', 'stop_id'),
        array_col='pos_prediction_error',
        decimals=1)
    }}
),

neg_prediction_errors AS (
    {{ get_percentiles_by_group(
        'prediction_errors_subset',
        ('month_first_day', 'day_type',
        'base64_url', 'schedule_base64_url', 'stop_id'),
        array_col='neg_prediction_error',
        decimals=1)
    }}
),

prediction_array_results AS (
    SELECT
        month_first_day,
        day_type,
        base64_url,
        schedule_base64_url,
        stop_id,

        pe.value_array AS prediction_error_sec_array,
        pe.value_percentile_array AS prediction_error_sec_percentile_array,
        spe.value_array AS scaled_prediction_error_sec_array,

        -- there seems to be some null elements in the pos/neg ones, why? isolating this join to where data is complete hasn't made this go away
        ARRAY(
            SELECT
                COALESCE(pe, 0) AS pe
                FROM UNNEST(pos_pe.value_array) AS pe
        ) AS pos_prediction_error_sec_array,
        ARRAY(
            SELECT
                COALESCE(pe, 0) AS pe
                FROM UNNEST(neg_pe.value_array) AS pe
        ) AS neg_prediction_error_sec_array,
		-- do this because the Newmark paper plots these arrays
		-- to create the charts where smaller errors (closer to zero) are better,
		-- the larger positive errors reverse the percentiles them so that the 10th percentile has larger values
		ARRAY_REVERSE(pos_pe.value_percentile_array) AS pos_prediction_error_sec_percentile_array

    FROM prediction_error_by_operator AS pe
    INNER JOIN scaled_prediction_error_by_operator AS spe
        USING (month_first_day, day_type, base64_url, schedule_base64_url, stop_id)
    LEFT JOIN pos_prediction_errors AS pos_pe --not sure if filtering impacts rows disappearing, use left join for now
        USING (month_first_day, day_type, base64_url, schedule_base64_url, stop_id)
    LEFT JOIN neg_prediction_errors AS neg_pe
        USING (month_first_day, day_type, base64_url, schedule_base64_url, stop_id)
),

daily_summary AS (
    SELECT
        month_first_day,
        month,
        year,
		day_type,
    	schedule_name,
        schedule_base64_url,
		base64_url AS tu_base64_url,
        tu_name,

        stop_id,
        stop_key,

        AVG(avg_prediction_error_sec) AS avg_prediction_error_sec,

        SUM(n_tu_accurate_minutes) AS n_tu_accurate_minutes,
        SUM(n_tu_complete_minutes) AS n_tu_complete_minutes,

        SUM(n_tu_minutes_available) AS n_tu_minutes_available,
        ROUND(AVG(avg_prediction_spread_minutes), 2) AS avg_prediction_spread_minutes,
        SUM(n_predictions) AS n_predictions,

        SUM(n_predictions_early) AS n_predictions_early,
        SUM(n_predictions_ontime) AS n_predictions_ontime,
        SUM(n_predictions_late) AS n_predictions_late,

        COUNT(DISTINCT key) AS n_tu_stops,

        COUNT(DISTINCT service_date) AS n_days,
        COUNT(DISTINCT feed_key) AS n_feeds,

    FROM daily_tu_stops
    GROUP BY 1, 2, 3, 4, 5, 6, 7, 8, 9, 10
),

-- join all calculated trip update metrics
monthly_tu_stop_metrics AS (
    SELECT
        daily_summary.*,

        prediction_array_results.* EXCEPT(month_first_day, day_type, base64_url, schedule_base64_url, stop_id),

        dim_stops.pt_geom,
        dim_stops.stop_name,

    FROM daily_summary
    LEFT JOIN prediction_array_results
        ON daily_summary.month_first_day = prediction_array_results.month_first_day
        AND daily_summary.day_type = prediction_array_results.day_type
        AND daily_summary.tu_base64_url = prediction_array_results.base64_url
        AND daily_summary.schedule_base64_url = prediction_array_results.schedule_base64_url
        AND daily_summary.stop_id = prediction_array_results.stop_id
    INNER JOIN {{ ref('dim_stops') }} AS dim_stops
       ON daily_summary.stop_key = dim_stops.key
)

SELECT * FROM monthly_tu_stop_metrics
