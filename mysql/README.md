# MySQL / InnoDB variant (optional)

A small port of the same idea, for comparing how locking differs. It is not wired into the
LoadTester and not part of CI: no automated results are published for it. Treat it as a
worked example you can run by hand.

## Run it

```bash
docker run --name lab-mysql -e MYSQL_ROOT_PASSWORD=change_me -p 3306:3306 -d mysql:8.4
mysql -h 127.0.0.1 -u root -p < mysql/naive.sql
mysql -h 127.0.0.1 -u root -p < mysql/fixed.sql

mysqlslap -h 127.0.0.1 -u root -p --concurrency=50 --number-of-queries=2000 \
  --query="CALL lab_naive.usp_create_invoice(1, 1)"
```

Then check the damage:

```sql
SELECT COUNT(*) - COUNT(DISTINCT invoice_number) AS duplicate_numbers FROM lab_naive.invoices;
SELECT 1000000 - stock_qty AS stock_taken, (SELECT SUM(quantity) FROM lab_naive.invoice_lines) AS units_sold
FROM lab_naive.products WHERE product_id = 1;
```

Repeat with `lab_fixed`. Differences from the SQL Server version: one product per invoice
(no table-valued parameters in MySQL), so the multi-row deadlock scenario is not reproduced here.

## How locking differs from SQL Server

| Topic | SQL Server | MySQL InnoDB |
|---|---|---|
| Default isolation | READ COMMITTED (locking, unless RCSI is on) | REPEATABLE READ |
| Plain `SELECT` | Takes short shared locks, can block behind writers | Consistent read from a snapshot, never blocks |
| Read then lock | `WITH (UPDLOCK)` | `SELECT ... FOR UPDATE` |
| Protect a missing row / range | `HOLDLOCK` (key-range locks) | Next-key and gap locks, taken automatically by locking reads at REPEATABLE READ |
| Named application lock | `sp_getapplock`, can be transaction-scoped | `GET_LOCK()`, session-scoped: it is not released on COMMIT, you must call `RELEASE_LOCK()` |
| Deadlock error | 1205 | 1213 (victim is rolled back immediately) |
| Table input to procedures | Table-valued parameters | None: use JSON, a temp table or several calls |
| Foreign key index | Not created for you | Created automatically |

Things worth knowing:

- **Naive duplicates still happen.** `MAX(invoice_number) + 1` is a snapshot read, so two
  transactions see the same maximum. The stock update also writes an absolute value computed
  from a snapshot that may be older than the transaction itself, so updates get lost.
- **Gap locks bite when you lock a range that has no rows.** `SELECT ... FOR UPDATE` on a
  missing key takes a gap lock. Two sessions can both hold it, then both try to insert into
  it, and one dies with 1213. That is why the fixed version locks a row that always exists
  (the `number_sequence` row) instead of locking `MAX()`.
- **READ COMMITTED switches most gap locking off** in InnoDB. Some teams run it for exactly that
  reason; the trade-off is non-repeatable reads inside a transaction.
