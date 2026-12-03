from contextlib import closing
import json
from pathlib import Path
import sqlite3
from tempfile import TemporaryDirectory
import unittest

import numpy as np

from app.bookmarks import read_bookmark_history
from app.history import PAGE_SIZE, DemoHistoryStore, SimulationProgress
from bot.records import DataStore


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

    def test_mixed_history_pages_and_totals_use_normalized_draw_counts(self):
        root = self.store.path.parent / "bookmarks"
        with closing(DataStore(root)) as store:
            session = store.start_run("real", 30, "test")
            session.finish({"refreshes": 30, "found": {"mul_誓约书签": 2}}, "completed")
        simulations = [completed_run(index) for index in range(1, PAGE_SIZE + 3)]
        self.store.load_page(new_runs=simulations)
        real = read_bookmark_history(root, 0, PAGE_SIZE, recent=500)
        self.assertEqual(real["count"], 1)
        self.assertEqual(len(real["overview"]["trend"]), 1)
        mixed = read_bookmark_history(root, 0, PAGE_SIZE, simulations=self.store.path, recent=500, latest_real=True)
        self.assertEqual(mixed["count"], PAGE_SIZE + 3)
        self.assertEqual(len(mixed["rows"]), PAGE_SIZE)
        self.assertEqual(mixed["summary"]["bookmarks"], PAGE_SIZE + 4)
        self.assertEqual(mixed["summary"]["medals"], PAGE_SIZE + 2)
        self.assertEqual(mixed["latestReal"]["mode"], "real")
        self.assertEqual(len(mixed["overview"]["trend"]), mixed["count"])
        older = read_bookmark_history(root, 99, PAGE_SIZE, simulations=self.store.path)
        self.assertEqual((older["page"], older["pages"], len(older["rows"])), (1, 2, 3))
        self.assertTrue(all(row["mode"] == "simulation" for row in older["rows"]))

    def test_recent_window_uses_saved_hit_positions_and_expands_legacy_boundary(self):
        root = self.store.path.parent / "bookmarks"
        legacy = {**completed_run(1), "target": 240, "refreshes": 240}
        self.store.load_page(new_runs=[legacy])
        read_recent = lambda: read_bookmark_history(root, 0, PAGE_SIZE, simulations=self.store.path,
                                                   recent=200)["overview"]["recent"]
        self.assertEqual(read_recent()["refreshes"], 240)
        self.assertTrue(read_recent()["expanded"])
        new = {**legacy, "run_id": "new", "ended_at": "2026-11-29T12:00:00+08:00", "bookmarks": 10,
               "stats_json": json.dumps({"simulation_hits": {"start": 0, "bookmarks": [39, 40], "medals": [100]}})}
        self.store.load_page(new_runs=[new])
        recent = read_recent()
        self.assertEqual((recent["refreshes"], recent["bookmarks"], recent["medals"]), (200, 1, 1))
        self.assertFalse(recent["expanded"])

    def test_trend_excludes_zero_refresh_records_and_uses_the_selected_sample_length(self):
        root = self.store.path.parent / "bookmarks"
        counts = (120, 0, 95, 110, 0, 120, 0)
        runs = [{**completed_run(index), "ended_at": f"2026-11-29T{index:02d}:00:00+08:00",
                 "target": 150, "refreshes": count, "skystones": count * 3,
                 "bookmarks": 5 if count else 0, "medals": 0}
                for index, count in enumerate(counts, 1)]
        self.store.load_page(new_runs=runs)

        short = read_bookmark_history(root, 0, PAGE_SIZE, simulations=self.store.path, recent=200)
        self.assertEqual(short["count"], len(counts))
        self.assertEqual(short["summary"]["refreshes"], sum(counts))
        self.assertEqual([row["refreshes"] for row in short["rows"]].count(0), 3)
        points = short["overview"]["trend"]
        self.assertEqual([point["refreshes"] for point in points], [120, 95, 110, 120])
        self.assertEqual([point["recentRefreshes"] for point in points], [120, 215, 205, 230])
        self.assertEqual(short["overview"]["recent"]["refreshes"], 230)

        long = read_bookmark_history(root, 0, PAGE_SIZE, simulations=self.store.path, recent=500)
        self.assertEqual([point["refreshes"] for point in long["overview"]["trend"]], [120, 95, 110, 120])
        self.assertEqual([point["recentRefreshes"] for point in long["overview"]["trend"]], [120, 215, 325, 445])

    def test_trend_is_limited_to_the_latest_fifteen_nonzero_runs(self):
        root = self.store.path.parent / "bookmarks"
        counts = (*range(30, 50), 0)
        runs = [{**completed_run(index), "ended_at": f"2026-11-29T10:{index:02d}:00+08:00",
                 "refreshes": count, "skystones": count * 3}
                for index, count in enumerate(counts, 1)]
        self.store.load_page(new_runs=runs)
        history = read_bookmark_history(root, 0, PAGE_SIZE, simulations=self.store.path, recent=200)
        self.assertEqual([point["refreshes"] for point in history["overview"]["trend"]], list(range(35, 50)))
        self.assertEqual(history["count"], len(counts))

    def test_abnormal_and_simulation_filters_apply_to_every_history_view(self):
        root = self.store.path.parent / "bookmarks"
        with closing(DataStore(root)) as store:
            for index, (status, reason, refreshes, draws) in enumerate((
                ("completed", "", 30, 2), ("stopped", "", 15, 0),
                ("failed", "连接中断", 40, 1), ("interrupted", "意外退出", 60, 3),
            ), 1):
                run = store.start_run("real", 100, "test")
                run.finish({"refreshes": refreshes, "spent_diamond": refreshes * 3,
                            "found": {"mul_誓约书签": draws}}, status, reason)
                with store.connection:
                    store.connection.execute("UPDATE runs SET started_at=? WHERE id=?",
                                             (f"2026-11-{index:02d}T10:00:00+08:00", run.id))
            still_running = store.start_run("real", 100, "test")
            still_running.snapshot({"refreshes": 10})
        self.store.load_page(new_runs=[completed_run(25)])
        for abnormal, simulations, expected in (
            (False, None, (2, 45, 2)),
            (True, None, (4, 145, 6)),
            (False, self.store.path, (3, 70, 3)),
            (True, self.store.path, (5, 170, 7)),
        ):
            with self.subTest(abnormal=abnormal, simulations=bool(simulations)):
                view = read_bookmark_history(root, 0, 2, simulations=simulations, recent=500,
                                             include_abnormal=abnormal, latest_real=True)
                runs, refreshes, bookmarks = expected
                self.assertEqual(view["count"], runs)
                self.assertEqual(view["summary"]["runs"], runs)
                self.assertEqual(view["summary"]["refreshes"], refreshes)
                self.assertEqual(view["summary"]["skystones"], refreshes * 3)
                self.assertEqual(view["summary"]["bookmarks"], bookmarks)
                self.assertEqual(view["overview"]["recent"]["refreshes"], refreshes)
                self.assertEqual(view["overview"]["recent"]["bookmarks"], bookmarks)
                self.assertEqual(len(view["overview"]["trend"]), runs)
                self.assertEqual(view["latestReal"]["refreshes"], 60)
                self.assertEqual(view["latestReal"]["status"], "异常中断")
                older = read_bookmark_history(root, 99, 2, simulations=simulations, include_abnormal=abnormal)
                self.assertEqual(older["summary"], view["summary"])

    def test_random_simulation_keeps_only_longest_recent_window(self):
        simulation = SimulationProgress(np.random.default_rng(1))
        simulation.advance(100)
        self.assertEqual(simulation.counts["bookmarks"], len(simulation.recent_hits()["bookmarks"]))
        simulation.advance(2_000_000)
        tail = simulation.recent_hits()
        self.assertEqual(tail["start"], 1_999_000)
        self.assertTrue(all(tail["start"] <= pos < simulation.refreshes for pos in tail["bookmarks"] + tail["medals"]))
        self.assertGreater(simulation.counts["bookmarks"], len(tail["bookmarks"]))
