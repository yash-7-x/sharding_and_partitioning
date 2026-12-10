
-- ============================================================
-- DATABASE ENGINEERING
-- PROJECT: CONCURRENCY, LOCKS, DEADLOCKS AND MVCC
-- DATABASE: ecommerce_db
-- TECHNOLOGY: POSTGRESQL
--
-- IMPORTANT:
-- Run sections individually where indicated.
-- Concurrency experiments require multiple Query Tool sessions.
-- ============================================================


-- ============================================================
-- SECTION 1: CREATE INVENTORY TABLE
-- ============================================================

DROP TABLE IF EXISTS inventory;

CREATE TABLE inventory (
    id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    product_name VARCHAR(100) NOT NULL,

    stock INTEGER NOT NULL
        CHECK (stock >= 0),

    price NUMERIC(10,2) NOT NULL
        CHECK (price >= 0),

    version INTEGER NOT NULL DEFAULT 1,

    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);


-- Insert sample products

INSERT INTO inventory (product_name, stock, price)
VALUES
    ('iPhone', 1, 80000),
    ('Laptop', 5, 65000),
    ('Headphones', 10, 3000),
    ('Keyboard', 15, 1500),
    ('Monitor', 8, 12000);


-- Display inventory

SELECT * FROM inventory
ORDER BY id;


-- ============================================================
-- SECTION 2: BASIC CONCURRENCY DEMONSTRATION
-- Demonstrates what happens when two transactions
-- read and modify the same inventory.
-- ============================================================

-- RESET TEST DATA BEFORE RUNNING

UPDATE inventory
SET stock = 1
WHERE id = 1;


-- Open TWO separate Query Tool sessions.


-- SESSION A:

-- BEGIN;
-- SELECT stock FROM inventory WHERE id = 1;


-- SESSION B:

-- BEGIN;
-- SELECT stock FROM inventory WHERE id = 1;


-- Both sessions initially see stock = 1.


-- SESSION A:

-- UPDATE inventory
-- SET stock = stock - 1
-- WHERE id = 1;

-- COMMIT;


-- SESSION B:

-- UPDATE inventory
-- SET stock = stock - 1
-- WHERE id = 1;

-- COMMIT;


-- The CHECK constraint rejects SESSION B's update
-- because the resulting stock would be negative.

-- Verify:

SELECT * FROM inventory WHERE id = 1;


-- ============================================================
-- SECTION 3: ATOMIC INVENTORY UPDATE
-- Prevent overselling using a conditional UPDATE.
-- ============================================================

-- Reset inventory

UPDATE inventory
SET stock = 1
WHERE id = 1;


-- Run this statement separately in two sessions
-- at approximately the same time.

UPDATE inventory
SET stock = stock - 1,
    version = version + 1,
    updated_at = CURRENT_TIMESTAMP
WHERE id = 1
AND stock > 0
RETURNING *;


-- Only one session can successfully purchase
-- the final unit.
-- The other session updates zero rows.


-- Verify stock

SELECT * FROM inventory WHERE id = 1;


-- ============================================================
-- SECTION 4: ROW-LEVEL LOCKING
-- Demonstrate SELECT FOR UPDATE.
-- ============================================================

-- Reset inventory

UPDATE inventory
SET stock = 1
WHERE id = 1;


-- SESSION A:

-- BEGIN;

-- SELECT *
-- FROM inventory
-- WHERE id = 1
-- FOR UPDATE;


-- Keep SESSION A open.


-- SESSION B:

-- BEGIN;

-- SELECT *
-- FROM inventory
-- WHERE id = 1
-- FOR UPDATE;


-- SESSION B waits for SESSION A to release its lock.


-- SESSION A:

-- UPDATE inventory
-- SET stock = stock - 1
-- WHERE id = 1
-- AND stock > 0;

-- COMMIT;


-- SESSION B resumes.
-- Under READ COMMITTED, it sees the updated row.


-- SESSION B:

-- UPDATE inventory
-- SET stock = stock - 1
-- WHERE id = 1
-- AND stock > 0;

-- COMMIT;


-- Verify that stock is still zero.

SELECT * FROM inventory WHERE id = 1;


-- ============================================================
-- SECTION 5: SAFE PURCHASE TRANSACTION
-- Lock inventory, check availability and purchase.
-- ============================================================

-- Reset test inventory

UPDATE inventory
SET stock = 5
WHERE id = 2;


BEGIN;

DO $$
DECLARE
    available_stock INTEGER;
BEGIN

    -- Acquire a row-level lock.

    SELECT stock
    INTO available_stock
    FROM inventory
    WHERE id = 2
    FOR UPDATE;

    -- Verify product exists.

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Product does not exist';
    END IF;

    -- Check available inventory.

    IF available_stock < 2 THEN
        RAISE EXCEPTION 'Insufficient inventory';
    END IF;

    -- Deduct inventory.

    UPDATE inventory
    SET stock = stock - 2,
        version = version + 1,
        updated_at = CURRENT_TIMESTAMP
    WHERE id = 2;

    RAISE NOTICE 'Purchase successful';

END $$;

COMMIT;


-- Verify remaining stock

SELECT * FROM inventory WHERE id = 2;


-- ============================================================
-- SECTION 6: DEADLOCK DEMONSTRATION
-- Requires TWO separate Query Tool sessions.
-- ============================================================

-- Reset prices first.

UPDATE inventory
SET price = 1000
WHERE id IN (1, 2);


-- SESSION A:

-- BEGIN;

-- UPDATE inventory
-- SET price = price + 100
-- WHERE id = 1;


-- SESSION B:

-- BEGIN;

-- UPDATE inventory
-- SET price = price + 100
-- WHERE id = 2;


-- SESSION A:

-- UPDATE inventory
-- SET price = price + 100
-- WHERE id = 2;


-- SESSION A now waits for SESSION B.


-- SESSION B:

-- UPDATE inventory
-- SET price = price + 100
-- WHERE id = 1;


-- PostgreSQL detects the deadlock.
-- One transaction is aborted automatically.
-- The other transaction can continue.


-- After the deadlock:
-- Commit the surviving transaction.

-- COMMIT;


-- Verify prices

SELECT * FROM inventory
WHERE id IN (1, 2);


-- ============================================================
-- SECTION 7: PREVENTING DEADLOCKS
-- Acquire locks in a consistent order.
-- ============================================================

BEGIN;

-- Lock products in ascending ID order.

SELECT *
FROM inventory
WHERE id IN (1, 2)
ORDER BY id
FOR UPDATE;


UPDATE inventory
SET price = price + 50
WHERE id IN (1, 2);

COMMIT;


-- Consistent lock ordering reduces deadlock risk.


-- ============================================================
-- SECTION 8: INSPECT DATABASE LOCKS
-- Execute from a THIRD Query Tool session
-- while other sessions are holding locks.
-- ============================================================

SELECT
    pid,
    locktype,
    relation::regclass AS table_name,
    mode,
    granted,
    transactionid
FROM pg_locks
WHERE relation IS NOT NULL
ORDER BY granted, pid;


-- Find blocked sessions and their blockers.

SELECT
    blocked.pid AS blocked_pid,
    blocked_activity.query AS blocked_query,
    blocking.pid AS blocking_pid,
    blocking_activity.query AS blocking_query
FROM pg_stat_activity AS blocked_activity
JOIN pg_locks AS blocked
    ON blocked.pid = blocked_activity.pid
JOIN pg_locks AS blocking
    ON blocking.locktype = blocked.locktype
    AND blocking.database IS NOT DISTINCT FROM blocked.database
    AND blocking.relation IS NOT DISTINCT FROM blocked.relation
    AND blocking.page IS NOT DISTINCT FROM blocked.page
    AND blocking.tuple IS NOT DISTINCT FROM blocked.tuple
    AND blocking.virtualxid IS NOT DISTINCT FROM blocked.virtualxid
    AND blocking.transactionid IS NOT DISTINCT FROM blocked.transactionid
    AND blocking.classid IS NOT DISTINCT FROM blocked.classid
    AND blocking.objid IS NOT DISTINCT FROM blocked.objid
    AND blocking.objsubid IS NOT DISTINCT FROM blocked.objsubid
    AND blocking.pid <> blocked.pid
JOIN pg_stat_activity AS blocking_activity
    ON blocking.pid = blocking_activity.pid
WHERE NOT blocked.granted
AND blocking.granted;


-- Alternative: use PostgreSQL's built-in blocker function.

SELECT
    pid,
    pg_blocking_pids(pid) AS blocking_pids,
    query
FROM pg_stat_activity
WHERE cardinality(pg_blocking_pids(pid)) > 0;


-- ============================================================
-- SECTION 9: MVCC DEMONSTRATION
-- Multi-Version Concurrency Control.
-- ============================================================

-- Reset product price.

UPDATE inventory
SET price = 80000
WHERE id = 1;


-- SESSION A:

-- BEGIN;
-- SET TRANSACTION ISOLATION LEVEL REPEATABLE READ;

-- SELECT price
-- FROM inventory
-- WHERE id = 1;


-- SESSION B:

-- BEGIN;

-- UPDATE inventory
-- SET price = 75000
-- WHERE id = 1;

-- COMMIT;


-- SESSION A:

-- SELECT price
-- FROM inventory
-- WHERE id = 1;

-- SESSION A continues seeing its original snapshot:
-- 80000.

-- COMMIT;


-- A new transaction will see the latest committed price.

SELECT price
FROM inventory
WHERE id = 1;


-- ============================================================
-- SECTION 10: OPTIMISTIC CONCURRENCY CONTROL
-- Use version numbers to detect conflicting updates.
-- ============================================================

-- Reset test product.

UPDATE inventory
SET price = 5000,
    version = 1
WHERE id = 3;


-- First update with expected version = 1.

UPDATE inventory
SET price = 4500,
    version = version + 1,
    updated_at = CURRENT_TIMESTAMP
WHERE id = 3
AND version = 1
RETURNING *;


-- Attempt another update using the old version = 1.

UPDATE inventory
SET price = 4000,
    version = version + 1,
    updated_at = CURRENT_TIMESTAMP
WHERE id = 3
AND version = 1
RETURNING *;


-- The second update should affect zero rows.
-- The version has already changed to 2.


-- Verify result.

SELECT * FROM inventory WHERE id = 3;


-- ============================================================
-- SECTION 11: FINAL INVENTORY REPORT
-- ============================================================

SELECT
    id,
    product_name,
    stock,
    price,
    version,
    updated_at
FROM inventory
ORDER BY id;


-- ============================================================
-- SECTION 12: INVENTORY SUMMARY
-- ============================================================

SELECT
    COUNT(*) AS total_products,
    SUM(stock) AS total_units_available,
    SUM(stock * price) AS total_inventory_value
FROM inventory;


-- ============================================================
-- END OF CONCURRENCY AND LOCKING LAB
-- ============================================================


-- OPTIONAL CLEANUP:
-- DROP TABLE IF EXISTS inventory;
