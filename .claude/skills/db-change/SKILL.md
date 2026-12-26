---
name: db-change
description: "Adds or changes PostgreSQL tables, columns, or indexes in a Realm server through a safe migration. Use for any schema change, migration file, or backfill."
---

# Database change (always Tier 4)

The background is in `docs/ARCHITECTURE.md` §5. Copy the shape of `apps/tavern_server/migrations/` and its test.

1. **New file** `apps/<app>_server/migrations/NNNN_<slug>.sql`, using the next free number on `develop`. `ship.py` stops if an open PR takes the same one: wait for it to merge, then rename your file and move its block in `schema.sql`. Don't agree on numbers with other sessions, because a gap fails too. Tables owned by a shared server package (such as `realm_auth`) go in that package's own `migrations/`, which run first. Never edit a merged migration.
2. **Only add.** To drop or rename something, first ship a release that stops using it, then drop it in a later PR. A new `NOT NULL` column needs a default.
   - **Locks**, for a table of any size: an older server still runs, and `ALTER TABLE`, an index, or a new foreign key to a table locks that table. If one migration file locks two or more existing tables, it and the server can wait for each other. Then make the first statement `LOCK TABLE <the table the server touches first> IN ACCESS EXCLUSIVE MODE`, with a comment that says why, as in `0042_bill_discounts.sql`.
3. **Types**: money is `bigint` minor units plus a currency code, times are `timestamptz`, and text per language is `jsonb`. Put rules in the schema (`CHECK`, `UNIQUE`, foreign keys with an explicit `ON DELETE`), and index foreign keys. A new column on an existing table has a plain type and its own `CHECK`: a domain with a `CHECK` rewrites the table, and a transaction that began earlier then sees no rows.
4. **Large tables**: build indexes with `CREATE INDEX CONCURRENTLY` in a file that starts with `-- realm:no-transaction` and holds only that statement.
5. **Update** the committed `schema.sql` and the repository SQL (named parameters only).
6. **Test on a real Postgres** with `TestPostgres` (see `apps/tavern_server/test/menu_database_test.dart`): all migrations on an empty database match `schema.sql`; the new one also runs on a database that already has rows (put them in with plain SQL, because today's repositories need today's schema); the server still works after the change.
7. **In the PR**, say how to roll back.
