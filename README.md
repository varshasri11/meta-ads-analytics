# Meta Ads Performance Analytics

**An end-to-end analytics project on Facebook & Instagram ad data: raw CSVs → Excel audit → PostgreSQL star schema → SQL analysis → Python EDA → Power BI dashboard.**

`400,000 ad events` · `200 ads` · `50 campaigns` · `9,841 users` · `~3 months of activity (May–Aug 2025)`

---

## 1. Problem statement & objectives
A marketing team runs many ad campaigns across Facebook and Instagram and needs to know **what is actually driving engagement and conversions**. This project turns four messy raw files into a clean, analysis-ready warehouse and answers:

1. How does engagement break down across the funnel (impression → click → like / comment / share → purchase)?
2. Which campaigns and platforms perform best, by **volume** and by **efficiency (CTR)**?
3. Which audience segments (age, gender) convert most?
4. When are users most active (hour, weekday, time of day)?
5. How reliable is the data, and what must be fixed before trusting the numbers?

## 2. Dataset
Kaggle Meta ads dataset, split into four CSVs (`data/raw/`):

| File | Rows | Description |
|---|---|---|
| `users.csv` | 9,841 | user_id, gender, age, age_group, country, location, interests |
| `campaigns.csv` | 50 | campaign_id, name, start/end date, duration, total budget |
| `ads.csv` | 200 | ad_id, campaign_id, platform, ad type, target gender / age group / interests |
| `ad_events.csv` | 400,000 | event_id, ad_id, user_id, timestamp, day_of_week, time_of_day, event_type |

Event types: Impression, Click, Like, Comment, Share, Purchase.

## 3. Tech stack
PostgreSQL (pgAdmin) · SQL · Python (pandas, SQLAlchemy, matplotlib, seaborn) · Power BI (DAX) · Excel (Power Pivot)

## 4. Workflow
| Stage | What was done | Where |
|---|---|---|
| Excel audit | Imported all four files into Power Pivot, profiled data, built a first dashboard | `excel/` |
| Staging | Raw CSVs loaded as text into the `staging` schema | `sql/` |
| Cleaning | Repaired corrupted `user_id`s (see below) | `sql/` |
| Star schema | `fact_ad_events` + `dim_users`, `dim_ads`, `dim_date` in the `analytics` schema | `sql/` |
| Validation | 11 reconciliation checks + 11 data-quality checks | `sql/` |
| Analysis | Business questions answered in SQL | `sql/` |
| Python EDA | Event mix, hourly/daily patterns, platform, campaign and age-group views | `notebooks/` |
| Power BI | Data model, DAX measures, dashboard | `powerbi/` |

### Data cleaning
- **`user_id` corruption (Excel):** 225 IDs had been turned into scientific notation (e.g. `1E+05`) and a few into dates (e.g. `Dec-30`).
- **Fix (SQL):** a `user_id_map` table repairs them: zero-padding for normal IDs, scientific-notation IDs matched back through `ad_events`, and 4 date-damaged IDs corrected manually. All 9,841 users were repaired, with no duplicates after repair.
- **Unknown user:** events whose user isn't in `users.csv` are linked to a placeholder `user_key = 0` ("Unknown") instead of being dropped, so event totals still reconcile to 400,000.
- **Budget double-counting guard:** campaign budget is repeated on every ad row in `dim_ads`, so it is never summed from there (de-duplicated by campaign first).

## 5. Data model (star schema)
![Star schema](images/er_diagram_star_schema.jpeg)

| Table | Grain | Key columns |
|---|---|---|
| `fact_ad_events` | one row per event | event_id (PK), ad_id, user_key, date_key, event_timestamp, hour_of_day, day_of_week, time_of_day, event_type |
| `dim_users` | one row per user | user_key (PK), user_id, gender, age, age_group, country, location, interests |
| `dim_ads` | one row per ad (campaign attributes merged in) | ad_id (PK), platform, ad_type, targeting, campaign_id, campaign_name, dates, duration, budget |
| `dim_date` | one row per calendar day | date_key (PK, yyyymmdd), full_date, year, quarter, month, day_name, week_of_year, is_weekend |

Original (raw) model: `images/er_diagram_raw.jpeg`. Power BI model: `images/powerbi_data_model.png`.

## 6. Power BI Dashboard
File: `powerbi/PowerBI_Dashboard.pbix`

![Power BI dashboard](images/powerbi_dashboard.png)

**What's on the page**
- **KPI cards:** Total Clicks (40K), Total Impressions (340K), Total Purchases (2K), Click-Through Rate (11.79%).
- **Top 10 Campaign Performance by Clicks:** ranks campaigns by click volume.
- **Slicers:** Age Group and Country, which filter every visual on the page.
- **Clicks by Advertising Platform:** Facebook vs Instagram.
- **Hourly Ad Engagement Trends:** events by hour of day (0–23).
- **Event Volume by Type:** funnel from impressions to clicks, likes, comments, purchases and shares.
- **Event Share by Platform:** Facebook 63.52% vs Instagram 36.48% of the 400K events.

**DAX measures:** `Click`, `Impression`, `Purchase`, `CTR (%)` (= Clicks ÷ Impressions × 100), `Total Events`.

**Data model:** `fact_ad_events` connected to `dim_users`, `dim_ads` and `dim_date` (one-to-many, star schema).

![Power BI data model](images/powerbi_data_model.png)

## 7. Key findings
**Funnel**
- 339,812 impressions (85% of all events) → 40,079 clicks → 2,031 purchases.
- Overall CTR ≈ **11.8%**; about **5% of clicks** end in a purchase.
- Other engagement: 12,013 likes, 4,108 comments, 1,957 shares.

**Campaigns**
- **Campaign 42** has the highest event volume (16,030); **Campaign 12** has the highest CTR (12.93%). The busiest campaign is not the most efficient one.

**Platforms**
- Instagram CTR **11.86%** vs Facebook **11.76%**: effectively equal.
- Facebook has more total clicks (25,389 vs 14,690) mainly because it runs more ads (127 vs 73), not because it performs better per impression.

**Audience**
- Users aged **25–34 (830 purchases)** and **18–24 (635)** account for ~**73%** of purchases with a known age group.
- User base: 25–34 (4,062) and 18–24 (3,075) are also the largest groups; Male 5,443 · Female 3,395 · Other 1,003.

**Timing**
- Activity is almost flat across all 24 hours (~16.5K events/hour), across weekdays (Friday 57,403 highest, Sunday 56,990 lowest) and times of day (afternoon slightly ahead). There is no strong "best time to advertise" signal in this data.

## 8. Business recommendations
1. **Judge campaigns on CTR and conversion, not just volume.** Shift budget toward high-CTR campaigns like Campaign 12 and review the high-volume, lower-CTR ones.
2. **Treat Facebook and Instagram as equals on efficiency.** Allocate by audience reach and cost rather than assuming one platform converts better.
3. **Prioritise 18–34 audiences** for conversion-focused creatives, and test whether 35+ segments can be grown.
4. **Don't over-optimise scheduling.** With flat hourly/daily patterns, timing is a low-impact lever compared with audience and creative.
5. **Fix tracking gaps** (below) before using this data for budget decisions.

## 9. Data-quality caveats & limitations
- **6,274 events** belong to users not found in `users.csv` (linked to "Unknown").
- **222,527 events** fall outside their campaign's start/end window, which needs investigation before drawing firm conclusions about campaign performance.
- Only **48 of 50 campaigns** have ads attached; the other two have budget but no events.
- The dataset has **no revenue, cost or spend-per-event data**, so ROI, CPC and CPA can't be calculated. Conclusions are about engagement, not profit.
- Interests columns (`users.interests`, `ads.target_interests`) are kept as raw text; no interest-level analysis yet.

## 10. Repository structure
```
├── data/raw/          # ads, campaigns, users, ad_events (CSV)
├── excel/             # Excel audit + dashboard (Power Pivot model)
├── sql/               # staging, cleaning, star schema, validation, analysis
├── notebooks/         # Python EDA (meta_ads_eda.ipynb)
├── powerbi/           # PowerBI_Dashboard.pbix
├── images/            # ER diagrams, data models, dashboard screenshots
├── requirements.txt
└── README.md
```

## 11. How to reproduce
1. Create a PostgreSQL database `meta_ads_analytics`.
2. Run the staging section of `sql/meta_ads_analytics.sql`, load the four CSVs from `data/raw/` into the `staging` tables, then run the rest of the script (cleaning → star schema → validation → analysis).
3. Install dependencies: `pip install -r requirements.txt`
4. Set your connection string and open the notebook:
   ```bash
   export DATABASE_URL="postgresql+psycopg2://USER:PASSWORD@localhost:5432/meta_ads_analytics"
   jupyter notebook notebooks/meta_ads_eda.ipynb
   ```
   (Windows cmd: `set DATABASE_URL=...`)
5. Open `powerbi/PowerBI_Dashboard.pbix` in Power BI Desktop and re-point the data source to your PostgreSQL instance if prompted.

## 12. Skills demonstrated
Data cleaning & auditing · dimensional modelling (star schema) · advanced SQL (CTEs, window functions, joins, validation checks) · Python EDA & visualisation · DAX & Power BI modelling · Excel Power Pivot · business storytelling

## Author
**Bantu Varshasri** · [varshasr.com](https://varshasr.com) · [GitHub](https://github.com/varshasri11)
