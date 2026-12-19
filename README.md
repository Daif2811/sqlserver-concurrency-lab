# sqlserver-concurrency-lab

A small lab that shows how "create an invoice" breaks when many users do it at the same time,
and how to fix it. Everything here is written from scratch on a generic schema
(`Products`, `Invoices`, `InvoiceLines`, `NumberSequence`). A load tester hits two versions of
the same stored procedure, a naive one and a fixed one, and reports failures, deadlocks,
latency, throughput and data integrity.

## The problem

Creating an invoice looks harmless: get the next number, take the stock, insert the header
and the lines. Under concurrency the naive version goes wrong in three different ways.

| Symptom | Cause in the naive procedure |
|---|---|
| Two invoices with the same number | `MAX(InvoiceNumber) + 1` is a read, and nothing stops two sessions reading the same maximum |
| Stock does not add up (lost updates) | The stock is read into a variable and written back later, with no lock held in between |
| Deadlocks (error 1205) | Rows are locked in whatever order the caller sent them, and the transaction stays open for the whole procedure |

## Architecture

```mermaid
flowchart LR
    subgraph Host
        LT["LoadTester (.NET 10)<br/>N users, one SqlConnection each"]
        OUT[("Markdown table + CSV")]
    end
    subgraph Docker
        SEED["seed job"]
        subgraph SQL["SQL Server 2022"]
            N["schema naive<br/>usp_CreateInvoice"]
            F["schema fixed<br/>usp_CreateInvoice"]
        end
    end
    SEED -->|"creates database, schemas, data"| SQL
    LT -->|"usp_Reset / usp_CreateInvoice / usp_Verify"| N
    LT -->|"usp_Reset / usp_CreateInvoice / usp_Verify"| F
    LT --> OUT
```

Each step of the ramp does the same thing: reset the data, open one connection per simulated
user, release them all at once, let each user create a fixed number of invoices, then run
`usp_Verify` to check the data that was left behind.

```
.
├── docker/seed.sh
├── docker-compose.yml
├── .env.example
├── sql/
│   ├── 00_database.sql
│   ├── 01_types.sql          table-valued parameter type for invoice lines
│   ├── naive/                tables, usp_CreateInvoice, usp_Reset, usp_Verify
│   └── fixed/                same, plus indexes and the fixes
├── src/LoadTester/           .NET 10 console app
├── mysql/                    optional InnoDB variant, see mysql/README.md
└── .github/workflows/ci.yml  build + smoke test
```

## Run it

You need Docker and the .NET 10 SDK.

```bash
cp .env.example .env                 # then change the password
docker compose up -d --wait sqlserver
docker compose run --rm seed

set -a; source .env; set +a          # PowerShell: $env:MSSQL_SA_PASSWORD = "..."
dotnet run --project src/LoadTester -- --variant both --ramp 10,50,100,200,350 --iterations 20
```

The tester prints a Markdown table (paste it straight into the results section below) and
writes a CSV under `results/`.

| Option | Default | Meaning |
|---|---|---|
| `--variant` | `both` | `naive`, `fixed` or `both` |
| `--ramp` | `10,50,100,200,350` | Concurrent users per step |
| `--iterations` | `20` | Invoices created by each user in a step |
| `--lines` | `2` | Lines per invoice |
| `--products` | `20` | Size of the hot product set (max 50). Smaller means more contention |
| `--isolation` | `readcommitted` | `readuncommitted`, `readcommitted`, `repeatableread`, `serializable`, `snapshot` |
| `--csv` | `results/run-<timestamp>.csv` | CSV path |
| `--strict` | off | Exit code 1 if the fixed variant shows any failure or integrity problem |
| `--conn` | env | Connection string. Falls back to `LAB_CONNECTION`, then to `MSSQL_SA_PASSWORD` |

Columns in the output:

- **Invoices OK / Failed**: calls that returned versus calls that threw. Failed is split into deadlocks (1205), timeouts (client timeout or the lock timeout of the fixed procedure) and other errors.
- **Duplicate numbers**: invoices that share a number with another invoice.
- **Lost stock units**: units sold according to `InvoiceLines`, minus units actually taken from stock. Anything other than 0 means updates were lost.
- **p50 / p95**: latency of successful calls only, in milliseconds.
- **Invoices/s**: successful invoices divided by the wall-clock time of the step.

## What each fix does and why

The fixed procedure is `sql/fixed/03_procs.sql`. Read it next to `sql/naive/02_procs.sql`.

1. **Numbers come from `NumberSequence`, not `MAX() + 1`.** The next value is read from one row
   that always exists, instead of being derived from data other sessions are changing. The
   read uses `UPDLOCK, HOLDLOCK`: `UPDLOCK` takes the lock at read time so two sessions cannot
   both read the same value and then both write it; `HOLDLOCK` keeps the range locked until the
   end of the transaction.
2. **`sp_getapplock` guards the critical section.** The lock is owned by the transaction, so it
   is released on commit or rollback with no cleanup code. It has a timeout (5 s here), so a
   stuck session produces an error instead of an infinite queue, and it takes part in deadlock
   detection like any other lock. It is taken only after the stock work, as late as possible.
3. **A unique index on `InvoiceNumber` is the backstop.** If any code path ever skips the
   locking, the database rejects the duplicate (error 2601) instead of storing it.
4. **Stock is one atomic `UPDATE ... WHERE StockQty >= @Quantity`.** There is no gap between
   "read the stock" and "write the stock", so no lost update. The rows-affected check tells us
   whether every line had enough stock.
5. **Consistent lock order.** The line list is a table-valued parameter with a primary key on
   `ProductId`, so the update walks the products in key order. Two transactions that want
   products 3 and 7 both lock 3 first, so they queue instead of deadlocking.
   (Plan shape is what makes this true in practice; SQL does not formally promise it.)
6. **A short transaction.** The total is computed before `BEGIN TRANSACTION`. The hot locks
   (products, then the sequence) are taken late and held briefly. `SET XACT_ABORT ON` makes
   any error roll the whole transaction back instead of leaving it open. The naive procedure
   sets it too: it is table stakes, not one of the fixes.
7. **Index on `InvoiceLines(InvoiceId)`.** SQL Server does not index foreign key columns
   automatically. Without it, loading the lines of an invoice, or deleting an invoice, scans
   the child table. It does not change the write path much; it matters once you read the data.

Lock order matters across lock types too: products first, applock last, in every transaction.
Whoever holds the applock never waits for a product, so there is no cycle.

### Which fix would I use in production?

- If gaps in numbering are fine, use a `SEQUENCE` object. It is not transactional, so it does not serialise anything.
- If numbers must be gap-free, an atomic `UPDATE ... SET @n = LastValue = LastValue + 1` on the counter row is usually enough.
- `sp_getapplock` earns its place when the critical section is bigger than one row, for example several tables or a calculation that is not a single statement. In this lab it overlaps with the row lock on purpose, to show both tools. A real system would pick one.

### SQL Server-specific parts

`sp_getapplock`, `UPDLOCK`/`HOLDLOCK` hints, table-valued parameters, `THROW`, `CREATE OR ALTER`
and schemas as namespaces. The MySQL equivalents are in [mysql/README.md](mysql/README.md).

## Results

> Numbers below are from a local test environment (one machine, SQL Server in a container,
> the load tester on the same host). They are not a benchmark. Expect different values on
> your hardware; the shape of the results is the point.

**Test environment**

| | |
|---|---|
| CPU | _fill in_ |
| RAM | _fill in_ |
| OS / Docker | _fill in_ |
| SQL Server image | `2022-CU16-ubuntu-22.04` (see `docker-compose.yml`) |
| Run settings | `--iterations 20 --lines 2 --products 20 --isolation readcommitted` |

Paste the table printed by the tester here:

| Variant | Users | Invoices OK | Failed | Deadlocks | Timeouts | Duplicate numbers | Lost stock units | p50 ms | p95 ms | Invoices/s |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| naive | 10 | | | | | | | | | |
| naive | 50 | | | | | | | | | |
| naive | 100 | | | | | | | | | |
| naive | 200 | | | | | | | | | |
| naive | 350 | | | | | | | | | |
| fixed | 10 | | | | | | | | | |
| fixed | 50 | | | | | | | | | |
| fixed | 100 | | | | | | | | | |
| fixed | 200 | | | | | | | | | |
| fixed | 350 | | | | | | | | | |

What to look for: the naive rows should show duplicate numbers, lost stock units and
deadlocks that grow with the user count, while the fixed rows should stay at zero for all
three. The fixed version also pays a price: its invoice-number section is serialised, so
throughput flattens at high concurrency instead of growing.

## Isolation levels

The tester can run everything under a different level with `--isolation`. The level is a
session setting (`SET TRANSACTION ISOLATION LEVEL`), so the lab sets it on every user connection.

| Level | Dirty reads | Non-repeatable reads | Phantoms | Notes |
|---|:-:|:-:|:-:|---|
| READ UNCOMMITTED | yes | yes | yes | Same as `NOLOCK` hints. Fast and unsafe |
| READ COMMITTED (default) | no | yes | yes | Locking: readers take short shared locks and can block behind writers |
| READ COMMITTED + RCSI | no | yes | yes | Database option `READ_COMMITTED_SNAPSHOT`. Readers use row versions and do not block |
| REPEATABLE READ | no | no | yes | Shared locks held until the end of the transaction |
| SERIALIZABLE | no | no | no | Key-range locks. Safest, and the most deadlock-prone |
| SNAPSHOT | no | no | no | Transaction-level snapshot, needs `ALLOW_SNAPSHOT_ISOLATION` (turned on in the seed). Write conflicts raise error 3960, write skew is still possible |

How this connects to the lab (what you should see, from how the engine works; run it to confirm):

- **Raising the level does not fix `MAX() + 1`.** Under `snapshot`, every session reads the
  snapshot, so duplicates remain. RCSI makes it worse, because readers no longer wait for
  writers at all.
- **`serializable` stops the duplicates, but trades them for deadlocks.** Both sessions take
  range locks on the table in the `MAX()` read, then both try to insert into the locked range.
- **`repeatableread` turns lost updates into deadlocks.** The stock read now holds a shared lock,
  and two sessions then both try to convert it to an exclusive lock.
- **A higher isolation level is not a design.** Locking the right thing, in a fixed order, for a short time is.

To try RCSI: `ALTER DATABASE ConcurrencyLab SET READ_COMMITTED_SNAPSHOT ON WITH ROLLBACK IMMEDIATE;`

## Lessons learned

- **A unique index is the cheapest test you will ever write.** It turns silent bad data into a loud error.
- **Read-then-write is a bug waiting for load.** If the value you write depends on what you read, either lock at read time or make it one statement.
- **Deadlocks are mostly a design problem.** Consistent lock order and short transactions remove most of them. Client retry on 1205 is a safety net, not a fix (the lab does not retry, so the failures stay visible).
- **Serialise last and briefly.** Do the work that needs no lock before the transaction, take the contended lock at the end.
- **Fast and wrong is easy.** Always check integrity (`usp_Verify`) next to latency and throughput.
- **Look at p95, not only the average.** Queues show up in the tail first.
- **Every serialisation point caps throughput.** The invoice number section is a deliberate bottleneck. Decide whether you really need gap-free numbers.

## CI

GitHub Actions builds the tester, starts SQL Server with docker compose, seeds it, runs a
small ramp against the fixed procedure with `--strict` (must be clean) and against the naive
procedure (only has to run, since its failures are random by nature).

## License

MIT, see [LICENSE](LICENSE).
