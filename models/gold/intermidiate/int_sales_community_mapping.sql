{{
    config(
        materialized='incremental',
        schema='gold_intermediate',
        incremental_strategy='replace_where',
        incremental_predicates=[
            "transaction_date >= ADD_MONTHS(CURRENT_DATE(), -18)"
        ]
    )
}}

WITH sales_base AS (
    SELECT
        s.*,
        REGEXP_REPLACE(
            REGEXP_REPLACE(
                TRIM(s.community),
                '[[:space:]，。！？、；：''""（）【】《》]',
                ''
            ),
            '小区$',
            ''
        ) AS normalized_community

    FROM {{ source('sales_data', 'sales_data_silver') }} s

    {% if is_incremental() %}
    WHERE s.transaction_date >= ADD_MONTHS(CURRENT_DATE(), -18)
    {% endif %}
),

community_normalized AS (
    SELECT
        community_id,
        subdistrict,

        REGEXP_REPLACE(
            REGEXP_REPLACE(
                TRIM(community_name),
                '[[:space:]，。！？、；：''""（）【】《》]',
                ''
            ),
            '小区$',
            ''
        ) AS normalized_community

    FROM {{ source('dim_data', 'community_transform') }}
),

community_mapping AS (
    SELECT
        normalized_community,
        MIN(community_id) AS community_id
    FROM community_normalized
    GROUP BY normalized_community
)

SELECT
    s.*,
    c.community_id
FROM sales_base s
LEFT JOIN community_mapping c
    ON s.normalized_community = c.normalized_community
