"""Read-only access to the dbt marts in the local DuckDB file.

Each call opens the database, runs one query, and closes it again, so no
connection is left open. That matters because DuckDB lets only one process
write to the file: with this helper, `dbt build` can run at any time while
your notebooks are open.
"""
from pathlib import Path

import duckdb

DB_PATH = Path(__file__).resolve().parent.parent / "ravenstack" / "ravenstack.duckdb"


def query(sql: str):
    """Run a SQL query against the marts and return a pandas DataFrame."""
    with duckdb.connect(str(DB_PATH), read_only=True) as con:
        return con.sql(sql).df()