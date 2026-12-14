
-- ============================================================
-- POSTGRESQL REPLICATION AND READ SCALING
-- Primary-Replica Architecture Demonstration
--
-- IMPORTANT:
-- This is an educational simulation using two databases.
-- It does NOT configure real PostgreSQL streaming replication.
--
-- Run this file section by section in pgAdmin 4.
-- ============================================================


-- ============================================================
-- SECTION 1: CREATE PRIMARY DATABASE
-- ============================================================

-- Run this command separately from the other sections.
-- You cannot create a database while connected to another
-- transaction block.

CREATE DATABASE replication_primary;


-- ============================================================
-- SECTION 2: CREATE REPLICA DATABASE
-- ============================================================

-- Run separately, after connecting to an appropriate database.

CREATE DATABASE replication_replica;


-- ============================================================
-- SECTION 3: CREATE TABLE ON PRIMARY
-- ============================================================

-- Connect pgAdmin Query Tool to replication_primary.

CREATE TABLE IF NOT EXISTS products (
    id INTEGER PRIMARY KEY,
    name VARCHAR(100) NOT NULL,
    price NUMERIC(10,2) NOT NULL CHECK (price >= 0),
    stock INTEGER NOT NULL CHECK (stock >= 0),
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);


-- ============================================================
-- SECTION 4: INSERT DATA INTO PRIMARY
-- ============================================================

INSERT INTO products (id, name, price, stock)
VALUES
    (1, 'Laptop', 65000, 10),
    (2, 'Phone', 35000, 20),
    (3, 'Headphones', 3000, 50),
    (4, 'Monitor', 15000, 15)
ON CONFLICT (id) DO NOTHING;


-- Verify primary data.

SELECT * FROM products ORDER BY id;


-- ============================================================
-- SECTION 5: CREATE THE SAME TABLE ON REPLICA
-- ============================================================

-- Open another pgAdmin Query Tool.
-- Connect it to replication_replica.

CREATE TABLE IF NOT EXISTS products (
    id INTEGER PRIMARY KEY,
    name VARCHAR(100) NOT NULL,
    price NUMERIC(10,2) NOT NULL CHECK (price >= 0),
    stock INTEGER NOT NULL CHECK (stock >= 0),
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);


-- ============================================================
-- SECTION 6: INITIAL DATA SYNCHRONIZATION
-- ============================================================

-- This simulates the initial copy of primary data to replica.
-- Execute this in replication_replica.

INSERT INTO products (id, name, price, stock)
VALUES
    (1, 'Laptop', 65000, 10),
    (2, 'Phone', 35000, 20),
    (3, 'Headphones', 3000, 50),
    (4, 'Monitor', 15000, 15)
ON CONFLICT (id) DO UPDATE
SET
    name = EXCLUDED.name,
    price = EXCLUDED.price,
    stock = EXCLUDED.stock,
    updated_at = EXCLUDED.updated_at;


-- Verify replica data.

SELECT * FROM products ORDER BY id;


-- ============================================================
-- SECTION 7: UPDATE DATA ON PRIMARY
-- ============================================================

-- Connect to replication_primary before running this.

UPDATE products
SET
    price = 60000,
    updated_at = CURRENT_TIMESTAMP
WHERE id = 1;

-- Check primary.

SELECT * FROM products WHERE id = 1;


-- ============================================================
-- SECTION 8: DEMONSTRATE REPLICATION LAG / STALE READ
-- ============================================================

-- Connect to replication_replica.
-- The replica still has the old Laptop price: 65000.

SELECT * FROM products WHERE id = 1;

-- Why?
-- The primary was updated, but we have not synchronized
-- the replica yet.
--
-- A real asynchronous replica can also temporarily return
-- stale data while it replays received WAL records.


-- ============================================================
-- SECTION 9: MANUAL REPLICATION / SYNCHRONIZATION
-- ============================================================

-- Connect to replication_replica.
-- Apply the change manually to simulate synchronization.

UPDATE products
SET
    price = 60000,
    updated_at = CURRENT_TIMESTAMP
WHERE id = 1;

-- Check replica again.

SELECT * FROM products WHERE id = 1;


-- ============================================================
-- SECTION 10: READ SCALING DEMONSTRATION
-- ============================================================

-- In a primary-replica architecture:
--
-- WRITE QUERIES -> PRIMARY
-- READ QUERIES  -> REPLICAS
--
-- Example write query: run on replication_primary.

UPDATE products
SET
    stock = stock - 1,
    updated_at = CURRENT_TIMESTAMP
WHERE id = 2
  AND stock > 0
RETURNING *;


-- Example read query: run on replication_replica.

SELECT * FROM products
WHERE id = 2;


-- NOTE:
-- The replica will not automatically receive the stock update.
-- Synchronize it manually for this educational simulation.


-- ============================================================
-- SECTION 11: REPLICATION ARCHITECTURE EXAMPLE
-- ============================================================

-- Example architecture:
--
--                  APPLICATION
--                       |
--              DATABASE ROUTER
--                 /         \
--                /           \
--          WRITE QUERIES   READ QUERIES
--               |              |
--          PRIMARY DB      REPLICA DB
--                              |
--                       READ-ONLY WORKLOAD
--
-- The application routes writes to the primary.
-- Read queries can be distributed among replicas.
--
-- Real PostgreSQL physical standby replicas are normally
-- read-only while in recovery.


-- ============================================================
-- SECTION 12: REAL REPLICATION MONITORING QUERIES
-- ============================================================

-- IMPORTANT:
-- These queries are for an actual streaming replication setup.
-- They will not show a real replica connection in our manual
-- two-database simulation.


-- Run on the actual PRIMARY:

SELECT
    application_name,
    state,
    sync_state,
    sent_lsn,
    write_lsn,
    flush_lsn,
    replay_lsn
FROM pg_stat_replication;


-- Run on an actual STANDBY / REPLICA:

SELECT
    pg_is_in_recovery() AS is_standby,
    pg_last_wal_receive_lsn() AS received_lsn,
    pg_last_wal_replay_lsn() AS replayed_lsn,
    pg_last_xact_replay_timestamp() AS last_replay_time;


-- ============================================================
-- SECTION 13: CHECK DATA CONSISTENCY
-- ============================================================

-- Run the same query on both databases and compare results.

SELECT
    COUNT(*) AS total_products,
    SUM(stock) AS total_stock,
    SUM(price * stock) AS total_inventory_value
FROM products;


-- ============================================================
-- END OF REPLICATION LAB
-- ============================================================
