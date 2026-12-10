CREATE DATABASE meta_ads_analytics;

CREATE SCHEMA IF NOT EXISTS staging;
CREATE SCHEMA IF NOT EXISTS analytics;

-- drop schema staging;  (commented out: it would remove the staging schema before the tables below are recreated)

DROP TABLE IF EXISTS staging.stg_campaigns, staging.stg_users, staging.stg_ads, staging.stg_ad_events CASCADE;

CREATE TABLE staging.stg_campaigns (
  campaign_id TEXT, name TEXT, start_date TEXT, end_date TEXT,
  duration_days TEXT, total_budget TEXT
);
CREATE TABLE staging.stg_users (
  user_id TEXT, user_gender TEXT, user_age TEXT, age_group TEXT,
  country TEXT, location TEXT, interests TEXT
);
CREATE TABLE staging.stg_ads (
  ad_id TEXT, campaign_id TEXT, ad_platform TEXT, ad_type TEXT,
  target_gender TEXT, target_age_group TEXT, target_interests TEXT
);
CREATE TABLE staging.stg_ad_events (
  event_id TEXT, ad_id TEXT, user_id TEXT, "timestamp" TEXT,
  day_of_week TEXT, time_of_day TEXT, event_type TEXT
);


SELECT 'stg_campaigns' AS table_name, COUNT(*) AS row_count FROM staging.stg_campaigns
UNION ALL SELECT 'stg_users',     COUNT(*) FROM staging.stg_users
UNION ALL SELECT 'stg_ads',       COUNT(*) FROM staging.stg_ads
UNION ALL SELECT 'stg_ad_events', COUNT(*) FROM staging.stg_ad_events;

select * from staging.stg_campaigns limit 5;
select * from staging.stg_users limit 5;
select * from staging.stg_ads limit 5;
select * from staging.stg_ad_events limit 5;

--cleaning part 
DROP TABLE IF EXISTS staging.user_id_map;
CREATE TABLE staging.user_id_map AS
WITH
date_fix(raw_id, clean_id) AS (
  VALUES ('Dec-30','dec30'), ('Feb-55','feb55'), ('Feb-80','feb80'), ('05-Feb-00','5feb0')
),
plain AS (
  SELECT user_id AS raw_id, LPAD(user_id, 5, '0') AS clean_id, 'zero-padded / unchanged' AS fix_method
  FROM staging.stg_users
  WHERE user_id ~ '^[0-9a-f]+$'
),
ev_sci AS (
  SELECT DISTINCT user_id,
         SUBSTRING(user_id FROM '^[0-9]+')::numeric
           * POWER(10::numeric, SUBSTRING(user_id FROM 'e([0-9]+)$')::int) AS val
  FROM staging.stg_ad_events
  WHERE user_id ~ '^[0-9]+e[0-9]+$'
    AND user_id NOT IN (SELECT clean_id FROM plain)
),
ev_unique AS (
  SELECT val, MIN(user_id) AS clean_id FROM ev_sci GROUP BY val HAVING COUNT(*) = 1
),
sci AS (
  SELECT u.user_id AS raw_id, e.clean_id, 'scientific notation, matched via ad_events' AS fix_method
  FROM staging.stg_users u
  JOIN ev_unique e ON u.user_id::numeric = e.val
  WHERE u.user_id ~ 'E\+'
)
SELECT raw_id, clean_id, fix_method FROM plain
UNION ALL SELECT raw_id, clean_id, 'date-damaged, fixed manually' FROM date_fix
UNION ALL SELECT raw_id, clean_id, fix_method FROM sci;
 
ALTER TABLE staging.user_id_map ADD PRIMARY KEY (raw_id);


SELECT fix_method, COUNT(*) AS users FROM staging.user_id_map GROUP BY fix_method
UNION ALL
SELECT 'NOT REPAIRED', COUNT(*) FROM staging.stg_users s
WHERE NOT EXISTS (SELECT 1 FROM staging.user_id_map m WHERE m.raw_id = s.user_id);


--creating dim tables

DROP TABLE IF EXISTS analytics.fact_ad_events, analytics.dim_users, analytics.dim_ads, analytics.dim_date CASCADE;

CREATE TABLE analytics.dim_users (
  user_key    INT PRIMARY KEY,                 -- surrogate key (0 = Unknown user)
  user_id     CHAR(5) UNIQUE NOT NULL,         -- business key (cleaned)
  user_gender VARCHAR(10),
  user_age    SMALLINT,
  age_group   VARCHAR(10),
  country     VARCHAR(50),
  location    VARCHAR(100),
  interests   TEXT
);

CREATE TABLE analytics.dim_ads (
  ad_id                  INT PRIMARY KEY,
  ad_platform            VARCHAR(20),
  ad_type                VARCHAR(20),
  target_gender          VARCHAR(10),
  target_age_group       VARCHAR(10),
  target_interests       TEXT,
  campaign_id            INT,
  campaign_name          VARCHAR(50),
  campaign_start_date    DATE,
  campaign_end_date      DATE,
  campaign_duration_days INT,
  campaign_budget        NUMERIC(12, 2)        -- repeated on every ad of the campaign: never SUM it from here
);

CREATE TABLE analytics.dim_date (
  date_key     INT PRIMARY KEY,                -- yyyymmdd
  full_date    DATE UNIQUE NOT NULL,
  year         SMALLINT,
  quarter      SMALLINT,
  month_num    SMALLINT,
  month_name   VARCHAR(10),
  day_of_month SMALLINT,
  day_name     VARCHAR(10),
  week_of_year SMALLINT,
  is_weekend   BOOLEAN
);


--creating fact table

CREATE TABLE analytics.fact_ad_events (
  event_id        INT PRIMARY KEY,             -- unique in this dataset (checked in Step 10)
  ad_id           INT      NOT NULL REFERENCES analytics.dim_ads (ad_id),
  user_key        INT      NOT NULL REFERENCES analytics.dim_users (user_key),
  date_key        INT      NOT NULL REFERENCES analytics.dim_date (date_key),
  event_timestamp TIMESTAMP NOT NULL,
  hour_of_day     SMALLINT,
  day_of_week     VARCHAR(10),
  time_of_day     VARCHAR(10),
  event_type      VARCHAR(10) NOT NULL         -- Impression, Click, Like, Comment, Share, Purchase
);

CREATE INDEX idx_fact_ad   ON analytics.fact_ad_events (ad_id);
CREATE INDEX idx_fact_user ON analytics.fact_ad_events (user_key);
CREATE INDEX idx_fact_date ON analytics.fact_ad_events (date_key);
CREATE INDEX idx_fact_type ON analytics.fact_ad_events (event_type);

-- Populate the dimensions from staging

INSERT INTO analytics.dim_users VALUES (0, 'unkwn', 'Unknown', NULL, 'Unknown', 'Unknown', 'Unknown', NULL);

INSERT INTO analytics.dim_users (user_key, user_id, user_gender, user_age, age_group, country, location, interests)
SELECT ROW_NUMBER() OVER (ORDER BY m.clean_id), m.clean_id,
       TRIM(u.user_gender), u.user_age::SMALLINT, TRIM(u.age_group),
       TRIM(u.country), TRIM(u.location), TRIM(u.interests)
FROM staging.stg_users u
JOIN staging.user_id_map m ON m.raw_id = u.user_id;

--ads joined with campaigns

INSERT INTO analytics.dim_ads
SELECT a.ad_id::INT, TRIM(a.ad_platform), TRIM(a.ad_type), TRIM(a.target_gender),
       TRIM(a.target_age_group), TRIM(a.target_interests),
       c.campaign_id::INT, TRIM(c.name),
       TO_DATE(c.start_date, 'DD-MM-YYYY'), TO_DATE(c.end_date, 'DD-MM-YYYY'),
       c.duration_days::INT, c.total_budget::NUMERIC(12, 2)
FROM staging.stg_ads a
JOIN staging.stg_campaigns c ON c.campaign_id = a.campaign_id;

-- one row per calendar day covered by the events

INSERT INTO analytics.dim_date
SELECT TO_CHAR(d, 'YYYYMMDD')::INT, d::DATE,
       EXTRACT(YEAR FROM d), EXTRACT(QUARTER FROM d), EXTRACT(MONTH FROM d),
       TRIM(TO_CHAR(d, 'Month')), EXTRACT(DAY FROM d), TRIM(TO_CHAR(d, 'Day')),
       EXTRACT(WEEK FROM d), EXTRACT(ISODOW FROM d) IN (6, 7)
FROM GENERATE_SERIES(
       (SELECT MIN("timestamp"::TIMESTAMP)::DATE FROM staging.stg_ad_events),
       (SELECT MAX("timestamp"::TIMESTAMP)::DATE FROM staging.stg_ad_events),
       INTERVAL '1 day') AS g(d);


--Populate the fact table by joining staging with the dimensions

INSERT INTO analytics.fact_ad_events
SELECT e.event_id::INT,
       d_ad.ad_id,
       COALESCE(du.user_key, 0),                         -- 0 = Unknown user (ID not in users.csv)
       dd.date_key,
       e."timestamp"::TIMESTAMP,
       EXTRACT(HOUR FROM e."timestamp"::TIMESTAMP),
       TRIM(e.day_of_week), TRIM(e.time_of_day), TRIM(e.event_type)
FROM staging.stg_ad_events e
JOIN      analytics.dim_ads   d_ad ON d_ad.ad_id    = e.ad_id::INT
JOIN      analytics.dim_date  dd   ON dd.full_date  = e."timestamp"::TIMESTAMP::DATE
LEFT JOIN analytics.dim_users du   ON du.user_id    = e.user_id;


--validation

SELECT check_name, source_value, star_value,
       CASE WHEN source_value = star_value THEN 'PASS' ELSE 'FAIL' END AS result
FROM (
  SELECT 1 AS ord, 'Row count: all events' AS check_name,
         (SELECT COUNT(*) FROM staging.stg_ad_events)::numeric AS source_value,
         (SELECT COUNT(*) FROM analytics.fact_ad_events)::numeric AS star_value
  UNION ALL SELECT 2, 'Row count: users',
         (SELECT COUNT(*) FROM staging.stg_users), (SELECT COUNT(*) FROM analytics.dim_users WHERE user_key <> 0)
  UNION ALL SELECT 3, 'Row count: ads',
         (SELECT COUNT(*) FROM staging.stg_ads), (SELECT COUNT(*) FROM analytics.dim_ads)
  UNION ALL SELECT 4, 'Row count: campaigns that have ads',
         (SELECT COUNT(DISTINCT campaign_id) FROM staging.stg_ads), (SELECT COUNT(DISTINCT campaign_id) FROM analytics.dim_ads)
  UNION ALL SELECT 5, 'Total budget of campaigns that have ads',
         (SELECT SUM(total_budget::numeric) FROM staging.stg_campaigns c
          WHERE EXISTS (SELECT 1 FROM staging.stg_ads a WHERE a.campaign_id = c.campaign_id)),
         (SELECT SUM(campaign_budget) FROM (SELECT DISTINCT campaign_id, campaign_budget FROM analytics.dim_ads) x)
  UNION ALL SELECT 6, 'Impressions',
         (SELECT COUNT(*) FROM staging.stg_ad_events WHERE event_type = 'Impression'),
         (SELECT COUNT(*) FROM analytics.fact_ad_events WHERE event_type = 'Impression')
  UNION ALL SELECT 7, 'Clicks',
         (SELECT COUNT(*) FROM staging.stg_ad_events WHERE event_type = 'Click'),
         (SELECT COUNT(*) FROM analytics.fact_ad_events WHERE event_type = 'Click')
  UNION ALL SELECT 8, 'Likes',
         (SELECT COUNT(*) FROM staging.stg_ad_events WHERE event_type = 'Like'),
         (SELECT COUNT(*) FROM analytics.fact_ad_events WHERE event_type = 'Like')
  UNION ALL SELECT 9, 'Comments',
         (SELECT COUNT(*) FROM staging.stg_ad_events WHERE event_type = 'Comment'),
         (SELECT COUNT(*) FROM analytics.fact_ad_events WHERE event_type = 'Comment')
  UNION ALL SELECT 10, 'Shares',
         (SELECT COUNT(*) FROM staging.stg_ad_events WHERE event_type = 'Share'),
         (SELECT COUNT(*) FROM analytics.fact_ad_events WHERE event_type = 'Share')
  UNION ALL SELECT 11, 'Purchases',
         (SELECT COUNT(*) FROM staging.stg_ad_events WHERE event_type = 'Purchase'),
         (SELECT COUNT(*) FROM analytics.fact_ad_events WHERE event_type = 'Purchase')
) t
ORDER BY ord;

--Data-quality checks

SELECT check_name, issues_found,
       CASE WHEN issues_found = 0 THEN 'PASS' ELSE 'REVIEW' END AS result
FROM (
  SELECT 1 AS ord, 'Duplicate event_id in staging' AS check_name,
         (SELECT COUNT(*) - COUNT(DISTINCT event_id) FROM staging.stg_ad_events) AS issues_found
  UNION ALL SELECT 2, 'Duplicate ad_id in staging',
         (SELECT COUNT(*) - COUNT(DISTINCT ad_id) FROM staging.stg_ads)
  UNION ALL SELECT 3, 'Duplicate user_id after repair',
         (SELECT COUNT(*) - COUNT(DISTINCT clean_id) FROM staging.user_id_map)
  UNION ALL SELECT 4, 'Missing foreign keys: fact rows with no ad',
         (SELECT COUNT(*) FROM analytics.fact_ad_events f WHERE NOT EXISTS (SELECT 1 FROM analytics.dim_ads a WHERE a.ad_id = f.ad_id))
  UNION ALL SELECT 5, 'Missing foreign keys: fact rows with no date',
         (SELECT COUNT(*) FROM analytics.fact_ad_events f WHERE NOT EXISTS (SELECT 1 FROM analytics.dim_date d WHERE d.date_key = f.date_key))
  UNION ALL SELECT 6, 'Missing foreign keys: ads with no campaign',
         (SELECT COUNT(*) FROM staging.stg_ads a WHERE NOT EXISTS (SELECT 1 FROM staging.stg_campaigns c WHERE c.campaign_id = a.campaign_id))
  UNION ALL SELECT 7, 'Negative campaign duration (end before start)',
         (SELECT COUNT(*) FROM analytics.dim_ads WHERE campaign_end_date < campaign_start_date)
  UNION ALL SELECT 8, 'duration_days does not match end minus start',
         (SELECT COUNT(*) FROM analytics.dim_ads WHERE campaign_end_date - campaign_start_date <> campaign_duration_days)
  UNION ALL SELECT 9, 'Events dated outside their campaign window',
         (SELECT COUNT(*) FROM analytics.fact_ad_events f JOIN analytics.dim_ads a ON a.ad_id = f.ad_id
          WHERE f.event_timestamp::DATE < a.campaign_start_date OR f.event_timestamp::DATE > a.campaign_end_date)
  UNION ALL SELECT 10, 'Events whose user is not in users.csv (linked to Unknown user)',
         (SELECT COUNT(*) FROM analytics.fact_ad_events WHERE user_key = 0)
  UNION ALL SELECT 11, 'Campaigns with no ads (their budget has no events)',
         (SELECT COUNT(*) FROM staging.stg_campaigns c
          WHERE NOT EXISTS (SELECT 1 FROM staging.stg_ads a WHERE a.campaign_id = c.campaign_id))
) t
ORDER BY ord;


--Unique counts (the "unique customers / products / orders" checks)

SELECT (SELECT COUNT(DISTINCT user_key) FROM analytics.fact_ad_events WHERE user_key <> 0) AS unique_users_with_events,
       (SELECT COUNT(*) FROM analytics.dim_users WHERE user_key <> 0)                     AS unique_users_total,
       (SELECT COUNT(DISTINCT ad_id)       FROM analytics.fact_ad_events)                 AS unique_ads,
       (SELECT COUNT(DISTINCT campaign_id) FROM analytics.dim_ads)                        AS unique_campaigns,
       (SELECT COUNT(DISTINCT event_id)    FROM analytics.fact_ad_events)                 AS unique_events;

---Queries
--1)What is the distribution of different event types?
--Why it matters: Shows the overall engagement pattern of the ads.
SELECT
    event_type,
    COUNT(*) AS total_events
FROM analytics.fact_ad_events
GROUP BY event_type
ORDER BY total_events DESC;

--2)Which 5 campaigns generated the most user activity?
--Why it matters: Identifies the campaigns generating the highest overall activity.
SELECT
    a.campaign_id,
    a.campaign_name,
    COUNT(*) AS total_events
FROM analytics.fact_ad_events f
JOIN analytics.dim_ads a
    ON f.ad_id = a.ad_id
GROUP BY
    a.campaign_id,
    a.campaign_name
ORDER BY total_events DESC
LIMIT 5;

--3)Which campaigns have the highest Click-Through Rate (CTR)?
--CTR = Clicks / Impressions × 100
--Why it matters: CTR tells us how effectively campaigns turn impressions into clicks.
WITH campaign_metrics AS (
    SELECT
        a.campaign_id,
        a.campaign_name,

        SUM(CASE
                WHEN f.event_type = 'Impression' THEN 1
                ELSE 0
            END) AS impressions,

        SUM(CASE
                WHEN f.event_type = 'Click' THEN 1
                ELSE 0
            END) AS clicks

    FROM analytics.fact_ad_events f
    JOIN analytics.dim_ads a
        ON f.ad_id = a.ad_id

    GROUP BY
        a.campaign_id,
        a.campaign_name
)

SELECT
    campaign_id,
    campaign_name,
    impressions,
    clicks,

    ROUND(
        clicks * 100.0 / NULLIF(impressions, 0),
        2
    ) AS ctr_percent

FROM campaign_metrics
ORDER BY ctr_percent DESC;

--4)Which advertising platform generated the most clicks?
--Why it matters: Helps identify which platform is generating the most direct engagement.
SELECT
    a.ad_platform,
    COUNT(*) AS total_clicks
FROM analytics.fact_ad_events f
JOIN analytics.dim_ads a
    ON f.ad_id = a.ad_id
WHERE f.event_type = 'Click'
GROUP BY a.ad_platform
ORDER BY total_clicks DESC;

--5)Which age group generated the most purchases?
--Why it matters: Helps identify the age group most likely to convert.
SELECT
    u.age_group,
    COUNT(*) AS total_purchases
FROM analytics.fact_ad_events f
JOIN analytics.dim_users u
    ON f.user_key = u.user_key
WHERE f.event_type = 'Purchase'
  AND f.user_key <> 0
GROUP BY u.age_group
ORDER BY total_purchases DESC;

--6)Which day of the week gets the most user activity?
--Why it matters: Helps identify the days when users are most active.
SELECT
    d.day_name,
    COUNT(*) AS total_events
FROM analytics.fact_ad_events f
JOIN analytics.dim_date d
    ON f.date_key = d.date_key
GROUP BY d.day_name
ORDER BY total_events DESC;

--7)unique user ids
select count(distinct user_id)
from analytics.dim_users;

--8)unique 
SELECT (SELECT COUNT(*) FROM analytics.dim_users WHERE user_key <> 0)  AS unique_users,
       (SELECT COUNT(*) FROM analytics.dim_ads)                         AS unique_ads,
       (SELECT COUNT(DISTINCT campaign_id) FROM analytics.dim_ads)      AS campaigns_with_ads,
       (SELECT COUNT(DISTINCT event_id) FROM analytics.fact_ad_events)  AS unique_events;

--9)Which ad platforms have the best Click-Through Rate (CTR)?
-- Purpose: Compare how effectively each platform turns impressions into clicks.
SELECT
    a.ad_platform,
    SUM(CASE WHEN f.event_type = 'Impression' THEN 1 ELSE 0 END) AS impressions,
    SUM(CASE WHEN f.event_type = 'Click' THEN 1 ELSE 0 END) AS clicks,
    ROUND(
        SUM(CASE WHEN f.event_type = 'Click' THEN 1 ELSE 0 END) * 100.0
        / NULLIF(SUM(CASE WHEN f.event_type = 'Impression' THEN 1 ELSE 0 END), 0),
        2
    ) AS ctr_percent
FROM analytics.fact_ad_events f
JOIN analytics.dim_ads a
    ON f.ad_id = a.ad_id
GROUP BY a.ad_platform
ORDER BY ctr_percent DESC;

--10)Which campaigns generate the most purchases?
-- Purpose: Compare campaigns by purchase-event volume.
SELECT
    a.campaign_id,
    a.campaign_name,
    COUNT(*) AS total_purchases
FROM analytics.fact_ad_events f
JOIN analytics.dim_ads a
    ON f.ad_id = a.ad_id
WHERE f.event_type = 'Purchase'
GROUP BY a.campaign_id, a.campaign_name
ORDER BY total_purchases DESC
LIMIT 5;

-- Key Business Insights from Meta Ads Performance Analysis
-- 1. Campaign Performance: Campaign 42 recorded the highest total event volume with 16,030 events, while Campaign 12 achieved the highest click-through rate (CTR) of 12.93%. This shows that the campaign with the most activity is not necessarily the most effective at generating clicks.
-- 2. Advertising Platform Comparison: Instagram achieved a slightly higher CTR of 11.86% compared with Facebook's 11.76%, while Facebook generated more total clicks (25,389 vs. 14,690). Platform-level purchase and cost data would help determine which platform delivers better business value.
-- 3. Audience Insights: Users aged 25–34 generated the highest number of purchase events (830), followed by users aged 18–24 (635). These two groups accounted for approximately 73.2% of purchase events attributed to known age groups, making them useful segments for further analysis.
-- 4. Engagement and Timing Patterns: Impressions accounted for 339,812 of the 400,000 recorded events. Friday had the highest activity (57,403 events), while Sunday had the lowest (56,990), indicating that overall event volume was relatively consistent across the week.
-- 5. Data Quality and Reliability: The dataset contains 400,000 events, 200 ads, 48 campaigns represented in the ad dimension, and 9,841 known users. However, 6,274 events were associated with unknown users, and 222,527 events fell outside campaign date windows. These issues should be investigated and documented before drawing firm conclusions about campaign performance.