
{{ config(
    materialized='table',
    schema='gold_intermediate'
) }}

WITH communities AS (
    SELECT
        community_id,
        community_name,
        latitude,
        longitude,
        CAST(grid_lat AS BIGINT) AS grid_lat,
        CAST(grid_lng AS BIGINT) AS grid_lng,
        geo_grid_id

    FROM {{ source('dim_data', 'community_transform') }}
    WHERE latitude IS NOT NULL
      AND longitude IS NOT NULL
      AND grid_lat IS NOT NULL
      AND grid_lng IS NOT NULL
),

aqicn_stations AS (
    SELECT
        CAST(location_id AS STRING) AS location_id,
        station_name,
        latitude,
        longitude,
        CAST(FLOOR(latitude / 0.01) AS BIGINT) AS grid_lat,
        CAST(FLOOR(longitude / 0.01) AS BIGINT) AS grid_lng
    FROM {{ ref('aqicn_station_locations') }}
),

aqicn_station_candidates AS (

    SELECT
        c.community_id,
        c.community_name,

        s.location_id,
        s.station_name,

        {{ calculate_distance_meters(
            'c.latitude',
            'c.longitude',
            's.latitude',
            's.longitude'
        ) }} AS distance_m

    FROM communities c

    INNER JOIN aqicn_stations s

        ON ABS(c.grid_lat - s.grid_lat) <= 12
       AND ABS(c.grid_lng - s.grid_lng) <= 16

    WHERE {{ calculate_distance_meters(
        'c.latitude',
        'c.longitude',
        's.latitude',
        's.longitude'
    ) }} <= 6000

),

aqicn_nearest_station AS (

    SELECT
        community_id,
        community_name,
        location_id,
        station_name,
        distance_m

    FROM (

        SELECT
            *,
            ROW_NUMBER() OVER (
                PARTITION BY community_id
                ORDER BY distance_m ASC, location_id
            ) AS mapping_rank

        FROM aqicn_station_candidates

    )
    WHERE mapping_rank = 1
),

communities_without_aqicn AS (
    SELECT
        c.*

    FROM communities c

    LEFT ANTI JOIN aqicn_nearest_station a

        ON c.community_id = a.community_id
),

open_meteo_grids AS (

    SELECT
        CAST(location_id AS STRING) AS location_id,

        MAX(latitude) AS latitude,
        MAX(longitude) AS longitude,

        MAX(CAST(grid_lat AS BIGINT)) AS grid_lat,
        MAX(CAST(grid_lng AS BIGINT)) AS grid_lng,

        MAX(geo_grid_id) AS geo_grid_id

    FROM {{ source('dim_data', 'air_quality_union') }}

    WHERE UPPER(TRIM(source)) <> 'AQICN'
    GROUP BY location_id

),

open_meteo_candidates AS (

    SELECT
        c.community_id,
        c.community_name,

        g.location_id,

        {{ calculate_distance_meters(
            'c.latitude',
            'c.longitude',
            'g.latitude',
            'g.longitude'
        ) }} AS distance_m

    FROM communities_without_aqicn c

    INNER JOIN open_meteo_grids g

        ON ABS(c.grid_lat - g.grid_lat) <= 12
       AND ABS(c.grid_lng - g.grid_lng) <= 16

),

open_meteo_ranked AS (
    SELECT
        *,

        ROW_NUMBER() OVER (
            PARTITION BY community_id
            ORDER BY distance_m ASC, location_id
        ) AS mapping_rank

    FROM open_meteo_candidates

),

open_meteo_top4 AS (

    SELECT
        community_id,
        community_name,
        location_id,
        distance_m,
        mapping_rank,

        CASE
            WHEN distance_m <= 1 THEN 1.0
            ELSE 1.0 / POWER(distance_m, 2)
        END AS idw_weight

    FROM open_meteo_ranked

    WHERE mapping_rank <= 4

),

open_meteo_weighted AS (

    SELECT
        *,

        CASE
            WHEN MAX(
                CASE WHEN distance_m <= 1 THEN 1 ELSE 0 END
            ) OVER (
                PARTITION BY community_id
            ) = 1

            THEN
                CASE
                    WHEN distance_m <= 1 THEN 1.0
                    ELSE 0.0
                END

            ELSE
                idw_weight
                / SUM(idw_weight) OVER (
                    PARTITION BY community_id
                )
        END AS idw_weight_normalized

    FROM open_meteo_top4

),


aqicn_mapping AS (

    SELECT
        community_id,
        community_name,

        'AQICN' AS selected_data_method,

        location_id,
        'STATION' AS location_type,

        distance_m,

        1 AS mapping_rank,

        1.0 AS idw_weight,
        1.0 AS idw_weight_normalized

    FROM aqicn_nearest_station

),

open_meteo_mapping AS (

    SELECT
        community_id,
        community_name,

        'OPEN_METEO' AS selected_data_method,

        location_id,
        'GRID' AS location_type,

        distance_m,
        mapping_rank,

        idw_weight,
        idw_weight_normalized

    FROM open_meteo_weighted

)

SELECT
    community_id,
    community_name,
    selected_data_method,
    location_id,
    location_type,
    distance_m,
    mapping_rank,
    idw_weight,
    idw_weight_normalized,
    CURRENT_TIMESTAMP() AS mapped_at

FROM aqicn_mapping

UNION ALL

SELECT
    community_id,
    community_name,
    selected_data_method,
    location_id,
    location_type,
    distance_m,
    mapping_rank,
    idw_weight,
    idw_weight_normalized,
    CURRENT_TIMESTAMP() AS mapped_at

FROM open_meteo_mapping
