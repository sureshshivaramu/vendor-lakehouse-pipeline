# Vendor lakehouse pipeline

An end-to-end batch pipeline on Databricks. A vendor drops daily files (orders as CSV, prices as JSON, customers as Parquet). The pipeline loads them into bronze, cleans them in silver, and models them for analysis in gold, following the medallion architecture.

## Architecture

One Databricks job, deployed from GitHub with Databricks Asset Bundles:

bronze_ingestion → silver_customers, silver_orders, silver_prices (in parallel) → gold

Catalog: `ingestion`. Schemas: `source` (raw file volume), `bronze`, `silver`, `gold`.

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

## Data quality

Each source was profiled before silver was built: grain, key, then per column nulls, duplicates, format, range and referential integrity. Each finding is either fixed, flagged or dropped. The profiling notebooks are in `Exploration/`.

## CI/CD

- **CI:** every pull request to `main` runs Ruff lint. `main` is protected.
- **CD:** every merge to `main` deploys the bundle (`databricks.yml`) to the prod target.
- The job retries each task once and emails on failure.

## Assumptions

- `discount` is read as a percent until the vendor confirms.
- The vendor resends whole rows when an order changes. The latest `ingested_at` wins.

## Next steps

- Unity Catalog grants (analysts read gold only).
- A `run_date` parameter instead of the current date.
- A schedule or file arrival trigger.
- Data quality expectations that fail the run on bad data.