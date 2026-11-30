from pathlib import Path
import sqlite3
from tempfile import TemporaryDirectory
import unittest

from app.history import PAGE_SIZE, DemoHistoryStore


def completed_run(index):
    return {
        "run_id": f"test-{index}", "ended_at": "2026-11-29T10:00:00+08:00",
        "status": "completed", "target": 100, "refreshes": index,
        "bookmarks": 5, "medals": 50, "skystones": index * 3,
    }


class DemoHistoryStoreTests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.store = DemoHistoryStore(Path(directory.name) / "data" / "demo-history.sqlite")

    def test_pages_share_totals_and_idempotent_writes(self):
        runs = [completed_run(index) for index in range(1, PAGE_SIZE + 3)]
        self.store.load_page(new_runs=runs)
        older = self.store.load_page(1, new_runs=[runs[0]])
        self.assertEqual(older.page_count, 2)
        self.assertEqual(len(older.rows), 2)
        self.assertEqual(older.latest["refreshes"], PAGE_SIZE + 2)
        self.assertEqual(older.rows[0]["refreshes"], 2)
        self.assertEqual(older.summary["runs"], PAGE_SIZE + 2)
        self.assertEqual(older.summary["skystones"], sum(run["skystones"] for run in runs))

    def test_partial_write_rolls_back(self):
        valid = completed_run(1)
        invalid = {**completed_run(2), "refreshes": -1}
        with self.assertRaises(sqlite3.IntegrityError):
            self.store.load_page(new_runs=[valid, invalid])
        self.assertEqual(self.store.load_page().summary["runs"], 0)
