CREATE OR ALTER PROCEDURE naive.usp_CreateInvoice
    @Lines dbo.InvoiceLineList READONLY
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRANSACTION;

    -- next number: read the max now, insert much later
    DECLARE @InvoiceNumber int = (SELECT ISNULL(MAX(InvoiceNumber), 0) + 1 FROM naive.Invoices);

    DECLARE @Total decimal(18,2) = 0,
            @LineCount int = (SELECT COUNT(*) FROM @Lines),
            @Seq int = 1,
            @ProductId int,
            @Quantity int,
            @Stock int,
            @Price decimal(18,2);

    -- lines are processed in the order the caller sent them
    WHILE @Seq <= @LineCount
    BEGIN
        SELECT @ProductId = ProductId, @Quantity = Quantity
        FROM @Lines
        WHERE Seq = @Seq;

        SELECT @Stock = StockQty, @Price = UnitPrice
        FROM naive.Products
        WHERE ProductId = @ProductId;

        IF @Stock < @Quantity
            THROW 50001, N'Insufficient stock.', 1;

        UPDATE naive.Products
        SET StockQty = @Stock - @Quantity
        WHERE ProductId = @ProductId;

        SET @Total += @Quantity * @Price;
        SET @Seq += 1;
    END;

    INSERT naive.Invoices (InvoiceNumber, Total)
    VALUES (@InvoiceNumber, @Total);

    DECLARE @InvoiceId int = SCOPE_IDENTITY();

    INSERT naive.InvoiceLines (InvoiceId, ProductId, Quantity, UnitPrice)
    SELECT @InvoiceId, l.ProductId, l.Quantity, p.UnitPrice
    FROM @Lines AS l
    JOIN naive.Products AS p ON p.ProductId = l.ProductId;

    COMMIT TRANSACTION;
END;
GO

CREATE OR ALTER PROCEDURE naive.usp_Reset
AS
BEGIN
    SET NOCOUNT ON;

    DELETE FROM naive.InvoiceLines;
    DELETE FROM naive.Invoices;
    UPDATE naive.Products SET StockQty = InitialStockQty;
END;
GO

CREATE OR ALTER PROCEDURE naive.usp_Verify
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        InvoiceCount     = (SELECT COUNT(*) FROM naive.Invoices),
        DuplicateNumbers = (SELECT COUNT(*) - COUNT(DISTINCT InvoiceNumber) FROM naive.Invoices),
        LostStockUnits   = CAST(
            (SELECT ISNULL(SUM(Quantity), 0) FROM naive.InvoiceLines)
            - ((SELECT SUM(InitialStockQty) FROM naive.Products) - (SELECT SUM(StockQty) FROM naive.Products))
            AS int);
END;
GO
