# Denodo → Python TSV → Mounted S3 → Pentaho PDI → MySQL (Docker Model Project)

A fully dockerized, 100% open-source end-to-end ETL model project demonstrating:
1. **Denodo Virtual DataPort (VDP) model** with **3 virtual table views** backed by sample source tables.
2. **Python extractor** reading all 3 Denodo views and exporting **Tab-Separated Values (`.tsv`)** files to a **Docker-mounted S3 folder** (`s3fs-fuse` over MinIO).
3. **Pentaho Data Integration (PDI / Kettle CE 9.4)** job (`kitchen.sh`) reading the TSV files from the mounted S3 folder, transforming/filtering/enriching the records, and upserting them into **MySQL 8.4**.

---

## Architecture

```text
┌──────────────────────────┐
│  denodo-vdp (PostgreSQL) │  3 Views in `denodo_views`:
│  Port 9996 -> 5432       │   • v_customers (10 rows)
│                          │   • v_products  (8 rows)
│                          │   • v_orders    (15 rows)
└────────────┬─────────────┘
             │ psycopg2 (SQL over PG wire protocol)
             ▼
┌──────────────────────────┐       s3fs FUSE (/mnt/s3)       ┌──────────────────────┐
│    python-extractor      │ ──────────────────────────────► │   minio (Open S3)    │
│  extract_denodo_views.py │   Writes *.tsv + _SUCCESS       │  Bucket:             │
└──────────────────────────┘                                 │  denodo-exports/tsv  │
                                                             └──────────┬───────────┘
┌──────────────────────────┐       s3fs FUSE (/mnt/s3)                  │
│         s3-mount         │ ◄──────────────────────────────────────────┤
│  (Inspectable S3 mount)  │                                            │
└──────────────────────────┘                                            ▼
                                                             ┌──────────────────────┐
┌──────────────────────────┐   MySQL JDBC (Connector/J 8.4)  │     pentaho-pdi      │
│    mysql-db (MySQL 8.4)  │ ◄────────────────────────────── │  etl_s3_to_mysql.kjb │
│   Database: analytics_dw │   Upserts dim_customers,        │  + 3 .ktr pipelines  │
└──────────────────────────┘   dim_products, fact_orders     └──────────────────────┘
```

### Why These Open-Source Images?
| Component | Open-Source Image / Base | Purpose |
|---|---|---|
| **Denodo VDP Simulator** | `postgres:16-alpine` | Models Denodo VDP's PostgreSQL-compatible wire protocol (port `9996`) with underlying `crm_source`, `erp_source`, `sales_source` tables and 3 federated views in `denodo_views`. |
| **S3 Object Storage** | `minio/minio:latest` & `minio/mc:latest` | Open-source S3-compatible object store + bucket initializer. |
| **S3 Mount in Docker** | `debian:bookworm-slim` + `s3fs` (`s3fs-fuse`) | Mounts `s3://denodo-exports` at `/mnt/s3` inside Docker containers using FUSE (no host-side S3 mount needed; works identically on macOS, Linux, and Windows WSL2). |
| **Python Extractor** | `python:3.11-slim-bookworm` + `s3fs` | Queries the 3 Denodo views and writes UTF-8 `.tsv` files into `/mnt/s3/tsv/`. |
| **Pentaho PDI (Kettle)** | `eclipse-temurin:11-jre-jammy` + `pdi-ce-9.4.0.0-343` + `mysql-connector-j-8.4.0` | Runs headless `kitchen.sh` job (`etl_s3_to_mysql.kjb`) and 3 `.ktr` transformations. |
| **Target Database** | `mysql:8.4` | Target `analytics_dw` warehouse (`dim_customers`, `dim_products`, `fact_orders`, `etl_batch_log`). |

> **Connecting to an enterprise Denodo VDP instance:** Point `DENODO_HOST` and `DENODO_PORT` (`9996` for Denodo's PostgreSQL-wire ODBC/JDBC endpoint, or swap `psycopg2` for `jaydebeapi` with `denodo-vdp-jdbcdriver.jar` on port `9999`) in [`.env`](file:///Users/codeseed/learning/Denoda-pentaho-mysql-docker/.env).

---

## Project Structure

- [docker-compose.yml](file:///Users/codeseed/learning/Denoda-pentaho-mysql-docker/docker-compose.yml) — Full multi-container orchestration
- [denodo-vdp/init/01_init_denodo.sql](file:///Users/codeseed/learning/Denoda-pentaho-mysql-docker/denodo-vdp/init/01_init_denodo.sql) — Sample source tables & 3 Denodo views (`v_customers`, `v_products`, `v_orders`)
- [s3-mount/](file:///Users/codeseed/learning/Denoda-pentaho-mysql-docker/s3-mount/Dockerfile) — Dedicated `s3fs` mount container
- [python-extractor/extract_denodo_views.py](file:///Users/codeseed/learning/Denoda-pentaho-mysql-docker/python-extractor/extract_denodo_views.py) — Python script extracting the 3 views into TSV files on `/mnt/s3/tsv/`
- [pentaho-pdi/jobs/etl_s3_to_mysql.kjb](file:///Users/codeseed/learning/Denoda-pentaho-mysql-docker/pentaho-pdi/jobs/etl_s3_to_mysql.kjb) — Master PDI job orchestrating the 3 transformations and audit logging
- [pentaho-pdi/jobs/tr_load_customers.ktr](file:///Users/codeseed/learning/Denoda-pentaho-mysql-docker/pentaho-pdi/jobs/tr_load_customers.ktr) — Trims/standardizes customer strings and upserts `dim_customers`
- [pentaho-pdi/jobs/tr_load_products.ktr](file:///Users/codeseed/learning/Denoda-pentaho-mysql-docker/pentaho-pdi/jobs/tr_load_products.ktr) — Computes `price_tier` (`STARTER` / `STANDARD` / `ENTERPRISE`) and upserts `dim_products`
- [pentaho-pdi/jobs/tr_load_orders.ktr](file:///Users/codeseed/learning/Denoda-pentaho-mysql-docker/pentaho-pdi/jobs/tr_load_orders.ktr) — Filters out `CANCELLED` orders, calculates `discount_amount` and `net_amount`, and upserts `fact_orders`
- [mysql/init/01_init_mysql.sql](file:///Users/codeseed/learning/Denoda-pentaho-mysql-docker/mysql/init/01_init_mysql.sql) — Target MySQL tables in `analytics_dw`

---

## Quick Start

1. **See all helper targets:**
   ```bash
   make help
   ```

2. **Build and run the entire ETL stack:**
   ```bash
   make run
   ```
   *(Or start infrastructure first with `make up`, then run `make run-extract` and `make run-pdi` individually.)*

3. **Inspect the Denodo views and mounted S3 folder inside Docker:**
   ```bash
   make inspect-denodo
   make inspect-s3
   ```
   You can also open the **MinIO Web Console** at `http://localhost:9001` (`minioadmin` / `minioadmin123`) and browse the `denodo-exports` bucket.

4. **Verify processed data in MySQL:**
   ```bash
   make verify-mysql
   ```
   Expected results:
   - `dim_customers`: **10 rows** (`country_code` uppercased, `processed_at` populated)
   - `dim_products`: **8 rows** (`price_tier` computed as `STARTER` / `STANDARD` / `ENTERPRISE`)
   - `fact_orders`: **14 rows** (order `1006` with `CANCELLED` status filtered out by PDI; `discount_amount` and `net_amount` calculated)
   - `etl_batch_log`: **1 `SUCCESS` entry**

5. **Re-run individual pipeline steps (idempotent upserts):**
   ```bash
   make run-extract
   make run-pdi
   ```

6. **Stop or tear down everything (including volumes):**
   ```bash
   make down
   make clean
   ```

---

## Automated Tests

- **Unit & Static Contract Tests** (runs locally without Docker; validates Python TSV extraction logic, Denodo view SQL, Kettle XML steps/separators, and MySQL column alignment):
  ```bash
  make test-unit
  ```
- **Full Docker End-to-End Tests** (spins up the Docker Compose stack, asserts Denodo views, FUSE S3 mount & MinIO objects, TSV formatting, MySQL transformations/filtering, and re-run idempotency):
  ```bash
  make test-e2e
  ```
- **Run both suites + CI:**
  ```bash
  make test
  ```
  A GitHub Actions workflow is also included at [e2e.yml](file:///Users/codeseed/learning/Denoda-pentaho-mysql-docker/.github/workflows/e2e.yml).
