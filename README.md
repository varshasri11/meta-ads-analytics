# Meta Ads Performance Analytics

End-to-end analytics project on a Meta (Facebook / Instagram) advertising dataset: **400,000 ad events, 200 ads, 50 campaigns, 9,841 users**. Raw CSVs → Excel audit → PostgreSQL star schema → SQL analysis → Python EDA → Power BI dashboard.

## Tech stack
PostgreSQL (pgAdmin) · SQL · Python (pandas, SQLAlchemy, matplotlib, seaborn) · Power BI (DAX) · Excel (Power Pivot)

## Workflow
1. **Excel** – data audit (found scientific-notation / date-damaged `user_id`s and events with no matching user) and a quick Excel dashboard.
2. **PostgreSQL staging** – raw CSVs loaded as text into a `staging` schema.
3. **Cleaning** – `user_id` repaired via a mapping table (zero-padding, scientific notation matched back through `ad_events`, 4 date-damaged IDs fixed manually).
4. **Star schema** (`analytics` schema) – `fact_ad_events` + `dim_users`, `dim_ads` (campaign attributes merged in), `dim_date`.
5. **Validation** – 11 reconciliation checks and 11 data-quality checks in SQL.
6. **Analysis** – business questions answered in SQL, then explored in Python.
7. **Power BI** – data model, DAX measures (Click, Impression, Purchase, CTR %, Total Events) and dashboard.

## Data model
![Star schema](images/er_diagram_star_schema.jpeg)

## Key findings
- **Funnel:** 339,812 impressions out of 400,000 events; 40,079 clicks → 2,031 purchases (~5% of clicks).
- **Campaigns:** Campaign 42 has the highest event volume (16,030); Campaign 12 has the highest CTR (12.93%). Volume ≠ effectiveness.
- **Platforms:** Instagram CTR 11.86% vs Facebook 11.76% — essentially equal. Facebook has more total clicks (25,389 vs 14,690) because it runs more ads (127 vs 73).
- **Audience:** ages 25–34 (830) and 18–24 (635) account for ~73% of purchases with a known age group.
- **Timing:** activity is almost flat across hours, weekdays and times of day (Friday highest, Sunday lowest, small gap).

## Data-quality caveats
- 6,274 events belong to users not present in `users.csv` (linked to an "Unknown" user).
- 222,527 events fall outside their campaign's start/end window — worth investigating before drawing firm conclusions about campaign performance.
- Purchase / revenue / cost data is not in the dataset, so ROI and cost-per-click can't be computed.

## Repository structure
```
├── data/raw/          # ads, campaigns, users, ad_events (CSV)
├── excel/             # Excel audit + dashboard (Power Pivot model)
├── sql/               # staging, cleaning, star schema, validation, analysis queries
├── notebooks/         # Python EDA (meta_ads_eda.ipynb)
├── powerbi/           # PowerBI_Dashboard.pbix
└── images/            # ER diagrams, data models, dashboard screenshots
```

## How to reproduce
1. Create a PostgreSQL database `meta_ads_analytics` and run `sql/meta_ads_analytics.sql` (load the four CSVs from `data/raw/` into the `staging` tables first).
2. `pip install -r requirements.txt`
3. Set your connection string, then run the notebook:
   ```bash
   export DATABASE_URL="postgresql+psycopg2://USER:PASSWORD@localhost:5432/meta_ads_analytics"
   jupyter notebook notebooks/meta_ads_eda.ipynb
   ```
4. Open `powerbi/PowerBI_Dashboard.pbix` in Power BI Desktop (re-point the data source to your PostgreSQL instance if prompted).

## Screenshots
![Excel dashboard](images/excel_dashboard.png)
![Power BI data model](images/powerbi_data_model.png)

## Author
Bantu Varshasri · [varshasr.com](https://varshasr.com)
