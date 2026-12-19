CREATE DATABASE IF NOT EXISTS lab_naive;
USE lab_naive;

CREATE TABLE IF NOT EXISTS products (
    product_id INT AUTO_INCREMENT PRIMARY KEY,
    sku        VARCHAR(32)   NOT NULL,
    name       VARCHAR(100)  NOT NULL,
    unit_price DECIMAL(18,2) NOT NULL,
    stock_qty  INT           NOT NULL
) ENGINE = InnoDB;

CREATE TABLE IF NOT EXISTS invoices (
    invoice_id     INT AUTO_INCREMENT PRIMARY KEY,
    invoice_number INT           NOT NULL,
    invoice_date   DATETIME(3)   NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    total          DECIMAL(18,2) NOT NULL
) ENGINE = InnoDB;

CREATE TABLE IF NOT EXISTS invoice_lines (
    line_id    INT AUTO_INCREMENT PRIMARY KEY,
    invoice_id INT           NOT NULL,
    product_id INT           NOT NULL,
    quantity   INT           NOT NULL,
    unit_price DECIMAL(18,2) NOT NULL,
    FOREIGN KEY (invoice_id) REFERENCES invoices (invoice_id),
    FOREIGN KEY (product_id) REFERENCES products (product_id)
) ENGINE = InnoDB;

INSERT INTO products (sku, name, unit_price, stock_qty)
WITH RECURSIVE n AS (
    SELECT 1 AS i
    UNION ALL
    SELECT i + 1 FROM n WHERE i < 50
)
SELECT CONCAT('SKU-', LPAD(i, 3, '0')), CONCAT('Product ', i), 5 + i, 1000000
FROM n
WHERE NOT EXISTS (SELECT 1 FROM products);

DROP PROCEDURE IF EXISTS usp_create_invoice;

DELIMITER //
CREATE PROCEDURE usp_create_invoice(IN p_product_id INT, IN p_quantity INT)
BEGIN
    DECLARE v_number     INT;
    DECLARE v_stock      INT;
    DECLARE v_price      DECIMAL(18,2);
    DECLARE v_invoice_id INT;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;

    -- plain SELECTs are consistent (snapshot) reads in InnoDB: no locks, possibly stale
    SELECT IFNULL(MAX(invoice_number), 0) + 1 INTO v_number FROM invoices;

    SELECT stock_qty, unit_price INTO v_stock, v_price
    FROM products
    WHERE product_id = p_product_id;

    IF v_stock < p_quantity THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Insufficient stock';
    END IF;

    UPDATE products SET stock_qty = v_stock - p_quantity WHERE product_id = p_product_id;

    INSERT INTO invoices (invoice_number, total) VALUES (v_number, v_price * p_quantity);
    SET v_invoice_id = LAST_INSERT_ID();

    INSERT INTO invoice_lines (invoice_id, product_id, quantity, unit_price)
    VALUES (v_invoice_id, p_product_id, p_quantity, v_price);

    COMMIT;
END //
DELIMITER ;
