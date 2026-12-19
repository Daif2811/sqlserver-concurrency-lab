-- PRIMARY KEY on ProductId so the fixed procedure always walks the lines in key order
IF TYPE_ID(N'dbo.InvoiceLineList') IS NULL
    CREATE TYPE dbo.InvoiceLineList AS TABLE
    (
        Seq       int NOT NULL,
        ProductId int NOT NULL PRIMARY KEY,
        Quantity  int NOT NULL CHECK (Quantity > 0)
    );
GO
