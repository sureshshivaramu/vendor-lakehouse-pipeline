# Vendor lakehouse pipeline

An end-to-end data engineering project on Databricks. A vendor drops daily files (orders as CSV, prices as JSON, customers as Parquet). The pipeline loads them into bronze, cleans them in silver, and models them for analysis in gold, following the medallion architecture.

The data is sample vendor data I made for practice. I kept it simple so I could focus on the patterns: incremental loads, merge, SCD type 2, data quality and CI/CD.

## Architecture

One Databricks job, deployed from GitHub with Databricks Asset Bundles:

bronze_ingestion → silver_customers, silver_orders, silver_prices (in parallel) → gold

Catalog: `ingestion`. Schemas: `source` (raw file volume), `bronze`, `silver`, `gold`.

## Project structure

- `Exploration/`: profiling notebooks for customers, orders and prices. Not part of the job.
- `bronze/bronze_ingestion`: loads all three sources with Auto Loader.
- `silver/`: one notebook per source: `silver_customers`, `silver_orders`, `silver_prices`.
- `gold/gold_daily_revenue`: builds dim_customers, dim_products, fact_orders and daily_revenue.
- `setup/grants.sql`: Unity Catalog grants.
- `databricks.yml`: the job, its tasks, schedule and prod target.
- `.github/workflows/ci.yml`: Ruff lint on every pull request.
- `.github/workflows/deploy.yml`: deploys the bundle on every merge to `main`.

## Bronze

- Auto Loader (`cloudFiles`) with `availableNow`, so each run picks up only new files, tracked in a checkpoint.
- Schema is inferred and stored in a schema location. New columns are added with `mergeSchema`.
- Bad values land in `_rescued_data`.
- Adds `ingested_at` and `source_file` for lineage.
- Append only. Change data feed is turned on for `bronze.orders`.

## Silver

- **customers:** dedupe on customer_id (latest `ingested_at`), cast signup_date, lowercase email. Flags `has_email`, `signup_date_in_future`.
- **orders:** reads the bronze change data feed as a stream. A checkpoint tracks the last bronze version read. `foreachBatch` dedupes each batch on order_id, cleans it, adds a `row_hash` of the business columns, then merges into silver on order_id. Matched rows update only if the hash changed. Flags `order_date_in_future`, `quantity_missing`, `channel_missing`, `channel_unknown`, `has_discount`.
- **prices:** dedupe on product_id + price_date, parse the JSON list of market prices with `from_json` and explode to one row per market, flatten the supplier struct. Flags `prices_date_in_future`, `currency_unknown`.

## Gold

Star schema.

- **dim_customers:** SCD type 2 on email, city and country. A change closes the old row (`end_date`, `is_current = false`) and inserts a new current row. Created on the first run, merged after.
- **dim_products:** one row per product, with supplier details.
- **fact_orders:** one row per order. Revenue = quantity × unit_price × (1 − discount_pct / 100). Future-dated orders are left out. Orders with missing quantity are kept and flagged.
- **daily_revenue:** total revenue and order count per order_date, market and channel.
- **run_date:** a job parameter. Blank rebuilds fact_orders and daily_revenue in full. A date like `2026-12-27` replaces only that day with `replaceWhere`, so a bad day can be rerun on its own.

## Data quality

Each source was profiled before silver was built: grain, key, then per column nulls, duplicates, format, range and referential integrity. Each finding is either fixed, flagged or dropped. The profiling notebooks are in `Exploration/`.

## Security

Unity Catalog grants are kept in `setup/grants.sql`:

- `analysts`: read only on `gold`.
- `data_engineers`: all privileges on `bronze`, `silver` and `gold`.

## CI/CD

- **CI:** every pull request to `main` runs Ruff lint. `main` is protected.
- **CD:** every merge to `main` deploys the bundle (`databricks.yml`) to the prod target.
- The job retries each task once and emails on failure.
- Scheduled daily at 6am IST. Paused for now to save cost.

## How to run

1. Create the catalog `ingestion` with schemas `source`, `bronze`, `silver` and `gold`, and the volume `ingestion.source.raw_files`.
2. Upload the vendor files to the volume.
3. Create the groups `analysts` and `data_engineers`, then run `setup/grants.sql`.
4. Deploy with `databricks bundle deploy -t prod`, or merge to `main` and let GitHub Actions deploy it.
5. Open `vendor_lakehouse_job` in Databricks and click Run now. To rerun one day, use Run now with different parameters and set `run_date`.

## How I tested it

- **Incremental load:** added a new orders file with two new orders and one resent order with a changed quantity. Silver orders went to 272 rows, and the resent order was updated, not duplicated.
- **SCD type 2:** changed a customer's city from Mumbai to Pune. The old row closed and a new current row was added.
- **run_date:** counts were 252 for fact_orders and 21 for daily_revenue with no date. With `2026-12-27`, they stayed the same, so only that day was replaced.
- **Grants:** `SHOW GRANTS ON SCHEMA ingestion.gold` listed both groups with the right privileges.

## Assumptions

- `discount` is read as a percent until the vendor confirms.
- The vendor resends whole rows when an order changes. The latest `ingested_at` wins.

## What I learned

- Auto Loader and checkpoints, so each file and change is read only once.
- Change data feed, `foreachBatch` and merge for incremental loads.
- SCD type 2 with two merges and null-safe comparison.
- Profiling data before cleaning it, and flagging instead of dropping.
- Shipping code through branches, pull requests, CI and automatic deploys.

## Next steps

- Handle deletes from the vendor with an `is_deleted` flag and `whenMatchedDelete`.
- A file arrival trigger instead of the schedule.
- Data quality expectations that fail the run on bad data.