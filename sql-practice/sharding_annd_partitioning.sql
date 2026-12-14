
-- ============================================================
-- DATABASE ENGINEERING LAB
-- HASH, RANGE AND LIST PARTITIONING
-- PostgreSQL
-- ============================================================

-- ============================================================
-- PART 1: HASH PARTITIONING
-- ============================================================

DROP TABLE IF EXISTS users_hash_partitioned CASCADE;

-- Create a parent table partitioned by HASH(user_id).

CREATE TABLE users_hash_partitioned (
    user_id INTEGER NOT NULL,
    name VARCHAR(100) NOT NULL,
    email VARCHAR(150) NOT NULL,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,

    PRIMARY KEY (user_id)
)
PARTITION BY HASH (user_id);


-- Create three hash partitions.

CREATE TABLE users_hash_p0
PARTITION OF users_hash_partitioned
FOR VALUES WITH (MODULUS 3, REMAINDER 0);

CREATE TABLE users_hash_p1
PARTITION OF users_hash_partitioned
FOR VALUES WITH (MODULUS 3, REMAINDER 1);

CREATE TABLE users_hash_p2
PARTITION OF users_hash_partitioned
FOR VALUES WITH (MODULUS 3, REMAINDER 2);


-- Insert 10,000 users.
-- PostgreSQL automatically routes each row
-- to the appropriate partition.

INSERT INTO users_hash_partitioned
    (user_id, name, email)
SELECT
    i,
    'User_' || i,
    'user' || i || '@example.com'
FROM generate_series(1, 10000) AS i;


-- Check total records.

SELECT COUNT(*)
FROM users_hash_partitioned;


-- Check how many records each partition contains.

SELECT
    tableoid::regclass AS partition_name,
    COUNT(*) AS total_users
FROM users_hash_partitioned
GROUP BY tableoid
ORDER BY partition_name;


-- Query a specific user.

SELECT *
FROM users_hash_partitioned
WHERE user_id = 500;


-- Inspect partition pruning / execution plan.

EXPLAIN (ANALYZE, BUFFERS)
SELECT *
FROM users_hash_partitioned
WHERE user_id = 500;


-- ============================================================
-- PART 2: RANGE PARTITIONING
-- ============================================================

DROP TABLE IF EXISTS orders_range_partitioned CASCADE;

-- Create a parent table partitioned by order_date.

CREATE TABLE orders_range_partitioned (
    order_id INTEGER NOT NULL,
    customer_id INTEGER NOT NULL,
    amount NUMERIC(10,2) NOT NULL,
    order_date DATE NOT NULL,

    PRIMARY KEY (order_id, order_date)
)
PARTITION BY RANGE (order_date);


-- Create monthly partitions.

CREATE TABLE orders_2026_jan
PARTITION OF orders_range_partitioned
FOR VALUES FROM ('2026-01-01') TO ('2026-02-01');

CREATE TABLE orders_2026_feb
PARTITION OF orders_range_partitioned
FOR VALUES FROM ('2026-02-01') TO ('2026-03-01');

CREATE TABLE orders_2026_mar
PARTITION OF orders_range_partitioned
FOR VALUES FROM ('2026-03-01') TO ('2026-04-01');


-- Default partition catches dates outside
-- the explicitly created monthly ranges.

CREATE TABLE orders_other_dates
PARTITION OF orders_range_partitioned
DEFAULT;


-- Insert 90,000 orders across January, February and March.

INSERT INTO orders_range_partitioned
    (order_id, customer_id, amount, order_date)
SELECT
    i,
    (i % 1000) + 1,
    ROUND((100 + RANDOM() * 5000)::NUMERIC, 2),
    DATE '2026-01-01' + ((i - 1) % 90)
FROM generate_series(1, 90000) AS i;


-- Check total orders.

SELECT COUNT(*)
FROM orders_range_partitioned;


-- Count records in each partition.

SELECT
    tableoid::regclass AS partition_name,
    COUNT(*) AS total_orders
FROM orders_range_partitioned
GROUP BY tableoid
ORDER BY partition_name;


-- Query February orders.

SELECT *
FROM orders_range_partitioned
WHERE order_date >= '2026-02-01'
  AND order_date < '2026-03-01'
LIMIT 20;


-- Inspect which partitions are accessed.

EXPLAIN (ANALYZE, BUFFERS)
SELECT SUM(amount)
FROM orders_range_partitioned
WHERE order_date >= '2026-02-01'
  AND order_date < '2026-03-01';


-- Calculate monthly revenue.

SELECT
    DATE_TRUNC('month', order_date) AS order_month,
    COUNT(*) AS total_orders,
    SUM(amount) AS total_revenue
FROM orders_range_partitioned
GROUP BY DATE_TRUNC('month', order_date)
ORDER BY order_month;


-- ============================================================
-- PART 3: LIST PARTITIONING
-- ============================================================

DROP TABLE IF EXISTS users_region_partitioned CASCADE;

-- Create a table partitioned by region.

CREATE TABLE users_region_partitioned (
    user_id INTEGER NOT NULL,
    name VARCHAR(100) NOT NULL,
    region VARCHAR(30) NOT NULL,

    PRIMARY KEY (user_id, region)
)
PARTITION BY LIST (region);


-- Create regional partitions.

CREATE TABLE users_india
PARTITION OF users_region_partitioned
FOR VALUES IN ('India');

CREATE TABLE users_usa
PARTITION OF users_region_partitioned
FOR VALUES IN ('USA');

CREATE TABLE users_europe
PARTITION OF users_region_partitioned
FOR VALUES IN ('Europe');


-- Default partition for other regions.

CREATE TABLE users_other_regions
PARTITION OF users_region_partitioned
DEFAULT;


-- Insert sample users.

INSERT INTO users_region_partitioned
    (user_id, name, region)
VALUES
    (1, 'Rahul', 'India'),
    (2, 'Aman', 'India'),
    (3, 'John', 'USA'),
    (4, 'David', 'USA'),
    (5, 'Emma', 'Europe'),
    (6, 'Oliver', 'Europe'),
    (7, 'Alex', 'Australia'),
    (8, 'Sophia', 'Canada');


-- Check regional distribution.

SELECT
    tableoid::regclass AS partition_name,
    COUNT(*) AS total_users
FROM users_region_partitioned
GROUP BY tableoid
ORDER BY partition_name;


-- Retrieve Indian users.

SELECT *
FROM users_region_partitioned
WHERE region = 'India';


-- Inspect partition pruning.

EXPLAIN (ANALYZE, BUFFERS)
SELECT *
FROM users_region_partitioned
WHERE region = 'India';


-- ============================================================
-- PART 4: SIMULATING APPLICATION-LEVEL SHARD ROUTING
-- ============================================================

-- This is a routing demonstration, not actual multi-server
-- sharding. All records remain inside one PostgreSQL database.

SELECT
    user_id,
    name,
    MOD(user_id, 3) AS logical_shard
FROM users_hash_partitioned
WHERE user_id BETWEEN 1 AND 15
ORDER BY user_id;


-- A particular user's logical shard.

SELECT
    user_id,
    MOD(user_id, 3) AS logical_shard
FROM users_hash_partitioned
WHERE user_id = 500;


-- ============================================================
-- PART 5: INSPECT PARTITION METADATA
-- ============================================================

-- List parent tables and their partitions.

SELECT
    parent.relname AS parent_table,
    child.relname AS partition_name
FROM pg_inherits
JOIN pg_class parent
    ON pg_inherits.inhparent = parent.oid
JOIN pg_class child
    ON pg_inherits.inhrelid = child.oid
ORDER BY parent.relname, child.relname;


-- Show partition sizes.

SELECT
    relid::regclass AS partition_name,
    pg_size_pretty(pg_total_relation_size(relid)) AS total_size
FROM pg_partition_tree('users_hash_partitioned')
WHERE isleaf = TRUE
ORDER BY relid::regclass::text;


-- ============================================================
-- END OF PARTITIONING LAB
-- ============================================================
