---
name: mysql
description: MySQL 8.x engineering covering schema design, data types, indexing strategy, query optimization with EXPLAIN, transactions and locking, deadlocks, pagination, safe zero-downtime migrations on large tables, backups, users and privileges, and server tuning. Use when designing tables or migrations, writing or optimizing SQL or Eloquent queries, diagnosing slow queries or lock contention, planning schema changes on production data, or configuring MySQL for an app.
---

# MySQL

Follow the MySQL Reference Manual for the **installed** version (8.0, the 8.4 LTS, or 9.x).

## Step 0: Inspect

```sql
SELECT VERSION();
SHOW CREATE TABLE orders\G                    -- real types, indexes, FKs, charset
SHOW INDEX FROM orders;
SELECT table_name, table_rows, ROUND((data_length+index_length)/1024/1024) AS mb
  FROM information_schema.tables WHERE table_schema = DATABASE() ORDER BY mb DESC LIMIT 20;
SHOW VARIABLES LIKE 'innodb_buffer_pool_size';
```

In Laravel, read the existing migrations and `config/database.php` (charset, collation, strict mode) before writing new ones. Table size decides whether a migration is safe to run directly. **Ask about production row counts** for any change to large tables.

## Schema design

| Data | Type |
|---|---|
| Primary keys | `BIGINT UNSIGNED AUTO_INCREMENT` (Laravel `id()`). Use ULID or UUIDv7 only when IDs must be non-guessable or generated client-side, stored as `CHAR(26)` or `BINARY(16)`. |
| Money | `BIGINT` minor units, or `DECIMAL(19,4)`. **Never** `FLOAT` or `DOUBLE`. |
| Booleans | `TINYINT(1)` / `boolean()` |
| Short enums | `VARCHAR(20)` + an application enum. This is easier to evolve than a MySQL `ENUM`. |
| Timestamps | `TIMESTAMP` (UTC, ends in 2038) or `DATETIME` (no timezone, range to 9999). Store UTC and be consistent with existing tables. |
| Text | `VARCHAR(n)` with a realistic `n`. Use `TEXT` only for unbounded content, because it cannot have a default and is costly in temp tables. |
| Semi-structured | `JSON`, and index hot paths with generated columns or functional indexes. |

- Use charset `utf8mb4` with collation `utf8mb4_0900_ai_ci` (the MySQL 8 default) or whatever the project already uses. Mixed collations break joins and indexes.
- Use `NOT NULL` with defaults unless NULL means something ("unknown" or "not set").
- Use foreign keys for integrity, unless the team deliberately avoids them, for example for sharding or online-DDL tooling. Choose `ON DELETE` behaviour deliberately: `RESTRICT` for financial records, `CASCADE` for owned children.
- Normalize by default. Denormalize (counters, cached totals) only for a measured read hotspot, and keep the copy consistent with transactions or events.
- Use soft deletes only when the business needs restore or audit. They complicate every query and unique index, for example `UNIQUE(email, deleted_at)` does not prevent duplicates because NULL ≠ NULL.

## Indexing

- Index columns used in `WHERE`, `JOIN`, `ORDER BY` and `GROUP BY`, according to the **actual queries**.
- In **composite indexes** (leftmost prefix), put equality columns first, then range or sort columns: `INDEX(user_id, status, created_at)` serves `WHERE user_id=? AND status=? ORDER BY created_at DESC`.
- A **covering index** includes all selected columns, so MySQL never touches the table rows (`Using index` in EXPLAIN).
- These patterns kill index use: functions on columns (`WHERE DATE(created_at) = ?`, so use a range instead), leading wildcards (`LIKE '%term'`, so use FULLTEXT or a search engine), implicit type conversion (comparing a `VARCHAR` column to an integer), and `OR` across different columns (sometimes `UNION` is better).
- Do not over-index. Each index slows writes and uses buffer pool memory. Remove unused ones after checking `sys.schema_unused_indexes` over a representative period. Make an index `INVISIBLE` first to test dropping it safely.
- Unique constraints enforce business rules, such as one active subscription per user. Use them instead of racy "check then insert" code.

## Query optimization workflow

1. **Find** slow queries with the slow query log (`long_query_time=0.5`), `sys.statements_with_runtimes_in_95th_percentile`, Laravel Telescope or Pulse, or APM.
2. **EXPLAIN** the query: `EXPLAIN FORMAT=TREE SELECT ...` or `EXPLAIN ANALYZE SELECT ...` (8.0.18+, which runs the query).
3. Read the plan:
   - `type: ALL` means a full table scan, which is bad on big tables. You want `ref`, `range` or `eq_ref`.
   - `rows` is the estimated rows examined. Compare it with the rows returned.
   - `Using filesort` or `Using temporary` means the index does not serve the `ORDER BY` or `GROUP BY`.
4. **Fix** in this order: rewrite the query (select fewer columns, avoid N+1, use sargable predicates), add or adjust an index, restructure the data. Treat caching as the last resort.
5. **Re-measure** with EXPLAIN and realistic data volumes.

```sql
-- Before: function on the column means a full scan
SELECT id, total FROM orders WHERE YEAR(created_at) = 2026 AND user_id = 42;
-- After: sargable range served by INDEX(user_id, created_at)
SELECT id, total FROM orders
WHERE user_id = 42 AND created_at >= '2026-01-01' AND created_at < '2027-01-01';
```

## Pagination

`OFFSET` gets slower as the page number grows, because MySQL reads and discards the skipped rows. For feeds, infinite scroll and large tables, use **keyset (cursor)** pagination:

```sql
SELECT id, title, created_at FROM posts
WHERE (created_at, id) < (?, ?)          -- last row of the previous page
ORDER BY created_at DESC, id DESC
LIMIT 20;                                -- needs INDEX(created_at, id)
```

Laravel's `cursorPaginate()` does this. Keep `paginate()` for admin tables that need page numbers on modest data sets.

## Transactions and locking

- InnoDB's default isolation is `REPEATABLE READ`. Keep transactions **short**, with no HTTP calls, emails or sleeps inside them.
- Use `SELECT ... FOR UPDATE` to lock rows you read and then modify, such as stock, balances or sequence numbers. `FOR UPDATE SKIP LOCKED` suits job-queue style workers.
- Prefer atomic updates to read-modify-write: `UPDATE products SET stock = stock - 2 WHERE id = ? AND stock >= 2`, then check the affected rows.
- **Deadlocks** are normal under concurrency. Retry the whole transaction (Laravel `DB::transaction($fn, attempts: 3)`). Reduce them by locking rows in a consistent order and by indexing lock predicates, because unindexed `UPDATE ... WHERE` locks many rows. Diagnose with `SHOW ENGINE INNODB STATUS`.
- Use **optimistic locking** for user edits: add a `version` column, update with `WHERE id=? AND version=?`, and report a conflict when zero rows are affected.

## Safe migrations on production data

- **Expand → migrate → contract** for renames and type changes: add the new column, dual-write, backfill in batches, switch reads, then drop the old column in a later deploy.
- Check online DDL support: `ALTER TABLE t ADD COLUMN c INT NULL, ALGORITHM=INSTANT;` (8.0.12+ for many column additions). Add `ALGORITHM=INPLACE, LOCK=NONE` for index builds. If MySQL rejects the algorithm, it errors instead of silently locking.
- For very large or hot tables, use **gh-ost** or **pt-online-schema-change**.
- Backfill in chunks (`chunkById` in a queued job, or `UPDATE ... WHERE id BETWEEN ? AND ?` loops) with pauses, never one giant `UPDATE`.
- Adding `NOT NULL` to an existing column: backfill first, then alter. Adding a unique index: deduplicate first.
- Set `lock_wait_timeout` low (for example 5–10 s) for DDL sessions, so a blocked ALTER does not stall all traffic behind its metadata lock.

## Security

- The app user gets only the privileges it needs: `SELECT, INSERT, UPDATE, DELETE` on its own schema. Run migrations with a separate user that has DDL rights if feasible. Never use `root` from the app.
- Always use parameterized queries. Never concatenate input into SQL, and whitelist identifiers such as sort columns.
- Do not expose MySQL to the internet: bind to a private interface, firewall it, and require TLS for remote connections.
- Back up with `mysqldump --single-transaction --routines --triggers` (small or medium databases) or Percona XtraBackup or binlog-based point-in-time recovery (large ones). **Restore tests on a schedule.** An untested backup is not a backup.
- Encrypt sensitive columns at the application layer (Laravel `encrypted` cast). Minimize PII and avoid logging it.

## Server tuning (dedicated DB host; inspect current values first)

```ini
[mysqld]
innodb_buffer_pool_size = 70%_of_RAM     # e.g. 11G on 16 GB
innodb_log_file_size    = 1G             # 8.0.30+: use innodb_redo_log_capacity instead
max_connections         = 300            # match app pool sizes and PHP-FPM workers, don't just inflate
slow_query_log          = ON
long_query_time         = 0.5
```

Change one setting at a time, measure, and keep config in version control or infrastructure-as-code.

## Testing

- Run the test suite against **MySQL** (same major version as production) when you use MySQL-specific features: JSON functions, FULLTEXT, locking, strict mode, collations. SQLite in-memory tests can pass while production fails.
- Test migrations both ways (`migrate`, `migrate:rollback`) in CI. For risky data migrations, rehearse on a production-sized copy.
