
{{
    config(
        materialized='table',
        schema='mart_rag'
    )
}}

WITH source_data AS (

    SELECT *
    FROM {{ ref('int_community_air_quality_trends') }}

),

-- Overall Air Quality

overall_quality AS (

    SELECT
        *,

        CASE
            WHEN selected_data_method = 'AQICN'
                 AND latest_aqi IS NOT NULL
            THEN CONCAT(
                'The current air quality is ',
                CASE
                    WHEN latest_aqi <= 50 THEN 'excellent'
                    WHEN latest_aqi <= 100 THEN 'good'
                    WHEN latest_aqi <= 150 THEN 'lightly polluted'
                    WHEN latest_aqi <= 200 THEN 'moderately polluted'
                    WHEN latest_aqi <= 300 THEN 'heavily polluted'
                    ELSE 'severely polluted'
                END,
                ', with an AQI of ',
                CAST(ROUND(latest_aqi, 0) AS STRING),
                '.'
            )

            WHEN selected_data_method = 'OPEN_METEO'
            THEN CONCAT(
                'The overall air quality profile is characterized by ',
                CASE
                    WHEN avg_pm25_30d IS NULL
                     AND avg_pm10_30d IS NULL
                     AND avg_no2_30d IS NULL
                     AND avg_o3_30d IS NULL
                     AND avg_so2_30d IS NULL
                     AND avg_co_30d IS NULL
                    THEN 'insufficient pollutant measurements to assess current conditions.'

                    WHEN avg_pm25_30d IS NOT NULL
                     AND avg_pm25_30d >= 35
                    THEN 'relatively elevated fine particulate matter concentrations.'

                    WHEN avg_pm10_30d IS NOT NULL
                     AND avg_pm10_30d >= 70
                    THEN 'relatively elevated particulate matter concentrations.'

                    ELSE
                        'the available pollutant concentration profile.'
                END
            )

            ELSE
                'Overall air quality conditions cannot currently be determined.'
        END AS overall_air_quality_summary

    FROM source_data

),

-- Pollutant Concentration Description

pollutant_profile AS (

    SELECT
        *,

        CONCAT(

            CASE
                WHEN avg_pm25_30d IS NOT NULL
                THEN CONCAT(
                    'PM2.5 has a 30-day average concentration of ',
                    CAST(ROUND(avg_pm25_30d, 2) AS STRING),
                    ' µg/m³, indicating ',
                    CASE
                        WHEN avg_pm25_30d <= 15 THEN 'relatively low levels.'
                        WHEN avg_pm25_30d <= 35 THEN 'moderate levels.'
                        WHEN avg_pm25_30d <= 75 THEN 'elevated levels.'
                        ELSE 'high levels.'
                    END,
                    ' '
                )
                ELSE ''
            END,

            CASE
                WHEN avg_pm10_30d IS NOT NULL
                THEN CONCAT(
                    'PM10 has a 30-day average concentration of ',
                    CAST(ROUND(avg_pm10_30d, 2) AS STRING),
                    ' µg/m³, indicating ',
                    CASE
                        WHEN avg_pm10_30d <= 50 THEN 'relatively low levels.'
                        WHEN avg_pm10_30d <= 70 THEN 'moderate levels.'
                        WHEN avg_pm10_30d <= 150 THEN 'elevated levels.'
                        ELSE 'high levels.'
                    END,
                    ' '
                )
                ELSE ''
            END,

            CASE
                WHEN avg_no2_30d IS NOT NULL
                THEN CONCAT(
                    'NO2 has a 30-day average concentration of ',
                    CAST(ROUND(avg_no2_30d, 2) AS STRING),
                    ' µg/m³, indicating ',
                    CASE
                        WHEN avg_no2_30d <= 20 THEN 'relatively low levels.'
                        WHEN avg_no2_30d <= 40 THEN 'moderate levels.'
                        WHEN avg_no2_30d <= 80 THEN 'elevated levels.'
                        ELSE 'high levels.'
                    END,
                    ' '
                )
                ELSE ''
            END,

            CASE
                WHEN avg_o3_30d IS NOT NULL
                THEN CONCAT(
                    'O3 has a 30-day average concentration of ',
                    CAST(ROUND(avg_o3_30d, 2) AS STRING),
                    ' µg/m³, indicating ',
                    CASE
                        WHEN avg_o3_30d <= 60 THEN 'relatively low levels.'
                        WHEN avg_o3_30d <= 100 THEN 'moderate levels.'
                        WHEN avg_o3_30d <= 160 THEN 'elevated levels.'
                        ELSE 'high levels.'
                    END,
                    ' '
                )
                ELSE ''
            END,

            CASE
                WHEN avg_so2_30d IS NOT NULL
                THEN CONCAT(
                    'SO2 has a 30-day average concentration of ',
                    CAST(ROUND(avg_so2_30d, 2) AS STRING),
                    ' µg/m³, indicating ',
                    CASE
                        WHEN avg_so2_30d <= 20 THEN 'relatively low levels.'
                        WHEN avg_so2_30d <= 50 THEN 'moderate levels.'
                        WHEN avg_so2_30d <= 150 THEN 'elevated levels.'
                        ELSE 'high levels.'
                    END,
                    ' '
                )
                ELSE ''
            END,

            CASE
                WHEN avg_co_30d IS NOT NULL
                THEN CONCAT(
                    'CO has a 30-day average concentration of ',
                    CAST(ROUND(avg_co_30d, 2) AS STRING),
                    ' mg/m³, indicating ',
                    CASE
                        WHEN avg_co_30d <= 1 THEN 'relatively low levels.'
                        WHEN avg_co_30d <= 2 THEN 'moderate levels.'
                        WHEN avg_co_30d <= 5 THEN 'elevated levels.'
                        ELSE 'high levels.'
                    END,
                    ' '
                )
                ELSE ''
            END,

            CASE
                WHEN avg_pm25_30d IS NULL
                 AND avg_pm10_30d IS NULL
                 AND avg_no2_30d IS NULL
                 AND avg_o3_30d IS NULL
                 AND avg_so2_30d IS NULL
                 AND avg_co_30d IS NULL
                THEN
                    'No sufficient pollutant concentration measurements are available.'
                ELSE ''
            END

        ) AS pollutant_summary

    FROM overall_quality

),

-- Historical Air Quality Trends
trend_semantic AS (

    SELECT
        *,

        CONCAT(

            -- AQICN: AQI trends
            CASE
                WHEN selected_data_method = 'AQICN'
                 AND avg_aqi_7d IS NOT NULL
                 AND avg_aqi_30d IS NOT NULL
                THEN CONCAT(
                    'The average AQI over the past 7 days was ',
                    CAST(ROUND(avg_aqi_7d, 1) AS STRING),
                    ', compared with ',
                    CAST(ROUND(avg_aqi_30d, 1) AS STRING),
                    ' over the past 30 days. ',
                    CASE
                        WHEN avg_aqi_7d < avg_aqi_30d
                            THEN 'Air quality has recently improved.'
                        WHEN avg_aqi_7d > avg_aqi_30d
                            THEN 'Air quality has recently deteriorated.'
                        ELSE
                            'Air quality has remained relatively stable.'
                    END,
                    ' '
                )
                ELSE ''
            END,

            -- Open-Meteo: PM2.5 trends
            CASE
                WHEN selected_data_method = 'OPEN_METEO'
                 AND avg_pm25_30d IS NOT NULL
                 AND avg_pm25_90d IS NOT NULL
                THEN CONCAT(
                    'The 30-day average PM2.5 concentration was ',
                    CAST(ROUND(avg_pm25_30d, 2) AS STRING),
                    ' µg/m³, compared with ',
                    CAST(ROUND(avg_pm25_90d, 2) AS STRING),
                    ' µg/m³ over the past 90 days. ',
                    CASE
                        WHEN avg_pm25_30d < avg_pm25_90d
                            THEN 'PM2.5 concentrations have recently decreased.'
                        WHEN avg_pm25_30d > avg_pm25_90d
                            THEN 'PM2.5 concentrations have recently increased.'
                        ELSE
                            'PM2.5 concentrations have remained relatively stable.'
                    END,
                    ' '
                )
                ELSE ''
            END,

            -- Other pollutant trends
            CASE
                WHEN avg_pm10_30d IS NOT NULL
                 AND avg_pm10_90d IS NOT NULL
                THEN CONCAT(
                    'PM10 concentrations have ',
                    CASE
                        WHEN avg_pm10_30d < avg_pm10_90d THEN 'decreased'
                        WHEN avg_pm10_30d > avg_pm10_90d THEN 'increased'
                        ELSE 'remained stable'
                    END,
                    ' compared with the 90-day average. '
                )
                ELSE ''
            END,

            CASE
                WHEN avg_no2_30d IS NOT NULL
                 AND avg_no2_90d IS NOT NULL
                THEN CONCAT(
                    'NO2 concentrations have ',
                    CASE
                        WHEN avg_no2_30d < avg_no2_90d THEN 'decreased'
                        WHEN avg_no2_30d > avg_no2_90d THEN 'increased'
                        ELSE 'remained stable'
                    END,
                    ' compared with the 90-day average. '
                )
                ELSE ''
            END,

            CASE
                WHEN avg_o3_30d IS NOT NULL
                 AND avg_o3_90d IS NOT NULL
                THEN CONCAT(
                    'O3 concentrations have ',
                    CASE
                        WHEN avg_o3_30d < avg_o3_90d THEN 'decreased'
                        WHEN avg_o3_30d > avg_o3_90d THEN 'increased'
                        ELSE 'remained stable'
                    END,
                    ' compared with the 90-day average. '
                )
                ELSE ''
            END,

            CASE
                WHEN avg_so2_30d IS NOT NULL
                 AND avg_so2_90d IS NOT NULL
                THEN CONCAT(
                    'SO2 concentrations have ',
                    CASE
                        WHEN avg_so2_30d < avg_so2_90d THEN 'decreased'
                        WHEN avg_so2_30d > avg_so2_90d THEN 'increased'
                        ELSE 'remained stable'
                    END,
                    ' compared with the 90-day average. '
                )
                ELSE ''
            END,

            CASE
                WHEN avg_co_30d IS NOT NULL
                 AND avg_co_90d IS NOT NULL
                THEN CONCAT(
                    'CO concentrations have ',
                    CASE
                        WHEN avg_co_30d < avg_co_90d THEN 'decreased'
                        WHEN avg_co_30d > avg_co_90d THEN 'increased'
                        ELSE 'remained stable'
                    END,
                    ' compared with the 90-day average. '
                )
                ELSE ''
            END

        ) AS air_quality_trend_summary

    FROM pollutant_profile

)

-- ============================================================
-- 4. Final Community Air Quality Semantic Table
-- ============================================================

SELECT
    community_id,
    community_name,
    selected_data_method,

    overall_air_quality_summary,
    pollutant_summary,
    air_quality_trend_summary,

    CONCAT(
        'Community: ',
        COALESCE(community_name, 'Unknown'),
        '. ',
        overall_air_quality_summary,
        ' ',
        pollutant_summary,
        ' ',
        air_quality_trend_summary
    ) AS air_quality_rag_text,

    latest_measurement_time,
    calculated_at AS source_calculated_at,
    CURRENT_TIMESTAMP() AS generated_at

FROM trend_semantic
