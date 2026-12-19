CREATE OR ALTER PROCEDURE fixed.usp_CreateInvoice
    @Lines dbo.InvoiceLineList READONLY
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @LineCount int = (SELECT COUNT(*) FROM @Lines),
            @Total decimal(18,2),
            @InvoiceNumber int,
            @InvoiceId int,
            @LockResult int;

    -- no locks needed for this, so it stays outside the transaction (prices are static in this lab)
    SELECT @Total = SUM(l.Quantity * p.UnitPrice)
    FROM @Lines AS l
    JOIN fixed.Products AS p ON p.ProductId = l.ProductId;

    BEGIN TRANSACTION;

    -- stock: one atomic statement, rows locked in ProductId order (the TVP has a PK on it)
    UPDATE p
    SET p.StockQty = p.StockQty - l.Quantity
    FROM @Lines AS l
    JOIN fixed.Products AS p WITH (UPDLOCK) ON p.ProductId = l.ProductId
    WHERE p.StockQty >= l.Quantity;

    IF @@ROWCOUNT <> @LineCount
        THROW 50001, N'Insufficient stock.', 1;

    -- the serialised part starts here, as late as possible
    EXEC @LockResult = sp_getapplock
        @Resource    = N'InvoiceNumber',
        @LockMode    = N'Exclusive',
        @LockOwner   = N'Transaction',
        @LockTimeout = 5000;

    IF @LockResult < 0
        THROW 50002, N'Could not get the invoice number lock.', 1;

    SELECT @InvoiceNumber = LastValue + 1
    FROM fixed.NumberSequence WITH (UPDLOCK, HOLDLOCK)
    WHERE SequenceName = N'Invoice';

    UPDATE fixed.NumberSequence
    SET LastValue = @InvoiceNumber
    WHERE SequenceName = N'Invoice';

    INSERT fixed.Invoices (InvoiceNumber, Total)
    VALUES (@InvoiceNumber, @Total);

    SET @InvoiceId = SCOPE_IDENTITY();

    INSERT fixed.InvoiceLines (InvoiceId, ProductId, Quantity, UnitPrice)
    SELECT @InvoiceId, l.ProductId, l.Quantity, p.UnitPrice
    FROM @Lines AS l
    JOIN fixed.Products AS p ON p.ProductId = l.ProductId;

    COMMIT TRANSACTION;
END;
GO

CREATE OR ALTER PROCEDURE fixed.usp_Reset
AS
BEGIN
    SET NOCOUNT ON;

    DELETE FROM fixed.InvoiceLines;
    DELETE FROM fixed.Invoices;
    UPDATE fixed.Products SET StockQty = InitialStockQty;
    UPDATE fixed.NumberSequence SET LastValue = 0;
END;
GO

CREATE OR ALTER PROCEDURE fixed.usp_Verify
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        InvoiceCount     = (SELECT COUNT(*) FROM fixed.Invoices),
        DuplicateNumbers = (SELECT COUNT(*) - COUNT(DISTINCT InvoiceNumber) FROM fixed.Invoices),
        LostStockUnits   = CAST(
            (SELECT ISNULL(SUM(Quantity), 0) FROM fixed.InvoiceLines)
            - ((SELECT SUM(InitialStockQty) FROM fixed.Products) - (SELECT SUM(StockQty) FROM fixed.Products))
            AS int);
END;
GO
