-- backstop: a duplicate number becomes an error instead of silent bad data
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'UX_Invoices_InvoiceNumber' AND object_id = OBJECT_ID(N'fixed.Invoices'))
    CREATE UNIQUE INDEX UX_Invoices_InvoiceNumber ON fixed.Invoices (InvoiceNumber);
GO

-- SQL Server does not index foreign key columns for you (InnoDB does)
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_InvoiceLines_InvoiceId' AND object_id = OBJECT_ID(N'fixed.InvoiceLines'))
    CREATE INDEX IX_InvoiceLines_InvoiceId ON fixed.InvoiceLines (InvoiceId);
GO
