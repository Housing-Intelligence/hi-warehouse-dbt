{{
    config(
        materialized='view',
        schema='gold_text2sql'
    )
}}

SELECT
    -- Community
    community_id,
    community_name,
    community_longitude,
    community_latitude,

    -- POI
    source_poi_id,
    poi_name,
    major_category,
    middle_category,
    minor_category,
    poi_longitude,
    poi_latitude,

    -- Semantic attributes
    semantic_group,
    relevance_weight,
    impact_type,
    poi_semantic_description,

    -- Distance
    distance_m,
    distance_band,
    within_500m,
    within_1km,
    within_3km

FROM {{ ref('int_community_poi') }}