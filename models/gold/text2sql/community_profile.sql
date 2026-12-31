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
    pinyin,

    -- Geographic and administrative information
    city_name,
    subdistrict,
    business_area,
    address,
    longitude,
    latitude,
    grid_lat,
    grid_lng,
    geo_grid_id,

    -- Community and building attributes
    building_type,
    ownership_type,
    completion_year,
    property_type,
    total_households,
    total_area,
    green_rate,
    heating,
    water_supply,
    property_service,
    has_elevator,

    -- Property market information
    avg_price,

    -- Community quality indicators
    building_quality_score,
    environment_score,
    commerce_score,
    education_score,
    popularity_score,
    user_score,
    transport_score,
    living_score,
    living_quality_score,

    -- Descriptive information
    description,
    pros,
    cons

FROM {{ source('dim_data', 'community_transform') }}