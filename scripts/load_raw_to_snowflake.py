"""Load the five RavenStack CSVs into RAVENSTACK.RAW in Snowflake.

Every column is loaded as VARCHAR, exactly like the DuckDB source
(all_varchar = true), so the dbt staging models do all type conversion.

Connects as DBT_SVC with the LOADER role, using key-pair authentication.
Needs the environment variables SNOWFLAKE_ACCOUNT and
SNOWFLAKE_PRIVATE_KEY_PATH (the same ones dbt uses).

Run from the repository root:
    python scripts/load_raw_to_snowflake.py
Safe to re-run: each table is recreated and reloaded.
"""
import csv
import os
from pathlib import Path

import snowflake.connector
from cryptography.hazmat.primitives import serialization

DATA_DIR = Path(__file__).resolve().parent.parent / "data"
TABLES = ["accounts", "subscriptions", "feature_usage", "churn_events", "support_tickets"]

# Read the private key and convert it to the binary (DER) form the connector expects
key_path = Path(os.environ["SNOWFLAKE_PRIVATE_KEY_PATH"])
private_key = serialization.load_pem_private_key(key_path.read_bytes(), password=None)
private_key_der = private_key.private_bytes(
    encoding=serialization.Encoding.DER,
    format=serialization.PrivateFormat.PKCS8,
    encryption_algorithm=serialization.NoEncryption(),
)

conn = snowflake.connector.connect(
    account=os.environ["SNOWFLAKE_ACCOUNT"],
    user="DBT_SVC",
    authenticator="SNOWFLAKE_JWT",
    private_key=private_key_der,
    role="LOADER",
    warehouse="TRANSFORMING_WH",
    database="RAVENSTACK",
    schema="RAW",
)
cur = conn.cursor()

try:
    for table in TABLES:
        csv_path = DATA_DIR / f"ravenstack_{table}.csv"

        # 1. Read the header row to get the column names
        with csv_path.open(newline="", encoding="utf-8-sig") as f:
            header = next(csv.reader(f))
        columns = ",\n    ".join(f"{col.strip()} varchar" for col in header)

        # 2. (Re)create the table with every column as text
        cur.execute(f"create or replace table {table} (\n    {columns}\n)")

        # 3. Upload the file to the table's own stage (@%table)
        file_uri = csv_path.as_posix()
        cur.execute(f"put 'file://{file_uri}' @%{table} overwrite = true")

        # 4. Copy from the stage into the table
        cur.execute(f"""
            copy into {table}
            from @%{table}
            file_format = (
                type = csv
                skip_header = 1
                field_optionally_enclosed_by = '"'
                empty_field_as_null = true
            )
            on_error = abort_statement
            purge = true
        """)

        # 5. Check the row count
        rows = cur.execute(f"select count(*) from {table}").fetchone()[0]
        print(f"{table:<18} {rows:>7,} rows loaded")
finally:
    cur.close()
    conn.close()