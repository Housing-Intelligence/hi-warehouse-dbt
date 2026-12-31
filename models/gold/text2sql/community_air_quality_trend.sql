{{
    config(
        materialized='view',
        schema='gold_text2sql'
    )
}}

SELECT
    -- Community identifiers
    community_id,
    community_name,
    selected_data_method,

    -- Latest observation
    latest_measurement_time,
    latest_aqi,
    latest_dominant_pollutant,

    -- Latest pollutant measurements
    latest_pm25,
    latest_pm10,
    latest_no2,
    latest_o3,
    latest_so2,
    latest_co,

    -- AQI trends: 7 days
    avg_aqi_7d,
    max_aqi_7d,
    min_aqi_7d,
    p95_aqi_7d,

    -- AQI trends: 30 days
    avg_aqi_30d,
    max_aqi_30d,
    min_aqi_30d,
    p95_aqi_30d,

    -- AQI trends: 90 days
    avg_aqi_90d,
    max_aqi_90d,
    min_aqi_90d,
    p95_aqi_90d,

    -- Pollutant averages: 7 days
    avg_pm25_7d,
    avg_pm10_7d,
    avg_no2_7d,
    avg_o3_7d,
    avg_so2_7d,
    avg_co_7d,

    -- Pollutant averages: 30 days
    avg_pm25_30d,
    avg_pm10_30d,
    avg_no2_30d,
    avg_o3_30d,
    avg_so2_30d,
    avg_co_30d,

    -- Pollutant averages: 90 days
    avg_pm25_90d,
    avg_pm10_90d,
    avg_no2_90d,
    avg_o3_90d,
    avg_so2_90d,
    avg_co_90d,

    -- AQI observation coverage
    observed_hours_7d,
    observed_hours_30d,
    observed_hours_90d,
    aqi_coverage_pct_7d,
    aqi_coverage_pct_30d,
    aqi_coverage_pct_90d

FROM {{ ref('int_community_air_quality_trends') }}