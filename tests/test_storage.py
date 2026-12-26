from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from app.bookmarks import read_bookmark_history
from app.history import DemoHistoryStore
from app.storage import LocalStorage


class LocalStorageTests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.storage = LocalStorage(self.root, "active.log")

    def file(self, relative, contents="sample"):
        path = self.root / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(contents, encoding="utf-8")
        return path

    def test_log_cleanup_preserves_active_logs_exports_and_pending_equipment(self):
        active = self.file("logs/active.log")
        other_active = self.file("logs/toolbox-20261206-100000-p4321-deadbeef.log")
        old = self.file("logs/previous.log")
        export = self.file("equipment/20261206-100000-deadbeef/gear.txt")
        scan = self.file("equipment/20261206-100000-deadbeef/scan.log")
        pending_scan = self.file("equipment/20261206-100001-deadbeef/scan.log")
        with patch("app.storage.process_alive", return_value=True):
            plan = self.storage.plan(["toolbox", "equipment"], pending_scan.parent)

        self.assertEqual(set(plan.files), {old.relative_to(self.root), scan.relative_to(self.root)})
        self.assertEqual(self.storage.execute(plan), (2, 0))
        self.assertTrue(all(path.is_file() for path in (active, other_active, export, pending_scan)))
        self.assertFalse(old.exists())
        self.assertFalse(scan.exists())

    def test_score_cleanup_removes_result_and_metadata_only(self):
        image = self.file("scores/20261206-100000-deadbeef/score.jpg")
        record = self.file("scores/20261206-100000-deadbeef/score.json")
        other_file = self.file("scores/20261206-100000-deadbeef/notes.txt")
        export = self.file("equipment/20261206-100000-deadbeef/gear.txt")
        plan = self.storage.plan(["scores"])

        self.assertTrue(plan.summary()["important"])
        self.assertEqual(self.storage.execute(plan), (2, 0))
        self.assertFalse(image.exists())
        self.assertFalse(record.exists())
        self.assertTrue(other_file.is_file())
        self.assertTrue(export.is_file())

    def test_single_deletion_removes_its_files_purchases_and_pin(self):
        with self.storage.history() as store:
            first = store.start_run("real", 50, "test")
            first.snapshot({"refreshes": 20, "found": {"mul_誓约书签": 1}}, purchase="mul_誓约书签")
            first.finish({"refreshes": 30, "found": {"mul_誓约书签": 1}}, "completed")
            second = store.start_run("real", 50, "test")
            second.finish({"refreshes": 50}, "completed")
            with store.connection:
                store.connection.execute("UPDATE runs SET started_at=? WHERE id=?", ("2026-12-05T20:00:00+08:00", first.id))
                store.connection.execute("UPDATE runs SET started_at=? WHERE id=?", ("2026-12-05T21:00:00+08:00", second.id))
            self.assertTrue(store.pin_history(first.id, True))
            self.assertEqual(store.history_page()["rows"][0]["id"], first.id)
            self.assertEqual(store.latest_real_run()["id"], second.id)
        diagnostic = self.file(f"bookmarks/diagnostics/{first.id}/event/frame.png")
        plan = self.storage.plan(["history"], run_id=first.id)
        self.assertEqual(plan.records, (first.id,))
        self.assertEqual(self.storage.execute(plan), (2, 0))
        self.assertFalse(diagnostic.exists())
        self.assertFalse(first.log_path.exists())
        with self.storage.history() as store:
            self.assertEqual(store.history_page()["summary"]["refreshes"], 50)
            self.assertIsNone(store.history_record(first.id))
            self.assertEqual(store.connection.execute("SELECT * FROM purchases WHERE run_id=?", (first.id,)).fetchall(), [])
            self.assertEqual(store.connection.execute("SELECT * FROM history_management WHERE id=?", (first.id,)).fetchall(), [])
        self.assertTrue(second.log_path.is_file())
        self.assertFalse((self.root / "recycle").exists())

    def test_permanent_bulk_history_removes_simulations_without_deleting_database(self):
        demo = self.root / "demo-history.sqlite"
        DemoHistoryStore(demo).load_page(new_runs=[{
            "run_id": "abc", "ended_at": "2026-12-05T20:00:00+08:00", "status": "completed",
            "target": 30, "refreshes": 30, "bookmarks": 5, "medals": 0, "skystones": 90,
        }])
        plan = self.storage.plan(["history"])
        self.assertEqual(plan.records, ("demo-abc",))
        self.assertEqual(self.storage.execute(plan), (0, 0))
        view = read_bookmark_history(self.root / "bookmarks", 0, 10, simulations=demo)
        self.assertEqual(view["count"], 0)
        self.assertTrue(demo.is_file())

    def test_multiple_selected_bookmark_runs_leave_other_history(self):
        with self.storage.history() as store:
            runs = [store.start_run("real", 30, "test") for _ in range(3)]
            for run in runs:
                run.finish({"refreshes": 30}, "completed")
        keys = [runs[0].id, runs[2].id]
        plan = self.storage.plan(["history"], run_ids=keys)
        self.assertEqual(set(plan.records), set(keys))
        self.assertEqual(self.storage.execute(plan), (2, 0))
        with self.storage.history() as store:
            self.assertEqual([row["id"] for row in store.managed_history()], [runs[1].id])
        self.assertTrue(runs[1].log_path.is_file())

    def test_multiple_selected_scores_remove_only_their_images(self):
        keys = [f"20261206-10000{number}-deadbeef" for number in range(3)]
        for number, key in enumerate(keys):
            image_name = f"2026-12-06_0{number+1}.png"
            self.file(f"score-images/{image_name}")
            self.file(f"scores/{key}/score.json", f'{{"image":"{image_name}"}}')
        plan = self.storage.plan(["scores"], score_ids=[keys[0], keys[2]])
        self.assertEqual(plan.summary()["scoreCount"], 2)
        self.assertEqual(self.storage.execute(plan), (4, 0))
        self.assertEqual([file.name for file in (self.root / "score-images").iterdir()], ["2026-12-06_02.png"])
        self.assertTrue((self.root / "scores" / keys[1] / "score.json").is_file())

    def test_score_delete_rolls_back_unavailable_record_and_continues_with_others(self):
        first, second = "20261206-100000-deadbeef", "20261206-100001-deadbeef"
        image = self.file(f"scores/{first}/score.jpg")
        locked = self.file(f"scores/{first}/score.json", '{"image":"score.jpg"}')
        other = self.file(f"scores/{second}/score.jpg")
        self.file(f"scores/{second}/score.json", '{"image":"score.jpg"}')
        plan = self.storage.plan(["scores"], score_ids=[first, second])
        rename = Path.rename

        def move(path, target):
            if path == locked:
                raise PermissionError("file in use")
            return rename(path, target)

        with patch.object(Path, "rename", move):
            self.assertEqual(self.storage.execute(plan), (2, 1))
        self.assertTrue(image.is_file())
        self.assertTrue(locked.is_file())
        self.assertFalse(other.exists())

    def test_score_delete_restores_record_and_image_when_unlink_fails(self):
        key = "20261206-100000-deadbeef"
        image_name = "2026-12-06_01.png"
        image = self.file(f"score-images/{image_name}", "original image")
        original_metadata = f'{{"image":"{image_name}"}}'
        metadata = self.file(f"scores/{key}/score.json", original_metadata)
        unlink = Path.unlink

        def locked(path):
            if path.name.startswith(f".{blocked}."):
                raise PermissionError("file in use")
            return unlink(path)

        for blocked in (image_name, "score.json"):
            with self.subTest(blocked=blocked):
                plan = self.storage.plan(["scores"], score_ids=[key])
                with patch.object(Path, "unlink", locked):
                    self.assertEqual(self.storage.execute(plan), (0, 1))
                self.assertEqual(image.read_text(encoding="utf-8"), "original image")
                self.assertEqual(metadata.read_text(encoding="utf-8"), original_metadata)
                self.assertFalse(list(self.root.rglob("*.deleting")))
        self.assertEqual(self.storage.execute(self.storage.plan(["scores"], score_ids=[key])), (2, 0))

    def test_bulk_score_cleanup_includes_old_staging_files_with_managed_names(self):
        token = "f" * 32
        first = self.file(f"score-images/.2026-12-06_01.png.{token}.deleting")
        second = self.file(f"scores/20261206-100000-deadbeef/.score.json.{token}.deleting")
        other = self.file(f"score-images/.private.png.{token}.deleting")
        self.assertEqual(self.storage.execute(self.storage.plan(["scores"])), (2, 0))
        self.assertFalse(first.exists())
        self.assertFalse(second.exists())
        self.assertTrue(other.exists())
