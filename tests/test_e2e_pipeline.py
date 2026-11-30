"""End-to-end integration tests for the full Docker ETL pipeline.

Tests:
  1. Brings up the full Docker Compose stack and runs the ETL pipeline.
  2. Verifies Denodo VDP has the 3 views with expected sample row counts.
  3. Verifies `s3-mount` has `/mnt/s3` mounted as FUSE and TSV exports exist.
  4. Validates TSV formatting, headers, and row counts inside the mounted S3 folder.
  5. Verifies MinIO S3 bucket `denodo-exports` holds the exported objects.
  6. Verifies MySQL `analytics_dw` tables contain transformed/filtered rows and audit log.
  7. Verifies idempotency by re-running extractor + PDI and checking no duplicate rows.
"""

from __future__ import annotations

import csv
import io
import os
import subprocess
import unittest
from pathlib import Path

ROOT_DIR = Path(__file__).resolve().parent.parent


def load_env_file(path: Path) -> dict[str, str]:
    """Parse simple KEY=VALUE lines from .env without overriding process env."""
    env = dict(os.environ)
    if path.exists():
        for raw_line in path.read_text(encoding="utf-8").splitlines():
            line = raw_line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            key, val = line.split("=", 1)
            env.setdefault(key.strip(), val.strip())
    return env


ENV = load_env_file(ROOT_DIR / ".env")
COMPOSE_CMD = ENV.get("COMPOSE", "docker-compose")


def run_cmd(cmd: list[str], check: bool = True) -> subprocess.CompletedProcess[str]:
    """Execute a shell command in the repository root and capture output."""
    return subprocess.run(
        cmd,
        cwd=ROOT_DIR,
        env=ENV,
        text=True,
        capture_output=True,
        check=check,
    )


def exec_mysql(query: str) -> list[list[str]]:
    """Run a MySQL query inside mysql-db and return tab-split rows without headers."""
    res = run_cmd(
        [
            "docker",
            "exec",
            "mysql-db",
            "mysql",
            f"-u{ENV.get('MYSQL_USER', 'etl_user')}",
            f"-p{ENV.get('MYSQL_PASSWORD', 'etl_pass')}",
            "--batch",
            "--raw",
            "--skip-column-names",
            ENV.get("MYSQL_DATABASE", "analytics_dw"),
            "-e",
            query,
        ]
    )
    return [line.split("\t") for line in res.stdout.strip().splitlines() if line.strip()]


class TestEndToEndPipeline(unittest.TestCase):
    """Full Dockerized E2E test suite."""

    @classmethod
    def setUpClass(cls) -> None:
        if ENV.get("E2E_FRESH", "1") == "1":
            run_cmd([COMPOSE_CMD, "down", "-v", "--remove-orphans"], check=False)

        build_flag = ["--build"] if ENV.get("E2E_SKIP_BUILD", "0") != "1" else []
        res = run_cmd(
            [COMPOSE_CMD, "up", *build_flag, "--abort-on-container-exit", "pentaho-pdi"],
            check=False,
        )
        if res.returncode != 0:
            logs = run_cmd([COMPOSE_CMD, "logs", "--tail=80"], check=False)
            raise RuntimeError(
                f"Docker E2E pipeline failed (rc={res.returncode}).\n"
                f"STDOUT:\n{res.stdout}\nSTDERR:\n{res.stderr}\nLOGS:\n{logs.stdout}"
            )

    @classmethod
    def tearDownClass(cls) -> None:
        if ENV.get("E2E_CLEANUP", "0") == "1":
            run_cmd([COMPOSE_CMD, "down", "-v", "--remove-orphans"], check=False)

    def test_01_denodo_has_three_views_with_sample_data(self) -> None:
        schema = ENV.get("DENODO_SCHEMA", "denodo_views")
        expected = {"v_customers": 10, "v_products": 8, "v_orders": 15}

        for view_name, expected_count in expected.items():
            res = run_cmd(
                [
                    "docker",
                    "exec",
                    "denodo-vdp",
                    "psql",
                    "-U",
                    ENV.get("DENODO_USER", "denodo_user"),
                    "-d",
                    ENV.get("DENODO_DB", "denodo_vdp"),
                    "-t",
                    "-A",
                    "-c",
                    f"SELECT COUNT(*) FROM {schema}.{view_name};",
                ]
            )
            self.assertEqual(int(res.stdout.strip()), expected_count)

    def test_02_s3_mount_active_and_tsv_files_valid(self) -> None:
        mount_path = ENV.get("S3_MOUNT_PATH", "/mnt/s3")
        subdir = ENV.get("S3_SUBDIR", "tsv")

        mp = run_cmd(["docker", "exec", "s3-mount", "mountpoint", "-q", mount_path], check=False)
        self.assertEqual(mp.returncode, 0, f"{mount_path} is not mounted via FUSE in s3-mount")

        expected_files = {
            "v_customers.tsv": (10, ["customer_id", "full_name", "email", "country_code", "segment", "account_status", "created_at"]),
            "v_products.tsv": (8, ["product_id", "sku", "product_name", "category_name", "department", "unit_price", "stock_qty"]),
            "v_orders.tsv": (15, ["order_id", "customer_id", "customer_name", "product_id", "sku", "product_name", "quantity", "unit_price", "discount_pct", "gross_amount", "order_status", "order_date"]),
        }

        for filename, (expected_rows, expected_header) in expected_files.items():
            content = run_cmd(
                ["docker", "exec", "s3-mount", "cat", f"{mount_path}/{subdir}/{filename}"]
            ).stdout
            rows = list(csv.reader(io.StringIO(content), delimiter="\t"))
            self.assertGreater(len(rows), 1)
            self.assertEqual(rows[0], expected_header)
            self.assertEqual(len(rows) - 1, expected_rows)

        success_content = run_cmd(
            ["docker", "exec", "s3-mount", "cat", f"{mount_path}/{subdir}/_SUCCESS"]
        ).stdout
        self.assertIn("views=3", success_content)
        self.assertIn("total_rows=33", success_content)

    def test_03_minio_s3_bucket_contains_tsv_objects(self) -> None:
        bucket = ENV.get("S3_BUCKET", "denodo-exports")
        subdir = ENV.get("S3_SUBDIR", "tsv")
        network_name = run_cmd(
            [
                "docker",
                "inspect",
                "-f",
                "{{range $k, $v := .NetworkSettings.Networks}}{{$k}}{{end}}",
                "s3-mount",
            ]
        ).stdout.strip()
        res = run_cmd(
            [
                "docker",
                "run",
                "--rm",
                "--network",
                network_name,
                "--entrypoint",
                "/bin/sh",
                "minio/mc:latest",
                "-c",
                (
                    f"mc alias set local http://minio:9000 "
                    f"{ENV.get('MINIO_ROOT_USER', 'minioadmin')} "
                    f"{ENV.get('MINIO_ROOT_PASSWORD', 'minioadmin123')} >/dev/null && "
                    f"mc ls local/{bucket}/{subdir}/"
                ),
            ]
        )
        for name in ("v_customers.tsv", "v_products.tsv", "v_orders.tsv", "_SUCCESS"):
            self.assertIn(name, res.stdout)

    def test_04_mysql_contains_processed_and_filtered_records(self) -> None:
        counts = dict(
            (row[0], int(row[1]))
            for row in exec_mysql(
                "SELECT 'dim_customers', COUNT(*) FROM dim_customers "
                "UNION ALL SELECT 'dim_products', COUNT(*) FROM dim_products "
                "UNION ALL SELECT 'fact_orders', COUNT(*) FROM fact_orders;"
            )
        )
        self.assertEqual(counts["dim_customers"], 10)
        self.assertEqual(counts["dim_products"], 8)
        # 15 orders in Denodo, 1 CANCELLED order (1006) filtered out by PDI
        self.assertEqual(counts["fact_orders"], 14)

        # Verify PDI string standardization (uppercase country_code)
        countries = [r[0] for r in exec_mysql("SELECT DISTINCT country_code FROM dim_customers;")]
        for code in countries:
            self.assertEqual(code, code.upper())

        # Verify PDI price_tier computation
        tiers = {
            r[0]: r[1]
            for r in exec_mysql("SELECT sku, price_tier FROM dim_products;")
        }
        self.assertEqual(tiers["SKU-CLD-02"], "ENTERPRISE")  # 1200.00
        self.assertEqual(tiers["SKU-DAT-01"], "STANDARD")    # 750.00
        self.assertEqual(tiers["SKU-STR-01"], "STARTER")     # 320.00

        # Verify CANCELLED order 1006 excluded and discount/net calculated on order 1001
        cancelled = exec_mysql("SELECT COUNT(*) FROM fact_orders WHERE order_id = 1006;")
        self.assertEqual(int(cancelled[0][0]), 0)

        order_1001 = exec_mysql(
            "SELECT gross_amount, discount_amount, net_amount FROM fact_orders WHERE order_id = 1001;"
        )[0]
        self.assertEqual(order_1001, ["900.00", "90.00", "810.00"])

        # Verify audit log
        logs = exec_mysql(
            "SELECT job_name, status FROM etl_batch_log ORDER BY batch_id DESC LIMIT 1;"
        )
        self.assertEqual(logs[0], ["etl_s3_to_mysql", "SUCCESS"])

    def test_05_pipeline_is_idempotent_on_rerun(self) -> None:
        before_logs = int(exec_mysql("SELECT COUNT(*) FROM etl_batch_log;")[0][0])

        run_cmd([COMPOSE_CMD, "up", "--no-deps", "python-extractor"])
        run_cmd([COMPOSE_CMD, "up", "--no-deps", "pentaho-pdi"])

        counts = dict(
            (row[0], int(row[1]))
            for row in exec_mysql(
                "SELECT 'dim_customers', COUNT(*) FROM dim_customers "
                "UNION ALL SELECT 'dim_products', COUNT(*) FROM dim_products "
                "UNION ALL SELECT 'fact_orders', COUNT(*) FROM fact_orders;"
            )
        )
        self.assertEqual(counts["dim_customers"], 10)
        self.assertEqual(counts["dim_products"], 8)
        self.assertEqual(counts["fact_orders"], 14)

        after_logs = int(exec_mysql("SELECT COUNT(*) FROM etl_batch_log;")[0][0])
        self.assertEqual(after_logs, before_logs + 1)


if __name__ == "__main__":
    unittest.main(verbosity=2)
