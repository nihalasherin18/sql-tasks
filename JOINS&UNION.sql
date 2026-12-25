
CREATE DATABASE project_superstore ;
USE project_superstore;
SELECT * FROM cleaning_log;

-- Staging table: every column is VARCHAR on purpose. Typing happens later, in SQL (Phase 3).
CREATE TABLE stg_superstore (
    row_id        VARCHAR(10),
    order_id      VARCHAR(30),
    order_date    VARCHAR(15),
    ship_date     VARCHAR(15),
    ship_mode     VARCHAR(30),
    customer_id   VARCHAR(20),
    customer_name VARCHAR(100),
    segment       VARCHAR(30),
    country       VARCHAR(50),
    city          VARCHAR(100),
    state         VARCHAR(100),
    postal_code   VARCHAR(10),
    region        VARCHAR(20),
    product_id    VARCHAR(30),
    category      VARCHAR(50),
    sub_category  VARCHAR(50),
    product_name  VARCHAR(300),
    sales         VARCHAR(30),
    quantity      VARCHAR(10),
    discount      VARCHAR(10),
    profit        VARCHAR(30)
);

SELECT COUNT(*) AS rows_in_staging FROM stg_superstore;

USE project_superstore;
DESCRIBE stg_superstore;
SELECT * FROM stg_superstore LIMIT 10;

SELECT COUNT(*) AS row_count FROM stg_superstore;

SELECT 'sales' AS metric, MIN(CAST(sales AS DECIMAL(12,4))) AS min_val, MAX(CAST(sales AS DECIMAL(12,4))) AS max_val, ROUND(AVG(CAST(sales AS DECIMAL(12,4))),2) AS avg_val FROM stg_superstore
UNION ALL
SELECT 'quantity', MIN(CAST(quantity AS SIGNED)), MAX(CAST(quantity AS SIGNED)), ROUND(AVG(CAST(quantity AS SIGNED)),2) FROM stg_superstore
UNION ALL
SELECT 'discount', MIN(CAST(discount AS DECIMAL(4,2))), MAX(CAST(discount AS DECIMAL(4,2))), ROUND(AVG(CAST(discount AS DECIMAL(4,2))),2) FROM stg_superstore
UNION ALL
SELECT 'profit', MIN(CAST(profit AS DECIMAL(12,4))), MAX(CAST(profit AS DECIMAL(12,4))), ROUND(AVG(CAST(profit AS DECIMAL(12,4))),2) FROM stg_superstore;

-- E3: Distinct values in key columns (candidate keys and categories)
SELECT COUNT(*) AS total_rows,
       COUNT(DISTINCT row_id)      AS distinct_row_id,
       COUNT(DISTINCT order_id)    AS distinct_orders,
       COUNT(DISTINCT customer_id) AS distinct_customers,
       COUNT(DISTINCT product_id)  AS distinct_products,
       COUNT(DISTINCT ship_mode)   AS ship_modes,
       COUNT(DISTINCT segment)     AS segments,
       COUNT(DISTINCT region)      AS regions,
       COUNT(DISTINCT state)       AS states,
       COUNT(DISTINCT category)    AS categories,
       COUNT(DISTINCT sub_category) AS sub_categories
FROM stg_superstore;

-- E4: Rows per category (distribution)
SELECT category, COUNT(*) AS row_count FROM stg_superstore GROUP BY category ORDER BY COUNT(*) DESC;

-- Candidate keys (from E3):
--   row_id      -> unique per line item  => PRIMARY KEY of order_items
--   order_id    -> 5009 values           => PRIMARY KEY of orders
--   customer_id -> 793 values            => PRIMARY KEY of customers
--   product_id  -> 1862 values           => PRIMARY KEY of products
-- Foreign keys: orders.customer_id -> customers, order_items.order_id -> orders,
--               order_items.product_id -> products
-- Types flagged: order_date / ship_date are text (m/d/yyyy); sales, discount, profit are text numbers.

USE project_superstore;
SET SQL_SAFE_UPDATES = 0;  

DROP TABLE IF EXISTS cleaning_log;
CREATE TABLE cleaning_log (
    log_id INT AUTO_INCREMENT PRIMARY KEY,
    step VARCHAR(40), metric VARCHAR(250), before_count INT, after_count INT);

-- 1. Baseline ---------------------------------------------------------
INSERT INTO cleaning_log (step, metric, before_count, after_count)
SELECT '1. Baseline', 'Rows loaded into staging', COUNT(*), COUNT(*) FROM stg_superstore;


-- 6. Fix data types: build a properly typed table -----------------------
DROP TABLE IF EXISTS superstore_clean;
CREATE TABLE superstore_clean (
    row_id INT PRIMARY KEY,
    order_id VARCHAR(30) NOT NULL, order_date DATE, ship_date DATE,
    ship_mode VARCHAR(30), customer_id VARCHAR(20) NOT NULL, customer_name VARCHAR(100),
    segment VARCHAR(30), country VARCHAR(50), city VARCHAR(100), state VARCHAR(100),
    postal_code CHAR(5), region VARCHAR(20), product_id VARCHAR(30) NOT NULL,
    category VARCHAR(50), sub_category VARCHAR(50), product_name VARCHAR(300),
    sales DECIMAL(12,4), quantity INT, discount DECIMAL(4,2), profit DECIMAL(12,4),
    is_loss TINYINT DEFAULT 0
);
INSERT INTO superstore_clean
      (row_id, order_id, order_date, ship_date, ship_mode, customer_id, customer_name, segment, country, city, state,
       postal_code, region, product_id, category, sub_category, product_name, sales, quantity, discount, profit)
SELECT CAST(row_id AS UNSIGNED), order_id, STR_TO_DATE(order_date,'%m/%d/%Y'), STR_TO_DATE(ship_date,'%m/%d/%Y'),
       ship_mode, customer_id, customer_name, segment, country, city, state, postal_code, region, product_id,
       category, sub_category, product_name,
       CAST(sales AS DECIMAL(12,4)), CAST(quantity AS SIGNED), CAST(discount AS DECIMAL(4,2)), CAST(profit AS DECIMAL(12,4))
FROM stg_superstore;

-- 7. Remove duplicates with ROW_NUMBER() --------------------------------
-- Same order, product, sales, quantity, discount and profit = a duplicated line item.
SET @rows_before = (SELECT COUNT(*) FROM superstore_clean);
DELETE FROM superstore_clean
WHERE row_id IN (
    SELECT row_id FROM (
        SELECT row_id,
               ROW_NUMBER() OVER (PARTITION BY order_id, product_id, sales, quantity, discount, profit ORDER BY row_id) AS rn
        FROM superstore_clean
    ) t
    WHERE rn > 1
);
SET @rows_after = (SELECT COUNT(*) FROM superstore_clean);
INSERT INTO cleaning_log (step, metric, before_count, after_count)
VALUES ('7. Remove duplicates', 'Total rows (duplicate line items removed)', @rows_before, @rows_after);

-- 8. Outliers --------------------------------------------------------------
SET @nonpos = (SELECT COUNT(*) FROM superstore_clean WHERE sales <= 0 OR quantity <= 0);
INSERT INTO cleaning_log (step, metric, before_count, after_count)
VALUES ('8a. Outliers', 'Rows with sales <= 0 or quantity <= 0', @nonpos, @nonpos);

UPDATE superstore_clean SET is_loss = CASE WHEN profit < 0 THEN 1 ELSE 0 END;
INSERT INTO cleaning_log (step, metric, before_count, after_count)
SELECT '8b. Outliers', 'Loss-making rows (profit < 0) - kept and flagged with is_loss, not deleted', 0, SUM(is_loss) FROM superstore_clean;

SET @hd = (SELECT COUNT(*) FROM superstore_clean WHERE discount > 0.5);
INSERT INTO cleaning_log (step, metric, before_count, after_count)
VALUES ('8c. Outliers', 'Rows with discount > 50% - kept (valid clearance pricing)', @hd, @hd);

SELECT * FROM cleaning_log;
USE project_superstore;

-- Normalise the flat file into 4 related tables ---------------------------
DROP TABLE IF EXISTS order_items; DROP TABLE IF EXISTS orders;
DROP TABLE IF EXISTS products;    DROP TABLE IF EXISTS customers;

CREATE TABLE customers (
    customer_id   VARCHAR(20)  PRIMARY KEY,
    customer_name VARCHAR(100) NOT NULL,
    segment       VARCHAR(30)  NOT NULL
);

CREATE TABLE products (
    product_id   VARCHAR(30)  PRIMARY KEY,
    product_name VARCHAR(300) NOT NULL,
    category     VARCHAR(50)  NOT NULL,
    sub_category VARCHAR(50)  NOT NULL
) ENGINE=InnoDB;

CREATE TABLE orders (
    order_id    VARCHAR(30) PRIMARY KEY,
    order_date  DATE        NOT NULL,
    ship_date   DATE        NOT NULL,
    ship_mode   VARCHAR(30) NOT NULL,
    customer_id VARCHAR(20) NOT NULL,
    country     VARCHAR(50), city VARCHAR(100), state VARCHAR(100),
    postal_code CHAR(5),     region VARCHAR(20),
    CONSTRAINT fk_orders_customer FOREIGN KEY (customer_id) REFERENCES customers (customer_id),
    INDEX idx_orders_date (order_date)
) ENGINE=InnoDB;

CREATE TABLE order_items (
    row_id     INT PRIMARY KEY,
    order_id   VARCHAR(30) NOT NULL,
    product_id VARCHAR(30) NOT NULL,
    sales DECIMAL(12,4), quantity INT, discount DECIMAL(4,2), profit DECIMAL(12,4), is_loss TINYINT,
    CONSTRAINT fk_items_order   FOREIGN KEY (order_id)   REFERENCES orders (order_id),
    CONSTRAINT fk_items_product FOREIGN KEY (product_id) REFERENCES products (product_id)
) ENGINE=InnoDB;

INSERT INTO customers SELECT DISTINCT customer_id, customer_name, segment FROM superstore_clean;

-- one canonical name per product_id: the most frequent one
INSERT INTO products
SELECT product_id, product_name, category, sub_category FROM (
    SELECT product_id, product_name, category, sub_category,
           ROW_NUMBER() OVER (PARTITION BY product_id ORDER BY COUNT(*) DESC, product_name) AS rn
    FROM superstore_clean
    GROUP BY product_id, product_name, category, sub_category
) t
WHERE rn = 1;

INSERT INTO orders
SELECT order_id, MIN(order_date), MIN(ship_date), MIN(ship_mode), MIN(customer_id),
       MIN(country), MIN(city), MIN(state), MIN(postal_code), MIN(region)
FROM superstore_clean GROUP BY order_id;

INSERT INTO order_items SELECT row_id, order_id, product_id, sales, quantity, discount, profit, is_loss FROM superstore_clean;

-- Log step 9 and confirm row counts
INSERT INTO cleaning_log (step, metric, before_count, after_count)
SELECT '9. Product-name conflicts', 'Product IDs mapped to more than one name -> one canonical name kept (most frequent) in products',
       (SELECT COUNT(*) FROM (SELECT product_id FROM superstore_clean GROUP BY product_id HAVING COUNT(DISTINCT product_name) > 1) c),
       (SELECT COUNT(*) FROM (SELECT product_id FROM products GROUP BY product_id HAVING COUNT(*) > 1) x);

SELECT 'customers' AS tbl, COUNT(*) AS n FROM customers UNION ALL SELECT 'products', COUNT(*) FROM products
UNION ALL SELECT 'orders', COUNT(*) FROM orders UNION ALL SELECT 'order_items', COUNT(*) FROM order_items;

-- JOIN queries -----------------------------------------------------------------
-- J1: INNER JOIN (2 tables): top 10 customers by number of orders
SELECT c.customer_id, c.customer_name, c.segment, COUNT(o.order_id) AS orders_placed
FROM customers c
INNER JOIN orders o ON o.customer_id = c.customer_id
GROUP BY c.customer_id, c.customer_name, c.segment
ORDER BY orders_placed DESC, c.customer_id
LIMIT 10;

-- J2: LEFT JOIN: referential-integrity check for unmatched records
SELECT 'customers with no orders' AS check_name, COUNT(*) AS unmatched_rows
FROM customers c
LEFT JOIN orders o ON o.customer_id = c.customer_id
WHERE o.order_id IS NULL
UNION ALL
SELECT 'products never sold', COUNT(*)
FROM products p
LEFT JOIN order_items oi ON oi.product_id = p.product_id
WHERE oi.row_id IS NULL;

-- J3: LEFT JOIN: customers who have never bought a Copier, by segment (cross-sell targets)
SELECT c.segment, COUNT(*) AS customers_never_bought_copiers
FROM customers c
LEFT JOIN (SELECT DISTINCT o.customer_id
           FROM orders o
           JOIN order_items oi ON oi.order_id = o.order_id
           JOIN products p ON p.product_id = oi.product_id
           WHERE p.sub_category = 'Copiers') buyers
       ON buyers.customer_id = c.customer_id
WHERE buyers.customer_id IS NULL
GROUP BY c.segment
ORDER BY customers_never_bought_copiers DESC;

-- J4: 3-table JOIN + GROUP BY: sales and profit by region and category
SELECT o.region, p.category,
       COUNT(DISTINCT o.order_id) AS orders,
       ROUND(SUM(oi.sales), 2)  AS total_sales,
       ROUND(SUM(oi.profit), 2) AS total_profit
FROM orders o
JOIN order_items oi ON oi.order_id = o.order_id
JOIN products p     ON p.product_id = oi.product_id
GROUP BY o.region, p.category
ORDER BY o.region, total_sales DESC;

USE project_superstore;

DROP FUNCTION IF EXISTS fn_profit_margin;
DROP FUNCTION IF EXISTS fn_discount_band;
DROP FUNCTION IF EXISTS fn_ship_days;
DROP FUNCTION IF EXISTS fn_delivery_speed;

DELIMITER $$

-- UDF 1: profit margin % = profit / sales * 100 (NULL-safe, avoids divide-by-zero)
CREATE FUNCTION fn_profit_margin(p_profit DECIMAL(14,4), p_sales DECIMAL(14,4))
RETURNS DECIMAL(8,2) DETERMINISTIC NO SQL
BEGIN
    IF p_sales IS NULL OR p_sales = 0 THEN
        RETURN NULL;
    END IF;
    RETURN ROUND(p_profit / p_sales * 100, 2);
END$$

-- UDF 2: bucket a discount into a band
CREATE FUNCTION fn_discount_band(p_discount DECIMAL(4,2))
RETURNS VARCHAR(20) DETERMINISTIC NO SQL
BEGIN
    RETURN CASE
        WHEN p_discount = 0    THEN 'No Discount'
        WHEN p_discount <= 0.20 THEN 'Low (1-20%)'
        WHEN p_discount <= 0.40 THEN 'Medium (21-40%)'
        ELSE 'High (>40%)'
    END;
END$$

-- UDF 3: days between order and shipping
CREATE FUNCTION fn_ship_days(p_order_date DATE, p_ship_date DATE)
RETURNS INT DETERMINISTIC NO SQL
BEGIN
    RETURN DATEDIFF(p_ship_date, p_order_date);
END$$

-- UDF 4: classify delivery speed from days
CREATE FUNCTION fn_delivery_speed(p_days INT)
RETURNS VARCHAR(10) DETERMINISTIC NO SQL
BEGIN
    RETURN CASE
        WHEN p_days IS NULL THEN NULL
        WHEN p_days <= 2 THEN 'Fast'
        WHEN p_days <= 5 THEN 'Normal'
        ELSE 'Slow'
    END;
END$$

DELIMITER ;

-- Test each UDF on a few rows before using it broadly -------------------------------
SELECT sales, profit, fn_profit_margin(profit, sales) AS margin_pct FROM order_items ORDER BY row_id LIMIT 10;
SELECT DISTINCT discount, fn_discount_band(discount) AS band FROM order_items ORDER BY discount LIMIT 12;
SELECT order_id, order_date, ship_date, fn_ship_days(order_date, ship_date) AS days,
       fn_delivery_speed(fn_ship_days(order_date, ship_date)) AS speed
FROM orders ORDER BY order_id LIMIT 10;

USE project_superstore;

DROP PROCEDURE IF EXISTS sp_orders_by_month;
DROP PROCEDURE IF EXISTS sp_top_customers;
DROP PROCEDURE IF EXISTS sp_refresh_region_summary;
DROP TABLE IF EXISTS region_summary;

CREATE TABLE region_summary (
    region VARCHAR(20), sub_category VARCHAR(50),
    orders INT, sales DECIMAL(12,2), profit DECIMAL(12,2), margin_pct DECIMAL(8,2),
    PRIMARY KEY (region, sub_category));
    
DELIMITER $$

-- SP 1: all orders of a given year + month (parameters: p_year, p_month)
CREATE PROCEDURE sp_orders_by_month(IN p_year INT, IN p_month INT)
BEGIN
    SELECT o.order_id, o.order_date, c.customer_name,
           ROUND(SUM(oi.sales), 2)  AS order_sales,
           ROUND(SUM(oi.profit), 2) AS order_profit,
           fn_profit_margin(SUM(oi.profit), SUM(oi.sales)) AS margin_pct
    FROM orders o
    JOIN customers c    ON c.customer_id = o.customer_id
    JOIN order_items oi ON oi.order_id   = o.order_id
    WHERE YEAR(o.order_date) = p_year AND MONTH(o.order_date) = p_month
    GROUP BY o.order_id, o.order_date, c.customer_name
    ORDER BY order_sales DESC, o.order_id;
END$$

-- SP 2: top N customers by sales inside a region (parameters: p_region, p_limit)
CREATE PROCEDURE sp_top_customers(IN p_region VARCHAR(20), IN p_limit INT)
BEGIN
    SELECT c.customer_name, c.segment,
           COUNT(DISTINCT o.order_id) AS orders,
           ROUND(SUM(oi.sales), 2)  AS total_sales,
           ROUND(SUM(oi.profit), 2) AS total_profit
    FROM customers c
    JOIN orders o       ON o.customer_id = c.customer_id
    JOIN order_items oi ON oi.order_id   = o.order_id
    WHERE o.region = p_region
    GROUP BY c.customer_id, c.customer_name, c.segment
    ORDER BY total_sales DESC, c.customer_id
    LIMIT p_limit;
END$$

-- SP 3 (multi-step): validate the region, rebuild its rows in region_summary,
-- compute margin with the UDF, then return the summary.
CREATE PROCEDURE sp_refresh_region_summary(IN p_region VARCHAR(20))
BEGIN
    IF NOT EXISTS (SELECT 1 FROM orders WHERE region = p_region) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Unknown region. Use Central, East, South or West.';
    END IF;

    START TRANSACTION;
    -- step 1: clear the old rows for this region
    DELETE FROM region_summary WHERE region = p_region;
    -- step 2: re-aggregate from the base tables
    INSERT INTO region_summary (region, sub_category, orders, sales, profit)
    SELECT o.region, p.sub_category, COUNT(DISTINCT o.order_id), ROUND(SUM(oi.sales), 2), ROUND(SUM(oi.profit), 2)
    FROM orders o
    JOIN order_items oi ON oi.order_id = o.order_id
    JOIN products p     ON p.product_id = oi.product_id
    WHERE o.region = p_region
    GROUP BY o.region, p.sub_category;
    -- step 3: derive margin with the UDF
    UPDATE region_summary SET margin_pct = fn_profit_margin(profit, sales) WHERE region = p_region;
    COMMIT;
    -- step 4: return the summary
    SELECT region, sub_category, orders, sales, profit, margin_pct
    FROM region_summary WHERE region = p_region ORDER BY profit DESC;
END$$

DELIMITER ;

-- Call every procedure with two different parameter sets -------------------------------
CALL sp_orders_by_month(2017, 11);
CALL sp_orders_by_month(2014, 3);
CALL sp_top_customers('West', 5);
CALL sp_top_customers('South', 3);
CALL sp_refresh_region_summary('East');
CALL sp_refresh_region_summary('Central');
-- Error handling demo (expected: error 1644 'Unknown region'):
-- CALL sp_refresh_region_summary('Mars');

USE project_superstore;

-- Q1: Which sub-categories earn the most, and how do they rank inside their category?
SELECT p.category, p.sub_category,
       ROUND(SUM(oi.sales), 2)  AS total_sales,
       ROUND(SUM(oi.profit), 2) AS total_profit,
       fn_profit_margin(SUM(oi.profit), SUM(oi.sales)) AS margin_pct,
       RANK() OVER (PARTITION BY p.category ORDER BY SUM(oi.profit) DESC) AS profit_rank_in_category
FROM order_items oi
JOIN products p ON p.product_id = oi.product_id
GROUP BY p.category, p.sub_category
ORDER BY p.category, profit_rank_in_category;

-- Q2: Which sub-categories lose money overall, and how heavily are they discounted?
SELECT p.sub_category,
       ROUND(SUM(oi.sales), 2)  AS total_sales,
       ROUND(SUM(oi.profit), 2) AS total_profit,
       ROUND(AVG(oi.discount) * 100, 1) AS avg_discount_pct
FROM order_items oi
JOIN products p ON p.product_id = oi.product_id
GROUP BY p.sub_category
HAVING SUM(oi.profit) < 0
ORDER BY total_profit;

-- Q3: How does the discount level affect profitability?
SELECT fn_discount_band(oi.discount) AS discount_band,
       COUNT(*) AS line_items,
       ROUND(SUM(oi.sales), 2)  AS total_sales,
       ROUND(SUM(oi.profit), 2) AS total_profit,
       fn_profit_margin(SUM(oi.profit), SUM(oi.sales)) AS margin_pct
FROM order_items oi
GROUP BY discount_band
ORDER BY MIN(oi.discount);

-- Q4: Who are the top 10 customers by sales and what share of revenue do they hold?
WITH cust AS (
    SELECT c.customer_id, c.customer_name, c.segment,
           SUM(oi.sales) AS total_sales, SUM(oi.profit) AS total_profit
    FROM customers c
    JOIN orders o       ON o.customer_id = c.customer_id
    JOIN order_items oi ON oi.order_id   = o.order_id
    GROUP BY c.customer_id, c.customer_name, c.segment)
SELECT RANK() OVER (ORDER BY total_sales DESC) AS sales_rank,
       customer_name, segment,
       ROUND(total_sales, 2)  AS total_sales,
       ROUND(total_profit, 2) AS total_profit,
       ROUND(100 * total_sales / SUM(total_sales) OVER (), 2) AS pct_of_all_sales
FROM cust
ORDER BY sales_rank
LIMIT 10;

-- Q5: How have sales and profit grown year over year?
WITH yearly AS (
    SELECT YEAR(o.order_date) AS yr, SUM(oi.sales) AS sales, SUM(oi.profit) AS profit
    FROM orders o
    JOIN order_items oi ON oi.order_id = o.order_id
    GROUP BY YEAR(o.order_date)
)
SELECT yr AS order_year,
       ROUND(sales, 2)  AS total_sales,
       ROUND(profit, 2) AS total_profit,
       ROUND(100 * (sales - LAG(sales) OVER (ORDER BY yr)) / LAG(sales) OVER (ORDER BY yr), 2) AS yoy_sales_growth_pct
FROM yearly
ORDER BY yr;

-- Q6: How fast does each ship mode actually deliver?
SELECT t.ship_mode,
       fn_delivery_speed(t.days) AS speed_class,
       COUNT(*) AS orders,
       ROUND(AVG(t.days), 2) AS avg_days
FROM (SELECT o.ship_mode, fn_ship_days(o.order_date, o.ship_date) AS days FROM orders o) t
GROUP BY t.ship_mode, fn_delivery_speed(t.days)
ORDER BY t.ship_mode, avg_days;

-- Q7: What are the 3 most profitable products in each category?
WITH ranked AS (
    SELECT p.category, p.product_name,
           SUM(oi.sales)  AS sales,
           SUM(oi.profit) AS profit,
           ROW_NUMBER() OVER (PARTITION BY p.category ORDER BY SUM(oi.profit) DESC) AS rn
    FROM order_items oi
    JOIN products p ON p.product_id = oi.product_id
    GROUP BY p.category, p.product_id, p.product_name
)
SELECT category, rn AS rank_in_category, product_name,
       ROUND(sales, 2) AS total_sales, ROUND(profit, 2) AS total_profit
FROM ranked
WHERE rn <= 3
ORDER BY category, rn;

