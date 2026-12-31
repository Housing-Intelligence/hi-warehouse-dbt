
{{ config(
    materialized='table',
    schema='mart_rag'
) }}

WITH community_source AS (

    SELECT
        community_id,
        community_name,
        subdistrict,
        business_area,
        address,
        property_type,

        building_quality_tags,
        environment_tags,

        description,
        property_service,
        pros,
        cons

    FROM {{ source('dim_data', 'community_transform') }}

    WHERE community_id IS NOT NULL
),

community_base AS (

    SELECT
        community_id,

        NULLIF(TRIM(CAST(community_name AS STRING)), '') AS community_name,
        NULLIF(TRIM(CAST(subdistrict AS STRING)), '') AS subdistrict,
        NULLIF(TRIM(CAST(business_area AS STRING)), '') AS business_area,
        NULLIF(TRIM(CAST(address AS STRING)), '') AS address,
        NULLIF(
            REGEXP_REPLACE(
                TRIM(CAST(property_type AS STRING)),
                '^[\\[\\]" ]+|[\\[\\]" ]+$',
                ''
            ),
            ''
        ) AS property_type,

        NULLIF(TRIM(CAST(building_quality_tags AS STRING)), '') AS building_quality_tags,
        NULLIF(TRIM(CAST(environment_tags AS STRING)), '') AS environment_tags,

        NULLIF(TRIM(CAST(description AS STRING)), '') AS description,
        NULLIF(TRIM(CAST(property_service AS STRING)), '') AS property_service,
        NULLIF(TRIM(CAST(pros AS STRING)), '') AS pros,
        NULLIF(TRIM(CAST(cons AS STRING)), '') AS cons

    FROM community_source
),

-- Clean empty strings and placeholder values
community_clean AS (

    SELECT
        *,

        CASE
            WHEN LOWER(community_name) IN ('no data available', 'null', 'n/a')
            THEN NULL
            ELSE community_name
        END AS clean_community_name,

        CASE
            WHEN LOWER(subdistrict) IN ('no data available', 'null', 'n/a')
            THEN NULL
            ELSE subdistrict
        END AS clean_subdistrict,

        CASE
            WHEN LOWER(business_area) IN ('no data available', 'null', 'n/a')
            THEN NULL
            ELSE business_area
        END AS clean_business_area,

        CASE
            WHEN LOWER(address) IN ('no data available', 'null', 'n/a')
            THEN NULL
            ELSE address
        END AS clean_address,

        CASE
            WHEN LOWER(property_type) IN ('no data available', 'null', 'n/a')
            THEN NULL
            ELSE property_type
        END AS clean_property_type,

        CASE
            WHEN LOWER(building_quality_tags) IN ('no data available', 'null', 'n/a')
            THEN NULL
            ELSE building_quality_tags
        END AS clean_building_quality_tags,

        CASE
            WHEN LOWER(environment_tags) IN ('no data available', 'null', 'n/a')
            THEN NULL
            ELSE environment_tags
        END AS clean_environment_tags,

        CASE
            WHEN LOWER(description) IN ('no data available', 'null', 'n/a')
            THEN NULL
            ELSE description
        END AS clean_description,

        CASE
            WHEN LOWER(property_service) IN ('no data available', 'null', 'n/a')
            THEN NULL
            ELSE property_service
        END AS clean_property_service,

        CASE
            WHEN LOWER(pros) IN ('no data available', 'null', 'n/a')
            THEN NULL
            ELSE pros
        END AS clean_pros,

        CASE
            WHEN LOWER(cons) IN ('no data available', 'null', 'n/a')
            THEN NULL
            ELSE cons
        END AS clean_cons

    FROM community_base
),

-- Build narrative using qualitative and unstructured information only
community_narrative AS (

    SELECT
        community_id,
        clean_community_name AS community_name,

        CONCAT_WS(
            ' ',

            CASE
                WHEN clean_subdistrict IS NOT NULL
                  OR clean_business_area IS NOT NULL
                  OR clean_address IS NOT NULL
                THEN CONCAT(
                    'The community is located in ',
                    CONCAT_WS(
                        ', ',
                        clean_subdistrict,
                        clean_business_area,
                        clean_address
                    ),
                    '.'
                )
            END,

            CASE
                WHEN clean_property_type IS NOT NULL
                THEN CONCAT(
                    'The property is classified as ',
                    clean_property_type,
                    '.'
                )
            END,

            CASE
                WHEN clean_building_quality_tags IS NOT NULL
                THEN CONCAT(
                    'Building characteristics: ',
                    clean_building_quality_tags,
                    '.'
                )
            END,

            CASE
                WHEN clean_environment_tags IS NOT NULL
                THEN CONCAT(
                    'Environmental characteristics: ',
                    clean_environment_tags,
                    '.'
                )
            END,

            CASE
                WHEN clean_description IS NOT NULL
                THEN CONCAT(
                    'Community description: ',
                    clean_description
                )
            END,

            CASE
                WHEN clean_property_service IS NOT NULL
                THEN CONCAT(
                    'Property management and services: ',
                    clean_property_service
                )
            END,

            CASE
                WHEN clean_pros IS NOT NULL
                THEN CONCAT(
                    'Reported advantages: ',
                    clean_pros
                )
            END,

            CASE
                WHEN clean_cons IS NOT NULL
                THEN CONCAT(
                    'Reported disadvantages: ',
                    clean_cons
                )
            END

        ) AS community_description

    FROM community_clean
),

poi AS (

    SELECT
        community_id,
        rag_text AS poi_description

    FROM {{ ref('mart_community_overview_rag') }}
),

air_quality AS (

    SELECT
        community_id,
        air_quality_rag_text AS air_quality_description

    FROM {{ ref('mart_community_air_quality_rag') }}
),

community_profile AS (

    SELECT
        c.community_id,
        c.community_name,
        c.community_description,

        p.poi_description,
        a.air_quality_description

    FROM community_narrative c

    LEFT JOIN poi p
        ON c.community_id = p.community_id

    LEFT JOIN air_quality a
        ON c.community_id = a.community_id
)

SELECT
    community_id,
    community_name,
    community_description,
    poi_description,
    air_quality_description

FROM community_profile
