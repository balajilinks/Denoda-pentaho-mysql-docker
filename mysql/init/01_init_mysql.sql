-- ============================================================================
-- Target MySQL Database Schema (`analytics_dw`)
-- Loaded & transformed by Pentaho Data Integration (PDI) from S3 TSV files
-- ============================================================================

CREATE DATABASE IF NOT EXISTS analytics_dw;
USE analytics_dw;

CREATE TABLE IF NOT EXISTS dim_customers (
    customer_id     INT PRIMARY KEY,
    full_name       VARCHAR(120) NOT NULL,
    email           VARCHAR(120) NOT NULL,
    country_code    VARCHAR(10) NOT NULL,
    segment         VARCHAR(30) NOT NULL,
    account_status  VARCHAR(20) NOT NULL,
    created_at      VARCHAR(30) NOT NULL,
    processed_at    DATETIME NOT NULL
);

CREATE TABLE IF NOT EXISTS dim_products (
    product_id      INT PRIMARY KEY,
    sku             VARCHAR(30) NOT NULL,
    product_name    VARCHAR(120) NOT NULL,
    category_name   VARCHAR(60) NOT NULL,
    department      VARCHAR(60) NOT NULL,
    unit_price      DECIMAL(10, 2) NOT NULL,
    stock_qty       INT NOT NULL,
    price_tier      VARCHAR(20) NOT NULL,
    processed_at    DATETIME NOT NULL
);

CREATE TABLE IF NOT EXISTS fact_orders (
    order_id        INT PRIMARY KEY,
    customer_id     INT NOT NULL,
    customer_name   VARCHAR(120) NOT NULL,
    product_id      INT NOT NULL,
    sku             VARCHAR(30) NOT NULL,
    product_name    VARCHAR(120) NOT NULL,
    quantity        INT NOT NULL,
    unit_price      DECIMAL(10, 2) NOT NULL,
    discount_pct    DECIMAL(5, 2) NOT NULL,
    gross_amount    DECIMAL(12, 2) NOT NULL,
    discount_amount DECIMAL(12, 2) NOT NULL,
    net_amount      DECIMAL(12, 2) NOT NULL,
    order_status    VARCHAR(20) NOT NULL,
    order_date      DATE NOT NULL,
    processed_at    DATETIME NOT NULL
);

CREATE TABLE IF NOT EXISTS etl_batch_log (
    batch_id        INT AUTO_INCREMENT PRIMARY KEY,
    job_name        VARCHAR(100) NOT NULL,
    status          VARCHAR(30) NOT NULL,
    completed_at    DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
);
