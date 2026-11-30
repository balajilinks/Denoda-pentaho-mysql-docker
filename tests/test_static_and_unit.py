"""Fast unit and static contract tests for Denodo -> Python TSV -> S3 -> PDI -> MySQL.

Runs without Docker or third-party host packages using Python's standard library.
"""

from __future__ import annotations

import csv
import importlib.util
import re
import sys
import tempfile
import types
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT_DIR = Path(__file__).resolve().parent.parent
EXTRACTOR_PATH = ROOT_DIR / "python-extractor" / "extract_denodo_views.py"
DENODO_SQL_PATH = ROOT_DIR / "denodo-vdp" / "init" / "01_init_denodo.sql"
MYSQL_SQL_PATH = ROOT_DIR / "mysql" / "init" / "01_init_mysql.sql"
PDI_JOBS_DIR = ROOT_DIR / "pentaho-pdi" / "jobs"


def load_extractor_module():
    """Load extract_denodo_views.py with a lightweight psycopg2 stub if absent."""
    if "psycopg2" not in sys.modules:
        fake_psycopg2 = types.ModuleType("psycopg2")
        fake_psycopg2.OperationalError = RuntimeError

        fake_sql = types.ModuleType("psycopg2.sql")

        class _FakeSQL:
            def __init__(self, template: str) -> None:
                self.template = template

            def format(self, *args) -> str:
                return self.template.format(*args)

        fake_sql.SQL = _FakeSQL
        fake_sql.Identifier = lambda name: f'"{name}"'
        fake_psycopg2.sql = fake_sql

        sys.modules["psycopg2"] = fake_psycopg2
        sys.modules["psycopg2.sql"] = fake_sql

    spec = importlib.util.spec_from_file_location("extract_denodo_views", EXTRACTOR_PATH)
    module = importlib.util.module_from_spec(spec)
    assert spec and spec.loader
    spec.loader.exec_module(module)
    return module


class TestPythonExtractor(unittest.TestCase):
    """Unit tests for TSV extraction behavior."""

    def test_extract_view_to_tsv_writes_tab_delimited_file_and_sanitizes_tabs(self) -> None:
        extractor = load_extractor_module()

        class FakeCursor:
            description = [("id",), ("name",), ("notes",)]
            executed_query = None

            def execute(self, query) -> None:
                self.executed_query = query

            def fetchall(self):
                return [
                    (1, "Alice\tSmith", None),
                    (2, "Bob", "Enterprise"),
                ]

        cursor = FakeCursor()
        with tempfile.TemporaryDirectory() as tmpdir:
            out_dir = Path(tmpdir)
            count = extractor.extract_view_to_tsv(cursor, "denodo_views", "v_customers", out_dir)

            self.assertEqual(count, 2)
            self.assertEqual(cursor.executed_query, 'SELECT * FROM "denodo_views"."v_customers"')

            tsv_path = out_dir / "v_customers.tsv"
            self.assertTrue(tsv_path.exists())
            self.assertFalse((out_dir / ".v_customers.tsv.tmp").exists())

            with tsv_path.open("r", encoding="utf-8", newline="") as fh:
                rows = list(csv.reader(fh, delimiter="\t"))

            self.assertEqual(
                rows,
                [
                    ["id", "name", "notes"],
                    ["1", "Alice Smith", ""],
                    ["2", "Bob", "Enterprise"],
                ],
            )

    def test_configured_views_match_three_denodo_views(self) -> None:
        extractor = load_extractor_module()
        self.assertEqual(
            extractor.DENODO_VIEWS,
            ("v_customers", "v_products", "v_orders"),
        )


class TestSchemaAndKettleContracts(unittest.TestCase):
    """Static contract tests validating Denodo SQL, Kettle XML, and MySQL DDL alignment."""

    def test_denodo_sql_defines_three_views(self) -> None:
        sql_text = DENODO_SQL_PATH.read_text(encoding="utf-8")
        for view in ("denodo_views.v_customers", "denodo_views.v_products", "denodo_views.v_orders"):
            self.assertIn(f"CREATE OR REPLACE VIEW {view}", sql_text)

    def test_master_job_references_existing_transformations(self) -> None:
        job_path = PDI_JOBS_DIR / "etl_s3_to_mysql.kjb"
        tree = ET.parse(job_path)
        root = tree.getroot()

        filenames = [el.text for el in root.findall("./entries/entry/filename") if el.text]
        trans_refs = [f.split("/")[-1] for f in filenames if f.endswith(".ktr")]

        self.assertEqual(
            trans_refs,
            ["tr_load_customers.ktr", "tr_load_products.ktr", "tr_load_orders.ktr"],
        )
        for ref in trans_refs:
            self.assertTrue((PDI_JOBS_DIR / ref).exists(), f"Missing transformation: {ref}")

    def test_transformations_use_tab_separator_and_match_mysql_columns(self) -> None:
        mysql_sql = MYSQL_SQL_PATH.read_text(encoding="utf-8")

        expected_mappings = {
            "tr_load_customers.ktr": ("dim_customers", "v_customers.tsv"),
            "tr_load_products.ktr": ("dim_products", "v_products.tsv"),
            "tr_load_orders.ktr": ("fact_orders", "v_orders.tsv"),
        }

        for ktr_name, (mysql_table, tsv_file) in expected_mappings.items():
            tree = ET.parse(PDI_JOBS_DIR / ktr_name)
            root = tree.getroot()

            csv_step = root.find("./step[type='CsvInput']")
            self.assertIsNotNone(csv_step, f"{ktr_name} missing CsvInput step")
            self.assertIn(tsv_file, csv_step.findtext("filename", ""))
            self.assertEqual(csv_step.findtext("separator"), "\t")
            self.assertEqual(csv_step.findtext("header"), "Y")
            self.assertEqual(csv_step.findtext("lazy_conversion"), "N")

            upsert_step = root.find("./step[type='InsertUpdate']")
            self.assertIsNotNone(upsert_step, f"{ktr_name} missing InsertUpdate step")
            self.assertEqual(upsert_step.findtext("lookup/table"), mysql_table)

            target_cols = [el.text for el in upsert_step.findall("lookup/value/name") if el.text]
            table_match = re.search(
                rf"CREATE TABLE IF NOT EXISTS {mysql_table}\s*\((.*?)\);",
                mysql_sql,
                re.DOTALL,
            )
            self.assertIsNotNone(table_match, f"Table {mysql_table} not found in MySQL init SQL")
            table_ddl = table_match.group(1)
            for col in target_cols:
                self.assertRegex(
                    table_ddl,
                    rf"\b{re.escape(col)}\b",
                    f"Column {col} from {ktr_name} missing in MySQL table {mysql_table}",
                )


if __name__ == "__main__":
    unittest.main(verbosity=2)
