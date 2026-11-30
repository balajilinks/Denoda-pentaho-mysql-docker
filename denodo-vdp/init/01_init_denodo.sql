-- ============================================================================
-- Denodo Virtual DataPort (VDP) Model Database
-- Simulates Denodo Virtualization Layer over multiple source schemas
-- Exposes 3 Virtual Table Views in schema `denodo_views`:
--   1. denodo_views.v_customers
--   2. denodo_views.v_products
--   3. denodo_views.v_orders
-- ============================================================================

CREATE SCHEMA IF NOT EXISTS crm_source;
CREATE SCHEMA IF NOT EXISTS erp_source;
CREATE SCHEMA IF NOT EXISTS sales_source;
CREATE SCHEMA IF NOT EXISTS denodo_views;

-- ----------------------------------------------------------------------------
-- 1. Underlying Source Tables (simulating federated data sources)
-- ----------------------------------------------------------------------------
CREATE TABLE crm_source.raw_customers (
    customer_id     INTEGER PRIMARY KEY,
    first_name      VARCHAR(50) NOT NULL,
    last_name       VARCHAR(50) NOT NULL,
    email           VARCHAR(120) NOT NULL,
    country_code    VARCHAR(10) NOT NULL,
    segment         VARCHAR(30) NOT NULL,
    is_active       BOOLEAN NOT NULL DEFAULT TRUE,
    created_at      TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE erp_source.raw_categories (
    category_id     INTEGER PRIMARY KEY,
    category_name   VARCHAR(60) NOT NULL,
    department      VARCHAR(60) NOT NULL
);

CREATE TABLE erp_source.raw_products (
    product_id      INTEGER PRIMARY KEY,
    sku             VARCHAR(30) NOT NULL UNIQUE,
    product_name    VARCHAR(120) NOT NULL,
    category_id     INTEGER NOT NULL REFERENCES erp_source.raw_categories(category_id),
    unit_price      NUMERIC(10, 2) NOT NULL,
    stock_qty       INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE sales_source.raw_orders (
    order_id        INTEGER PRIMARY KEY,
    customer_id     INTEGER NOT NULL REFERENCES crm_source.raw_customers(customer_id),
    product_id      INTEGER NOT NULL REFERENCES erp_source.raw_products(product_id),
    quantity        INTEGER NOT NULL,
    discount_pct    NUMERIC(5, 2) NOT NULL DEFAULT 0.00,
    order_status    VARCHAR(20) NOT NULL,
    order_date      DATE NOT NULL
);

-- ----------------------------------------------------------------------------
-- 2. Sample Test Data
-- ----------------------------------------------------------------------------
INSERT INTO crm_source.raw_customers (customer_id, first_name, last_name, email, country_code, segment, is_active) VALUES
(101, 'Alice',   'Johnson',  'alice.johnson@example.com',  'us', 'Enterprise', TRUE),
(102, 'Bob',     'Smith',    'bob.smith@example.com',      'ca', 'Mid-Market', TRUE),
(103, 'Charlie', 'Brown',    'charlie.brown@example.com',  'uk', 'SMB',        TRUE),
(104, 'Diana',   'Prince',   'diana.prince@example.com',   'us', 'Enterprise', TRUE),
(105, 'Ethan',   'Hunt',     'ethan.hunt@example.com',     'de', 'Enterprise', TRUE),
(106, 'Fiona',   'Gallagher','fiona.g@example.com',        'uk', 'SMB',        FALSE),
(107, 'George',  'Miller',   'george.miller@example.com',  'au', 'Mid-Market', TRUE),
(108, 'Hannah',  'Abbott',   'hannah.abbott@example.com',  'ca', 'SMB',        TRUE),
(109, 'Ivan',    'Petrov',   'ivan.petrov@example.com',    'fr', 'Enterprise', TRUE),
(110, 'Julia',   'Roberts',  'julia.roberts@example.com',  'us', 'Mid-Market', TRUE);

INSERT INTO erp_source.raw_categories (category_id, category_name, department) VALUES
(1, 'Cloud Compute',    'Infrastructure'),
(2, 'Data Integration', 'Analytics'),
(3, 'Storage Systems',  'Infrastructure'),
(4, 'Security Tools',   'Cybersecurity');

INSERT INTO erp_source.raw_products (product_id, sku, product_name, category_id, unit_price, stock_qty) VALUES
(201, 'SKU-CLD-01', 'Virtual Data Node',        1,  450.00, 120),
(202, 'SKU-CLD-02', 'Container Cluster Pack',   1, 1200.00,  45),
(203, 'SKU-DAT-01', 'ETL Connector Suite',      2,  750.00,  80),
(204, 'SKU-DAT-02', 'Stream Pipeline Engine',   2, 1500.00,  25),
(205, 'SKU-STR-01', 'S3 Object Gateway',        3,  320.00, 200),
(206, 'SKU-STR-02', 'NVMe Archive Block',       3,  890.00,  60),
(207, 'SKU-SEC-01', 'Zero-Trust Vault',         4,  980.00,  35),
(208, 'SKU-SEC-02', 'TLS Mesh Proxy',           4,  190.00, 150);

INSERT INTO sales_source.raw_orders (order_id, customer_id, product_id, quantity, discount_pct, order_status, order_date) VALUES
(1001, 101, 201, 2, 10.00, 'COMPLETED', '2026-10-01'),
(1002, 102, 203, 1,  0.00, 'COMPLETED', '2026-10-03'),
(1003, 103, 205, 5,  5.00, 'COMPLETED', '2026-10-05'),
(1004, 104, 202, 1, 15.00, 'COMPLETED', '2026-10-08'),
(1005, 105, 204, 2, 10.00, 'SHIPPED',   '2026-10-12'),
(1006, 106, 208, 3,  0.00, 'CANCELLED', '2026-10-14'),
(1007, 107, 206, 2,  5.00, 'COMPLETED', '2026-10-16'),
(1008, 108, 205, 4,  0.00, 'COMPLETED', '2026-10-18'),
(1009, 109, 207, 1, 10.00, 'SHIPPED',   '2026-10-21'),
(1010, 110, 203, 3,  5.00, 'COMPLETED', '2026-10-24'),
(1011, 101, 204, 1, 10.00, 'COMPLETED', '2026-11-02'),
(1012, 104, 207, 2, 15.00, 'COMPLETED', '2026-11-05'),
(1013, 102, 201, 4,  5.00, 'PENDING',   '2026-11-09'),
(1014, 105, 202, 2, 10.00, 'COMPLETED', '2026-11-12'),
(1015, 110, 208, 6,  0.00, 'COMPLETED', '2026-11-15');

-- ----------------------------------------------------------------------------
-- 3. Three Denodo Virtual Table Views (`denodo_views`)
-- ----------------------------------------------------------------------------

-- View 1: Customer Virtual View
CREATE OR REPLACE VIEW denodo_views.v_customers AS
SELECT
    c.customer_id,
    TRIM(c.first_name || ' ' || c.last_name) AS full_name,
    LOWER(c.email) AS email,
    c.country_code,
    c.segment,
    CASE WHEN c.is_active THEN 'ACTIVE' ELSE 'INACTIVE' END AS account_status,
    TO_CHAR(c.created_at, 'YYYY-MM-DD HH24:MI:SS') AS created_at
FROM crm_source.raw_customers c;

-- View 2: Product Catalog Virtual View (federated across products + categories)
CREATE OR REPLACE VIEW denodo_views.v_products AS
SELECT
    p.product_id,
    p.sku,
    p.product_name,
    cat.category_name,
    cat.department,
    p.unit_price,
    p.stock_qty
FROM erp_source.raw_products p
JOIN erp_source.raw_categories cat
  ON p.category_id = cat.category_id;

-- View 3: Order Transactions Virtual View (federated across orders, customers, products)
CREATE OR REPLACE VIEW denodo_views.v_orders AS
SELECT
    o.order_id,
    o.customer_id,
    TRIM(c.first_name || ' ' || c.last_name) AS customer_name,
    o.product_id,
    p.sku,
    p.product_name,
    o.quantity,
    p.unit_price,
    o.discount_pct,
    ROUND((o.quantity * p.unit_price), 2) AS gross_amount,
    o.order_status,
    TO_CHAR(o.order_date, 'YYYY-MM-DD') AS order_date
FROM sales_source.raw_orders o
JOIN crm_source.raw_customers c
  ON o.customer_id = c.customer_id
JOIN erp_source.raw_products p
  ON o.product_id = p.product_id;

-- Grant read-only virtual view access to Denodo service user
GRANT USAGE ON SCHEMA denodo_views TO PUBLIC;
GRANT SELECT ON ALL TABLES IN SCHEMA denodo_views TO PUBLIC;
