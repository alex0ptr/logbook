# logbook_sqlite

The Logbook store port on SQLite, with WAL and migrations via `PRAGMA user_version`. `test/store_contract.dart` is the suite every store must pass; it runs against this store and the in-memory fake.
