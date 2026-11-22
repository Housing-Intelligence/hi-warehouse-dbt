{{ config(
    materialized='table',
    schema='mart_rag'
) }}

-- RAG profile design:
--   1. Within 1km: everyday residential convenience and strengths
--   2. Within 1km: distinctive, lifestyle-relevant facilities
--   3. Within 3km: missing essential facilities
--   4. Within 1km: clearly identifiable industrial / chemical risks

WITH community_base AS (
    SELECT DISTINCT
        community_id,
        community_name
    FROM {{ source('dim_data', 'community_transform') }}
),

category_base AS (
    SELECT
        community_id,
        community_name,
        minor_category,
        semantic_group,
        impact_type,

        COALESCE(poi_count_1km, 0) AS count_1km,
        COALESCE(poi_count_3km, 0) AS count_3km

    FROM {{ ref('mart_community_poi_category_rag') }}
    WHERE minor_category IS NOT NULL
),

-- Classify categories by residential function
classified AS (
    SELECT
        *,
        CASE
            -- Shopping and medicine
            WHEN LOWER(minor_category) RLIKE
                'pharmacy|drugstore|medicine shop|supermarket|convenience store|shopping mall|department store|grocery|market|fresh food'
                THEN 'SHOPPING'

            -- Education
            WHEN UPPER(COALESCE(semantic_group, '')) = 'EDUCATION'
                THEN 'EDUCATION'

            -- Healthcare
            WHEN UPPER(COALESCE(semantic_group, '')) = 'HEALTHCARE'
                THEN 'HEALTHCARE'

            -- Public transportation
            WHEN UPPER(COALESCE(semantic_group, '')) = 'TRANSPORTATION'
                THEN 'TRANSPORTATION'

            -- Dining
            WHEN UPPER(COALESCE(semantic_group, '')) = 'DAILY_CONVENIENCE'
             AND LOWER(minor_category) RLIKE
                'restaurant|cafe|coffee|bakery|food|snack|tea'
                THEN 'DINING'

            -- Recreation and leisure
            WHEN UPPER(COALESCE(semantic_group, '')) = 'RECREATION'
                THEN 'RECREATION'

            ELSE 'OTHER'
        END AS facility_group
    FROM category_base
),

-- Aggregate actual facility types within 1km
amenities_1km AS (

    SELECT
        community_id,
        -- Shopping, groceries and medicine
        ARRAY_JOIN(
            SORT_ARRAY(
                COLLECT_SET(
                    CASE
                        WHEN facility_group = 'SHOPPING'
                        THEN minor_category
                    END
                )
            ),
            ', '
        ) AS shopping_types,

        -- Education for children and students
        ARRAY_JOIN(
            SORT_ARRAY(
                COLLECT_SET(
                    CASE
                        WHEN facility_group = 'EDUCATION'
                        THEN minor_category
                    END
                )
            ),
            ', '
        ) AS education_types,

        -- Medical services
        ARRAY_JOIN(
            SORT_ARRAY(
                COLLECT_SET(
                    CASE
                        WHEN facility_group = 'HEALTHCARE'
                        THEN minor_category
                    END
                )
            ),
            ', '
        ) AS healthcare_types,

        -- Public transport
        ARRAY_JOIN(
            SORT_ARRAY(
                COLLECT_SET(
                    CASE
                        WHEN facility_group = 'TRANSPORTATION'
                        THEN minor_category
                    END
                )
            ),
            ', '
        ) AS transportation_types,

        -- Dining options
        ARRAY_JOIN(
            SORT_ARRAY(
                COLLECT_SET(
                    CASE
                        WHEN facility_group = 'DINING'
                        THEN minor_category
                    END
                )
            ),
            ', '
        ) AS dining_types
    FROM classified
    WHERE count_1km > 0
    GROUP BY community_id

),

-- Count distinct category types for narrative selection
amenity_metrics AS (
    SELECT
        community_id,
        COUNT(
            DISTINCT CASE
                WHEN facility_group = 'SHOPPING'
                THEN minor_category
            END
        ) AS shopping_type_count,

        COUNT(
            DISTINCT CASE
                WHEN facility_group = 'EDUCATION'
                THEN minor_category
            END
        ) AS education_type_count,

        COUNT(
            DISTINCT CASE
                WHEN facility_group = 'HEALTHCARE'
                THEN minor_category
            END
        ) AS healthcare_type_count,

        COUNT(
            DISTINCT CASE
                WHEN facility_group = 'TRANSPORTATION'
                THEN minor_category
            END
        ) AS transportation_type_count,

        COUNT(
            DISTINCT CASE
                WHEN facility_group = 'DINING'
                THEN minor_category
            END
        ) AS dining_type_count

    FROM classified
    WHERE count_1km > 0
    GROUP BY community_id

),

-- Generate residential convenience descriptions
-- Focus on:
--   - Daily shopping and medicine
--   - Children's education
--   - Healthcare access
--   - Public transportation

convenience_narrative AS (
    SELECT
        c.community_id,
        CONCAT_WS(
            ' ',

            -- Shopping and medicine
            CASE
                WHEN COALESCE(m.shopping_type_count, 0) >= 3
                THEN CONCAT(
                    'Everyday shopping and medicine access is well supported nearby, with a varied mix of ',
                    a.shopping_types,
                    ' within the local area.'
                )
                WHEN COALESCE(m.shopping_type_count, 0) > 0
                THEN CONCAT(
                    'Nearby daily shopping and medicine options include ',
                    a.shopping_types,
                    '.'
                )
            END,

            -- Education
            CASE
                WHEN COALESCE(m.education_type_count, 0) >= 3
                THEN CONCAT(
                    'The surrounding area offers a broad range of education options for families, including ',
                    a.education_types,
                    '.'
                )
                WHEN COALESCE(m.education_type_count, 0) > 0
                THEN CONCAT(
                    'Families have access to nearby education facilities such as ',
                    a.education_types,
                    '.'
                )
            END,

            -- Healthcare
            CASE
                WHEN COALESCE(m.healthcare_type_count, 0) >= 3
                THEN CONCAT(
                    'Healthcare access is supported by several types of medical services, including ',
                    a.healthcare_types,
                    '.'
                )
                WHEN COALESCE(m.healthcare_type_count, 0) > 0
                THEN CONCAT(
                    'Nearby medical services include ',
                    a.healthcare_types,
                    ', providing access to local healthcare.'
                )
            END,

            -- Transportation
            CASE
                WHEN COALESCE(m.transportation_type_count, 0) >= 3
                THEN CONCAT(
                    'Local mobility benefits from a range of transport options, including ',
                    a.transportation_types,
                    '.'
                )
                WHEN COALESCE(m.transportation_type_count, 0) > 0
                THEN CONCAT(
                    'Nearby transport facilities include ',
                    a.transportation_types,
                    '.'
                )
            END,

            -- Dining

            CASE
                WHEN COALESCE(m.dining_type_count, 0) >= 3
                THEN CONCAT(
                    'The neighborhood also has a varied local food scene, with options such as ',
                    a.dining_types,
                    '.'
                )
                WHEN COALESCE(m.dining_type_count, 0) > 0
                THEN CONCAT(
                    'Nearby food and drink options include ',
                    a.dining_types,
                    '.'
                )
            END

        ) AS convenience_text
    FROM community_base c

    LEFT JOIN amenities_1km a
        ON c.community_id = a.community_id

    LEFT JOIN amenity_metrics m
        ON c.community_id = m.community_id

),

-- Distinctive lifestyle facilities within 1km
distinctive_features AS (
    SELECT
        community_id,

        ARRAY_JOIN(
            SORT_ARRAY(
                COLLECT_SET(minor_category)
            ),
            ', '
        ) AS distinctive_facilities

    FROM classified
    WHERE count_1km > 0
      AND (
            -- Sports and outdoor activities
            LOWER(minor_category) RLIKE
                'football field|soccer field|basketball court|tennis court|badminton court|sports center|sports centre|stadium|swimming pool|fitness center|fitness centre|gym|golf course'

            -- Culture and entertainment
            OR LOWER(minor_category) RLIKE
                'cinema|movie theater|movie theatre|theatre|theater|library|museum|cultural palace|art gallery'

            -- Parks and family leisure
            OR LOWER(minor_category) RLIKE
                'park|playground|children.?s playground|amusement park|zoo|botanical garden'
      )
    GROUP BY community_id
),

-- 7. Build a granular catalog of important daily-life facilities
essential_category_catalog AS (

    SELECT DISTINCT
        minor_category,
        semantic_group,
        CASE
            -- Shopping and medicine

            WHEN LOWER(minor_category) RLIKE
                'pharmacy|drugstore|medicine shop'
                THEN 'No nearby pharmacy was identified within 3 kilometers, which may make it less convenient to purchase medicines and everyday healthcare products.'

            WHEN LOWER(minor_category) RLIKE
                'supermarket'
                THEN 'No supermarket was identified within 3 kilometers, potentially limiting access to one-stop grocery and household shopping.'

            WHEN LOWER(minor_category) RLIKE
                'convenience store'
                THEN 'No convenience store was identified within 3 kilometers, reducing access to quick purchases of everyday essentials.'

            WHEN LOWER(minor_category) RLIKE
                'vegetable market|farmers market|food market|market'
                THEN 'No local food or produce market was identified within 3 kilometers, potentially making fresh food shopping less convenient.'

            WHEN LOWER(minor_category) RLIKE
                'shopping mall|department store'
                THEN 'No shopping mall or department store was identified within 3 kilometers, limiting access to larger-scale retail and shopping destinations.'

            -- Education
            WHEN LOWER(minor_category) RLIKE
                'kindergarten|nursery'
                THEN 'No kindergarten or nursery was identified within 3 kilometers, which may make early childhood education less convenient for families with young children.'

            WHEN LOWER(minor_category) RLIKE
                'primary school|elementary school'
                THEN 'No primary or elementary school was identified within 3 kilometers, potentially making daily school access less convenient for families with primary-school children.'

            WHEN LOWER(minor_category) RLIKE
                'middle school|secondary school'
                THEN 'No middle or secondary school was identified within 3 kilometers, potentially increasing the travel distance for families with older school-age children.'

            WHEN LOWER(minor_category) = 'school'
                THEN 'No general school facility was identified within 3 kilometers.'

            -- Healthcare

            WHEN LOWER(minor_category) RLIKE
                'class iii grade a hospital'
                THEN 'No Class III Grade A hospital was identified within 3 kilometers, limiting access to this type of large, high-level medical institution.'

            WHEN LOWER(minor_category) RLIKE
                'general hospital'
                THEN 'No general hospital was identified within 3 kilometers, potentially making access to comprehensive hospital services less convenient.'

            WHEN LOWER(minor_category) RLIKE
                'specialized hospital|specialist hospital|cancer hospital|dental hospital|gynecology hospital|eye hospital|orthopedic hospital|neurological hospital|chest hospital|infectious disease hospital|psychiatric hospital|ent hospital'
                THEN CONCAT(
                    'No ',
                    LOWER(minor_category),
                    ' was identified within 3 kilometers, potentially limiting convenient access to this specialized medical service.'
                )

            WHEN LOWER(minor_category) RLIKE
                'emergency center|emergency department'
                THEN 'No emergency medical center was identified within 3 kilometers, which may limit convenient access to nearby emergency medical services.'

            WHEN LOWER(minor_category) RLIKE
                'clinic|healthcare service venue'
                THEN 'No clinic or local healthcare service facility was identified within 3 kilometers, potentially reducing access to routine medical consultations.'

            -- Public transportation

            WHEN LOWER(minor_category) RLIKE
                'metro|subway'
                THEN 'No metro or subway station was identified within 3 kilometers, potentially limiting convenient access to rapid urban rail transit.'

            WHEN LOWER(minor_category) RLIKE
                'bus stop'
                THEN 'No bus stop was identified within 3 kilometers, potentially limiting access to local bus services.'

            WHEN LOWER(minor_category) RLIKE
                'railway station|train station'
                THEN 'No railway station was identified within 3 kilometers, potentially making regional and intercity rail travel less convenient.'

        END AS missing_sentence

    FROM category_base

    WHERE

        -- Shopping and medicine
        LOWER(minor_category) RLIKE
            'pharmacy|drugstore|medicine shop|supermarket|convenience store|vegetable market|farmers market|food market|market|shopping mall|department store'

        -- Education
        OR LOWER(minor_category) RLIKE
            'kindergarten|nursery|primary school|elementary school|middle school|secondary school'

        OR LOWER(minor_category) = 'school'
        -- Healthcare

        OR LOWER(minor_category) RLIKE
            'class iii grade a hospital|general hospital|specialized hospital|specialist hospital|cancer hospital|dental hospital|gynecology hospital|eye hospital|orthopedic hospital|neurological hospital|chest hospital|infectious disease hospital|psychiatric hospital|ent hospital|emergency center|emergency department|clinic|healthcare service venue'
        -- Public transportation

        OR LOWER(minor_category) RLIKE
            'metro|subway|bus stop|railway station|train station'

),

-- Find each essential facility category missing within 3km
essential_gaps AS (

    SELECT
        c.community_id,
        cat.minor_category,
        cat.semantic_group,
        cat.missing_sentence
    FROM community_base c

    CROSS JOIN essential_category_catalog cat
    LEFT JOIN category_base b
        ON c.community_id = b.community_id
       AND cat.minor_category = b.minor_category
       AND COALESCE(cat.semantic_group, '') =
           COALESCE(b.semantic_group, '')

    WHERE COALESCE(b.count_3km, 0) = 0
      AND cat.missing_sentence IS NOT NULL

),

-- Generate detailed missing-facility descriptions
gap_narrative AS (

    SELECT
        c.community_id,
        CONCAT_WS(
            ' ',
            SORT_ARRAY(
                COLLECT_SET(g.missing_sentence)
            )
        ) AS gap_text
    FROM community_base c
    LEFT JOIN essential_gaps g
        ON c.community_id = g.community_id
    GROUP BY c.community_id
),

-- Clearly identifiable industrial / chemical facilities

confirmed_nuisance AS (
    SELECT
        community_id,

        ARRAY_JOIN(
            SORT_ARRAY(
                COLLECT_SET(minor_category)
            ),
            ', '
        ) AS nuisance_facilities
    FROM classified
    WHERE count_1km > 0
      AND UPPER(COALESCE(impact_type, '')) = 'NEGATIVE'
      AND LOWER(minor_category) RLIKE
          'factory|chemical plant|chemical factory|chemical works|petrochemical|refinery'
    GROUP BY community_id

),


-- Join community-specific narrative components
community_profile AS (
    SELECT
        c.community_id,
        c.community_name,
        convenience.convenience_text,
        features.distinctive_facilities,
        gaps.gap_text,
        nuisance.nuisance_facilities

    FROM community_base c

    LEFT JOIN convenience_narrative convenience
        ON c.community_id = convenience.community_id

    LEFT JOIN distinctive_features features
        ON c.community_id = features.community_id

    LEFT JOIN gap_narrative gaps
        ON c.community_id = gaps.community_id

    LEFT JOIN confirmed_nuisance nuisance
        ON c.community_id = nuisance.community_id

),

-- Compose concise, community-specific RAG text
final_profile AS (
    SELECT
        community_id,
        community_name,

        CONCAT_WS(
            ' ',
            CASE
                WHEN convenience_text IS NOT NULL
                 AND convenience_text <> ''
                THEN convenience_text
            END,
            CASE
                WHEN distinctive_facilities IS NOT NULL
                 AND distinctive_facilities <> ''
                THEN CONCAT(
                    'Distinctive nearby lifestyle features include ',
                    distinctive_facilities,
                    '.'
                )
            END,
            CASE
                WHEN gap_text IS NOT NULL
                 AND gap_text <> ''
                THEN gap_text
            END,
            CASE
                WHEN nuisance_facilities IS NOT NULL
                 AND nuisance_facilities <> ''
                THEN CONCAT(
                    'Potential industrial or chemical exposure sources are present nearby, including ',
                    nuisance_facilities,
                    '.'
                )
            END

        ) AS rag_text

    FROM community_profile

)

SELECT
    community_id,
    community_name,
    CASE
        WHEN rag_text IS NULL OR TRIM(rag_text) = ''
        THEN CONCAT(
            community_name,
            ' has no clearly identified nearby residential amenities in the mapped POI categories.'
        )
        ELSE rag_text
    END AS rag_text
FROM final_profile