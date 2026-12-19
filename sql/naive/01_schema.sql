IF SCHEMA_ID(N'naive') IS NULL
    EXEC(N'CREATE SCHEMA naive');
GO

IF OBJECT_ID(N'naive.Products', N'U') IS NULL
    CREATE TABLE naive.Products
    (
        ProductId       int IDENTITY(1,1) NOT NULL CONSTRAINT PK_naive_Products PRIMARY KEY,
        Sku             nvarchar(32)  NOT NULL,
        Name            nvarchar(100) NOT NULL,
        UnitPrice       decimal(18,2) NOT NULL,
        InitialStockQty int           NOT NULL,
        StockQty        int           NOT NULL
    );
GO

IF OBJECT_ID(N'naive.Invoices', N'U') IS NULL
    CREATE TABLE naive.Invoices
    (
        InvoiceId     int IDENTITY(1,1) NOT NULL CONSTRAINT PK_naive_Invoices PRIMARY KEY,
        InvoiceNumber int           NOT NULL,
        InvoiceDate   datetime2(3)  NOT NULL CONSTRAINT DF_naive_Invoices_InvoiceDate DEFAULT SYSUTCDATETIME(),
        Total         decimal(18,2) NOT NULL
    );
GO

IF OBJECT_ID(N'naive.InvoiceLines', N'U') IS NULL
    CREATE TABLE naive.InvoiceLines
    (
        LineId    int IDENTITY(1,1) NOT NULL CONSTRAINT PK_naive_InvoiceLines PRIMARY KEY,
        InvoiceId int NOT NULL CONSTRAINT FK_naive_InvoiceLines_Invoices FOREIGN KEY REFERENCES naive.Invoices (InvoiceId),
        ProductId int NOT NULL CONSTRAINT FK_naive_InvoiceLines_Products FOREIGN KEY REFERENCES naive.Products (ProductId),
        Quantity  int NOT NULL,
        UnitPrice decimal(18,2) NOT NULL
    );
GO

IF NOT EXISTS (SELECT 1 FROM naive.Products)
    INSERT naive.Products (Sku, Name, UnitPrice, InitialStockQty, StockQty)
    SELECT CONCAT(N'SKU-', RIGHT(CONCAT(N'000', n), 3)), CONCAT(N'Product ', n), 5 + n, 1000000, 1000000
    FROM (SELECT TOP (50) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS n FROM sys.all_objects) AS t;
GO
