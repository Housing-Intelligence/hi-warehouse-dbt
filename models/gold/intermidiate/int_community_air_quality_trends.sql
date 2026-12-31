
{{
    config(
        materialized='table',
        schema='gold_intermediate'
    )
}}

WITH community_mapping AS (

    SELECT
        community_id,
        community_name,
        selected_data_method,
        location_id,
        location_type,
        distance_m,
        mapping_rank,
        idw_weight_normalized

    FROM {{ ref('int_community_air_quality_stations') }}

),

-- ============================================================
-- 1. Retrieve mapped Silver observations from the last 90 days
-- ============================================================

silver_observations AS (

    SELECT
        m.community_id,
        m.community_name,
        m.selected_data_method,

        m.location_id,
        m.location_type,
        m.mapping_rank,
        m.idw_weight_normalized,

        s.measurement_time,
        DATE_TRUNC('HOUR', s.measurement_time) AS measurement_hour,

        s.aqi,
        s.dominant_pollutant,

        s.pm25,
        s.pm10,
        s.no2,
        s.o3,
        s.so2,
        s.co

    FROM community_mapping m

    INNER JOIN {{ source('dim_data', 'air_quality_union') }} s

        ON m.location_id = CAST(s.location_id AS STRING)

       AND UPPER(TRIM(m.location_type)) =
           UPPER(TRIM(s.location_type))

       AND (
            (
                m.selected_data_method = 'AQICN'
                AND UPPER(TRIM(s.source)) = 'AQICN'
            )

            OR

            (
                m.selected_data_method = 'OPEN_METEO'
                AND UPPER(TRIM(s.source)) = 'OPEN_METEO'
            )
       )

    WHERE s.measurement_time >=
          CURRENT_TIMESTAMP() - INTERVAL 90 DAYS

      AND s.measurement_time <= CURRENT_TIMESTAMP()

),

-- ============================================================
-- 2. Hourly Community-level numeric aggregation
--    AQICN: one station, no spatial interpolation needed for AQI
--    Open-Meteo: IDW interpolation for pollutant measurements
-- ============================================================

hourly_numeric AS (

    SELECT
        community_id,
        community_name,
        selected_data_method,
        measurement_hour,

        -- AQI: AQICN only
        CASE
            WHEN selected_data_method = 'AQICN'
            THEN MAX(aqi)
            ELSE CAST(NULL AS DOUBLE)
        END AS aqi,

        -- PM2.5
        SUM(
            CASE
                WHEN pm25 IS NOT NULL
                THEN pm25 * idw_weight_normalized
            END
        )
        /
        NULLIF(
            SUM(
                CASE
                    WHEN pm25 IS NOT NULL
                    THEN idw_weight_normalized
                END
            ),
            0
        ) AS pm25,

        -- PM10
        SUM(
            CASE
                WHEN pm10 IS NOT NULL
                THEN pm10 * idw_weight_normalized
            END
        )
        /
        NULLIF(
            SUM(
                CASE
                    WHEN pm10 IS NOT NULL
                    THEN idw_weight_normalized
                END
            ),
            0
        ) AS pm10,

        -- NO2
        SUM(
            CASE
                WHEN no2 IS NOT NULL
                THEN no2 * idw_weight_normalized
            END
        )
        /
        NULLIF(
            SUM(
                CASE
                    WHEN no2 IS NOT NULL
                    THEN idw_weight_normalized
                END
            ),
            0
        ) AS no2,

        -- O3
        SUM(
            CASE
                WHEN o3 IS NOT NULL
                THEN o3 * idw_weight_normalized
            END
        )
        /
        NULLIF(
            SUM(
                CASE
                    WHEN o3 IS NOT NULL
                    THEN idw_weight_normalized
                END
            ),
            0
        ) AS o3,

        -- SO2
        SUM(
            CASE
                WHEN so2 IS NOT NULL
                THEN so2 * idw_weight_normalized
            END
        )
        /
        NULLIF(
            SUM(
                CASE
                    WHEN so2 IS NOT NULL
                    THEN idw_weight_normalized
                END
            ),
            0
        ) AS so2,

        -- CO
        SUM(
            CASE
                WHEN co IS NOT NULL
                THEN idw_weight_normalized
            END
        )
        /
        NULLIF(
            SUM(
                CASE
                    WHEN co IS NOT NULL
                    THEN co * idw_weight_normalized
                END
            ),
            0
        ) AS co

    FROM silver_observations

    GROUP BY
        community_id,
        community_name,
        selected_data_method,
        measurement_hour

),

-- ============================================================
-- 3. Dominant pollutant weighted voting
--    Categorical data, not numeric interpolation
-- ============================================================

pollutant_votes AS (

    SELECT
        community_id,
        measurement_hour,

        UPPER(TRIM(dominant_pollutant)) AS dominant_pollutant,

        SUM(idw_weight_normalized) AS vote_weight

    FROM silver_observations

    WHERE dominant_pollutant IS NOT NULL
      AND TRIM(dominant_pollutant) <> ''

    GROUP BY
        community_id,
        measurement_hour,
        UPPER(TRIM(dominant_pollutant))

),

pollutant_ranked AS (

    SELECT
        *,

        ROW_NUMBER() OVER (
            PARTITION BY community_id, measurement_hour
            ORDER BY vote_weight DESC, dominant_pollutant ASC
        ) AS pollutant_rank

    FROM pollutant_votes

),

hourly_dominant_pollutant AS (

    SELECT
        community_id,
        measurement_hour,
        dominant_pollutant

    FROM pollutant_ranked

    WHERE pollutant_rank = 1

),

-- ============================================================
-- 4. Final hourly Community-level observations
-- ============================================================

hourly_values AS (

    SELECT
        h.community_id,
        h.community_name,
        h.selected_data_method,
        h.measurement_hour,

        h.aqi,

        CASE
            WHEN h.selected_data_method = 'AQICN'
            THEN p.dominant_pollutant
            ELSE NULL
        END AS dominant_pollutant,

        h.pm25,
        h.pm10,
        h.no2,
        h.o3,
        h.so2,
        h.co

    FROM hourly_numeric h

    LEFT JOIN hourly_dominant_pollutant p

        ON h.community_id = p.community_id
       AND h.measurement_hour = p.measurement_hour

),

-- ============================================================
-- 5. Latest observation per Community
-- ============================================================

latest_observation AS (

    SELECT *

    FROM (

        SELECT
            *,

            ROW_NUMBER() OVER (
                PARTITION BY community_id
                ORDER BY measurement_hour DESC
            ) AS row_num

        FROM hourly_values

    )

    WHERE row_num = 1

),

-- ============================================================
-- 6. Community-level trend statistics
-- ============================================================

trend_statistics AS (

    SELECT
        community_id,
        community_name,
        selected_data_method,

        MAX(measurement_hour) AS latest_measurement_time,

        -- ====================================================
        -- AQI: 7 days (AQICN only)
        -- ====================================================

        AVG(
            CASE
                WHEN measurement_hour >=
                     CURRENT_TIMESTAMP() - INTERVAL 7 DAYS
                THEN aqi
            END
        ) AS avg_aqi_7d,

        MAX(
            CASE
                WHEN measurement_hour >=
                     CURRENT_TIMESTAMP() - INTERVAL 7 DAYS
                THEN aqi
            END
        ) AS max_aqi_7d,

        MIN(
            CASE
                WHEN measurement_hour >=
                     CURRENT_TIMESTAMP() - INTERVAL 7 DAYS
                THEN aqi
            END
        ) AS min_aqi_7d,

        PERCENTILE_APPROX(
            CASE
                WHEN measurement_hour >=
                     CURRENT_TIMESTAMP() - INTERVAL 7 DAYS
                THEN aqi
            END,
            0.95
        ) AS p95_aqi_7d,

        -- ====================================================
        -- AQI: 30 days (AQICN only)
        -- ====================================================

        AVG(
            CASE
                WHEN measurement_hour >=
                     CURRENT_TIMESTAMP() - INTERVAL 30 DAYS
                THEN aqi
            END
        ) AS avg_aqi_30d,

        MAX(
            CASE
                WHEN measurement_hour >=
                     CURRENT_TIMESTAMP() - INTERVAL 30 DAYS
                THEN aqi
            END
        ) AS max_aqi_30d,

        MIN(
            CASE
                WHEN measurement_hour >=
                     CURRENT_TIMESTAMP() - INTERVAL 30 DAYS
                THEN aqi
            END
        ) AS min_aqi_30d,

        PERCENTILE_APPROX(
            CASE
                WHEN measurement_hour >=
                     CURRENT_TIMESTAMP() - INTERVAL 30 DAYS
                THEN aqi
            END,
            0.95
        ) AS p95_aqi_30d,

        -- ====================================================
        -- AQI: 90 days (AQICN only)
        -- ====================================================

        AVG(aqi) AS avg_aqi_90d,
        MAX(aqi) AS max_aqi_90d,
        MIN(aqi) AS min_aqi_90d,

        PERCENTILE_APPROX(
            aqi,
            0.95
        ) AS p95_aqi_90d,

        -- ====================================================
        -- Pollutants: 7 days
        -- ====================================================

        AVG(
            CASE WHEN measurement_hour >=
                CURRENT_TIMESTAMP() - INTERVAL 7 DAYS
                THEN pm25 END
        ) AS avg_pm25_7d,

        AVG(
            CASE WHEN measurement_hour >=
                CURRENT_TIMESTAMP() - INTERVAL 7 DAYS
                THEN pm10 END
        ) AS avg_pm10_7d,

        AVG(
            CASE WHEN measurement_hour >=
                CURRENT_TIMESTAMP() - INTERVAL 7 DAYS
                THEN no2 END
        ) AS avg_no2_7d,

        AVG(
            CASE WHEN measurement_hour >=
                CURRENT_TIMESTAMP() - INTERVAL 7 DAYS
                THEN o3 END
        ) AS avg_o3_7d,

        AVG(
            CASE WHEN measurement_hour >=
                CURRENT_TIMESTAMP() - INTERVAL 7 DAYS
                THEN so2 END
        ) AS avg_so2_7d,

        AVG(
            CASE WHEN measurement_hour >=
                CURRENT_TIMESTAMP() - INTERVAL 7 DAYS
                THEN co END
        ) AS avg_co_7d,

        -- ====================================================
        -- Pollutants: 30 days
        -- ====================================================

        AVG(
            CASE WHEN measurement_hour >=
                CURRENT_TIMESTAMP() - INTERVAL 30 DAYS
                THEN pm25 END
        ) AS avg_pm25_30d,

        AVG(
            CASE WHEN measurement_hour >=
                CURRENT_TIMESTAMP() - INTERVAL 30 DAYS
                THEN pm10 END
        ) AS avg_pm10_30d,

        AVG(
            CASE WHEN measurement_hour >=
                CURRENT_TIMESTAMP() - INTERVAL 30 DAYS
                THEN no2 END
        ) AS avg_no2_30d,

        AVG(
            CASE WHEN measurement_hour >=
                CURRENT_TIMESTAMP() - INTERVAL 30 DAYS
                THEN o3 END
        ) AS avg_o3_30d,

        AVG(
            CASE WHEN measurement_hour >=
                CURRENT_TIMESTAMP() - INTERVAL 30 DAYS
                THEN so2 END
        ) AS avg_so2_30d,

        AVG(
            CASE WHEN measurement_hour >=
                CURRENT_TIMESTAMP() - INTERVAL 30 DAYS
                THEN co END
        ) AS avg_co_30d,

        -- ====================================================
        -- Pollutants: 90 days
        -- ====================================================

        AVG(pm25) AS avg_pm25_90d,
        AVG(pm10) AS avg_pm10_90d,
        AVG(no2) AS avg_no2_90d,
        AVG(o3) AS avg_o3_90d,
        AVG(so2) AS avg_so2_90d,
        AVG(co) AS avg_co_90d,

        -- ====================================================
        -- AQI coverage: AQICN only
        -- ====================================================

        CASE
            WHEN selected_data_method = 'AQICN'
            THEN COUNT(
                CASE
                    WHEN measurement_hour >=
                         CURRENT_TIMESTAMP() - INTERVAL 7 DAYS
                     AND aqi IS NOT NULL
                    THEN 1
                END
            )
        END AS observed_hours_7d,

        CASE
            WHEN selected_data_method = 'AQICN'
            THEN COUNT(
                CASE
                    WHEN measurement_hour >=
                         CURRENT_TIMESTAMP() - INTERVAL 30 DAYS
                     AND aqi IS NOT NULL
                    THEN 1
                END
            )
        END AS observed_hours_30d,

        CASE
            WHEN selected_data_method = 'AQICN'
            THEN COUNT(
                CASE
                    WHEN aqi IS NOT NULL
                    THEN 1
                END
            )
        END AS observed_hours_90d

    FROM hourly_values

    GROUP BY
        community_id,
        community_name,
        selected_data_method

)

-- ============================================================
-- 7. Final Community Air Quality Trend Table
-- ============================================================

SELECT
    t.community_id,
    t.community_name,
    t.selected_data_method,

    -- Latest observation
    t.latest_measurement_time,

    l.aqi AS latest_aqi,
    l.dominant_pollutant AS latest_dominant_pollutant,

    l.pm25 AS latest_pm25,
    l.pm10 AS latest_pm10,
    l.no2 AS latest_no2,
    l.o3 AS latest_o3,
    l.so2 AS latest_so2,
    l.co AS latest_co,

    -- AQI trends
    t.avg_aqi_7d,
    t.max_aqi_7d,
    t.min_aqi_7d,
    t.p95_aqi_7d,

    t.avg_aqi_30d,
    t.max_aqi_30d,
    t.min_aqi_30d,
    t.p95_aqi_30d,

    t.avg_aqi_90d,
    t.max_aqi_90d,
    t.min_aqi_90d,
    t.p95_aqi_90d,

    -- 7-day pollutant averages
    t.avg_pm25_7d,
    t.avg_pm10_7d,
    t.avg_no2_7d,
    t.avg_o3_7d,
    t.avg_so2_7d,
    t.avg_co_7d,

    -- 30-day pollutant averages
    t.avg_pm25_30d,
    t.avg_pm10_30d,
    t.avg_no2_30d,
    t.avg_o3_30d,
    t.avg_so2_30d,
    t.avg_co_30d,

    -- 90-day pollutant averages
    t.avg_pm25_90d,
    t.avg_pm10_90d,
    t.avg_no2_90d,
    t.avg_o3_90d,
    t.avg_so2_90d,
    t.avg_co_90d,

    -- AQI coverage
    t.observed_hours_7d,
    t.observed_hours_30d,
    t.observed_hours_90d,

    CASE
        WHEN t.selected_data_method = 'AQICN'
        THEN ROUND(
            LEAST(100.0, t.observed_hours_7d * 100.0 / 168),
            2
        )
    END AS aqi_coverage_pct_7d,

    CASE
        WHEN t.selected_data_method = 'AQICN'
        THEN ROUND(
            LEAST(100.0, t.observed_hours_30d * 100.0 / 720),
            2
        )
    END AS aqi_coverage_pct_30d,

    CASE
        WHEN t.selected_data_method = 'AQICN'
        THEN ROUND(
            LEAST(100.0, t.observed_hours_90d * 100.0 / 2160),
            2
        )
    END AS aqi_coverage_pct_90d,

    -- Data freshness
    ROUND(
        (
            UNIX_TIMESTAMP(CURRENT_TIMESTAMP())
            - UNIX_TIMESTAMP(t.latest_measurement_time)
        ) / 3600.0,
        2
    ) AS freshness_hours,

    CURRENT_TIMESTAMP() AS calculated_at

FROM trend_statistics t

LEFT JOIN latest_observation l

    ON t.community_id = l.community_id
