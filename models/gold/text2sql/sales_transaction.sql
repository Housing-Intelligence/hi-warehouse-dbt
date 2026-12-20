{{
    config(
        materialized='view',
        schema='gold_text2sql'
    )
}}

SELECT
    -- Community identification
    community_id,
    community,

    -- Location
    city,
    district,
    business_district,

    -- Property information
    orientation,
    area_sqm,
    floor_position,
    floor_number,
    room_num,
    hall_num,

    -- Transaction information
    transaction_date,
    transaction_year,
    deal_cycle,

    -- Price information
    listing_price_wan,
    deal_price_wan,
    price_per_sqm_yuan

FROM {{ ref('int_sales_community_mapping') }}