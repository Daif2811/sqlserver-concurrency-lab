IF SCHEMA_ID(N'fixed') IS NULL
    EXEC(N'CREATE SCHEMA fixed');
GO

IF OBJECT_ID(N'fixed.Products', N'U') IS NULL
    CREATE TABLE fixed.Products
    (
        ProductId       int IDENTITY(1,1) NOT NULL CONSTRAINT PK_fixed_Products PRIMARY KEY,
        Sku             nvarchar(32)  NOT NULL,
        Name            nvarchar(100) NOT NULL,
        UnitPrice       decimal(18,2) NOT NULL,
        InitialStockQty int           NOT NULL,
        StockQty        int           NOT NULL
    );
GO

IF OBJECT_ID(N'fixed.NumberSequence', N'U') IS NULL
    CREATE TABLE fixed.NumberSequence
    (
        SequenceName nvarchar(50) NOT NULL CONSTRAINT PK_fixed_NumberSequence PRIMARY KEY,
        LastValue    int          NOT NULL
    );
GO

IF OBJECT_ID(N'fixed.Invoices', N'U') IS NULL
    CREATE TABLE fixed.Invoices
    (
        InvoiceId     int IDENTITY(1,1) NOT NULL CONSTRAINT PK_fixed_Invoices PRIMARY KEY,
        InvoiceNumber int           NOT NULL,
        InvoiceDate   datetime2(3)  NOT NULL CONSTRAINT DF_fixed_Invoices_InvoiceDate DEFAULT SYSUTCDATETIME(),
        Total         decimal(18,2) NOT NULL
    );
GO

IF OBJECT_ID(N'fixed.InvoiceLines', N'U') IS NULL
    CREATE TABLE fixed.InvoiceLines
    (
        LineId    int IDENTITY(1,1) NOT NULL CONSTRAINT PK_fixed_InvoiceLines PRIMARY KEY,
        InvoiceId int NOT NULL CONSTRAINT FK_fixed_InvoiceLines_Invoices FOREIGN KEY REFERENCES fixed.Invoices (InvoiceId),
        ProductId int NOT NULL CONSTRAINT FK_fixed_InvoiceLines_Products FOREIGN KEY REFERENCES fixed.Products (ProductId),
        Quantity  int NOT NULL,
        UnitPrice decimal(18,2) NOT NULL
    );
GO

IF NOT EXISTS (SELECT 1 FROM fixed.Products)
    INSERT fixed.Products (Sku, Name, UnitPrice, InitialStockQty, StockQty)
    SELECT CONCAT(N'SKU-', RIGHT(CONCAT(N'000', n), 3)), CONCAT(N'Product ', n), 5 + n, 1000000, 1000000
    FROM (SELECT TOP (50) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS n FROM sys.all_objects) AS t;
GO

IF NOT EXISTS (SELECT 1 FROM fixed.NumberSequence WHERE SequenceName = N'Invoice')
    INSERT fixed.NumberSequence (SequenceName, LastValue) VALUES (N'Invoice', 0);
GO
