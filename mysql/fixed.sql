CREATE DATABASE IF NOT EXISTS lab_fixed;
USE lab_fixed;

CREATE TABLE IF NOT EXISTS products (
    product_id INT AUTO_INCREMENT PRIMARY KEY,
    sku        VARCHAR(32)   NOT NULL,
    name       VARCHAR(100)  NOT NULL,
    unit_price DECIMAL(18,2) NOT NULL,
    stock_qty  INT           NOT NULL
) ENGINE = InnoDB;

CREATE TABLE IF NOT EXISTS number_sequence (
    sequence_name VARCHAR(50) PRIMARY KEY,
    last_number   INT         NOT NULL
) ENGINE = InnoDB;

CREATE TABLE IF NOT EXISTS invoices (
    invoice_id     INT AUTO_INCREMENT PRIMARY KEY,
    invoice_number INT           NOT NULL,
    invoice_date   DATETIME(3)   NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    total          DECIMAL(18,2) NOT NULL,
    UNIQUE KEY ux_invoices_number (invoice_number)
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

INSERT INTO number_sequence (sequence_name, last_number)
SELECT 'invoice', 0 FROM DUAL
WHERE NOT EXISTS (SELECT 1 FROM number_sequence WHERE sequence_name = 'invoice');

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

    -- FOR UPDATE is the InnoDB counterpart of UPDLOCK: read the current row and lock it
    SELECT stock_qty, unit_price INTO v_stock, v_price
    FROM products
    WHERE product_id = p_product_id
    FOR UPDATE;

    IF v_stock < p_quantity THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Insufficient stock';
    END IF;

    UPDATE products SET stock_qty = stock_qty - p_quantity WHERE product_id = p_product_id;

    -- keep the hot sequence row for the end of the transaction
    SELECT last_number + 1 INTO v_number
    FROM number_sequence
    WHERE sequence_name = 'invoice'
    FOR UPDATE;

    UPDATE number_sequence SET last_number = v_number WHERE sequence_name = 'invoice';

    INSERT INTO invoices (invoice_number, total) VALUES (v_number, v_price * p_quantity);
    SET v_invoice_id = LAST_INSERT_ID();

    INSERT INTO invoice_lines (invoice_id, product_id, quantity, unit_price)
    VALUES (v_invoice_id, p_product_id, p_quantity, v_price);

    COMMIT;
END //
DELIMITER ;
