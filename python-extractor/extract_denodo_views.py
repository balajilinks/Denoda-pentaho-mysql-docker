"""Extract records from 3 Denodo Virtual DataPort views into TSV files on a mounted S3 folder."""

from __future__ import annotations

import csv
import logging
import os
import time
from pathlib import Path
from typing import Sequence

import psycopg2
from psycopg2 import sql

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(message)s",
)
logger = logging.getLogger("denodo_extractor")

DENODO_VIEWS: tuple[str, ...] = (
    "v_customers",
    "v_products",
    "v_orders",
)


def get_env(name: str, default: str | None = None) -> str:
    """Read an environment variable or raise if required and missing."""
    value = os.getenv(name, default)
    if value is None or value == "":
        raise RuntimeError(f"Missing required environment variable: {name}")
    return value


def connect_denodo_with_retry(max_attempts: int = 15, delay_seconds: int = 2):
    """Connect to the Denodo VDP PostgreSQL-protocol endpoint with retry."""
    conn_params = {
        "host": get_env("DENODO_HOST", "denodo-vdp"),
        "port": int(get_env("DENODO_PORT", "5432")),
        "dbname": get_env("DENODO_DB", "denodo_vdp"),
        "user": get_env("DENODO_USER", "denodo_user"),
        "password": get_env("DENODO_PASSWORD", "denodo_pass"),
    }

    for attempt in range(1, max_attempts + 1):
        try:
            logger.info(
                "Connecting to Denodo VDP at %s:%s/%s (attempt %d/%d)...",
                conn_params["host"],
                conn_params["port"],
                conn_params["dbname"],
                attempt,
                max_attempts,
            )
            return psycopg2.connect(**conn_params)
        except psycopg2.OperationalError as exc:
            if attempt == max_attempts:
                raise
            logger.warning("Connection failed (%s); retrying in %ds...", exc, delay_seconds)
            time.sleep(delay_seconds)

    raise RuntimeError("Unreachable: failed to connect to Denodo VDP")


def extract_view_to_tsv(
    cursor,
    schema: str,
    view_name: str,
    output_dir: Path,
) -> int:
    """Query a single Denodo view and write all records as a TSV file."""
    query = sql.SQL("SELECT * FROM {}.{}").format(
        sql.Identifier(schema),
        sql.Identifier(view_name),
    )
    cursor.execute(query)

    headers: Sequence[str] = [desc[0] for desc in cursor.description]
    rows = cursor.fetchall()

    output_file = output_dir / f"{view_name}.tsv"
    temp_file = output_dir / f".{view_name}.tsv.tmp"

    with temp_file.open("w", encoding="utf-8", newline="") as fh:
        writer = csv.writer(fh, delimiter="\t", lineterminator="\n")
        writer.writerow(headers)
        for row in rows:
            cleaned = ["" if val is None else str(val).replace("\t", " ") for val in row]
            writer.writerow(cleaned)

    temp_file.replace(output_file)
    logger.info("Extracted %d records from %s.%s -> %s", len(rows), schema, view_name, output_file)
    return len(rows)


def main() -> None:
    """Extract all configured Denodo views into TSV files inside the mounted S3 folder."""
    schema = get_env("DENODO_SCHEMA", "denodo_views")
    mount_path = Path(get_env("S3_MOUNT_PATH", "/mnt/s3"))
    subdir = get_env("S3_SUBDIR", "tsv")
    output_dir = mount_path / subdir
    output_dir.mkdir(parents=True, exist_ok=True)

    # Clear previous completion marker so PDI waits until fresh batch completes
    success_marker = output_dir / "_SUCCESS"
    if success_marker.exists():
        success_marker.unlink()

    total_rows = 0
    with connect_denodo_with_retry() as conn:
        with conn.cursor() as cur:
            for view_name in DENODO_VIEWS:
                total_rows += extract_view_to_tsv(cur, schema, view_name, output_dir)

    success_marker.write_text(f"views={len(DENODO_VIEWS)}\ntotal_rows={total_rows}\n", encoding="utf-8")
    logger.info("Completed extraction of %d Denodo views (%d total rows).", len(DENODO_VIEWS), total_rows)


if __name__ == "__main__":
    main()
