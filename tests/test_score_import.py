from datetime import datetime
import json
import os
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from PIL import Image

from app.score_archive import ScoreArchive, date_from_name, normalized_date, read_record, score_sort_key
from app.score_import import _planned_orders, _preview, _save_batch
from app.storage import LocalStorage


class ScoreImportTests(unittest.TestCase):
    def test_filename_prefix_and_optional_number_keep_legacy_examples(self):
        self.assertEqual(date_from_name(Path("2026-4-4.jpg")), ("2026-04-04", "", ""))
        self.assertEqual(date_from_name(Path("score-2026-4_2.png")), ("2026-04", "02", ""))
        self.assertEqual(date_from_name(Path("朋友 A_2026-4_2.png")), ("2026-04", "02", "朋友 A"))
        self.assertEqual(date_from_name(Path("nika百里11.16.png")), ("", "", ""))

    def test_order_prompts_are_scoped_to_prefix_date_precision_and_selected_rows(self):
        existing = {"2026-04/朋友a": {"size": 1, "numbers": [1]}}
        base = {"kind": "image", "date": "2026-4", "prefix": "朋友A"}
        rows = [{**base, "order": "1"}, {**base, "order": ""}, {**base, "prefix": "自己"},
                {**base, "date": "2026-4-1"}, {**base, "selected": False}]
        same, blank, own, daily, skipped = _planned_orders(rows, existing)
        self.assertTrue(same["conflict"] and same["prompt"])
        self.assertTrue(blank["prompt"] and blank["missing"])
        self.assertFalse(own["prompt"])
        self.assertFalse(daily["prompt"])
        self.assertEqual(skipped, {})
        explicit = _planned_orders([{**base, "order": "2"}, {**base, "order": "3"}], existing)
        self.assertFalse(any(row["prompt"] for row in explicit))
        earlier_unnumbered = {"2026-04/朋友a": {"size": 1, "numbers": []}}
        self.assertTrue(_planned_orders([base], earlier_unnumbered)[0]["missing"])
        self.assertFalse(_planned_orders([{**base, "order": "1"}], earlier_unnumbered)[0]["conflict"])

    def test_duplicate_order_is_rechecked_on_save_and_prefixes_can_reuse_numbers(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            sources = root / "images"
            sources.mkdir()
            for filename, color in (("朋友A_2026-4_1.png", "red"), ("自己_2026-4_1.png", "green"),
                                    ("朋友A_2026-4_01.png", "blue")):
                Image.new("RGB", (30, 40), color).save(sources / filename)
            to_import = {entry["name"]: entry for entry in _preview(root, sources, True)["rows"]}
            result = _save_batch(root, [to_import["朋友A_2026-4_1.png"], to_import["自己_2026-4_1.png"]])
            self.assertEqual(result["images"], 2)
            collision = to_import["朋友A_2026-4_01.png"]
            self.assertIn("已被占用", _save_batch(root, [collision])["error"])
            missing = _save_batch(root, [dict(collision, order=None, draftIndex=5)])
            self.assertEqual((missing["issue"]["index"], missing["issue"]["field"]), (5, "order"))
            self.assertEqual(_save_batch(root, [dict(collision, order=2)])["images"], 1)
            records = list(ScoreArchive(root / "scores").records())
            self.assertEqual({(entry["scorePrefix"], entry["sequence"]) for _, (entry, _) in records},
                             {("朋友A", 1), ("朋友A", 2), ("自己", 1)})
            self.assertEqual(len({image for _, (_, image) in records}), 3)

    def test_gear_import_uses_original_mtime_on_copy_and_duplicate_submission(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            content = json.dumps({"items": [{"gear": "Weapon", "main": {}, "substats": []}]})
            for number, day in enumerate((4, 5)):
                source = root / f"gear{number}.txt"
                source.write_text(content, encoding="utf-8")
                when = datetime(2026, 4, day, 18, 25).astimezone()
                os.utime(source, (when.timestamp(), when.timestamp()))
                result = _save_batch(root / "data", _preview(root / "data", source, False)["rows"])
                copied = Path(result["gearUrls"][0].toLocalFile())
                self.assertEqual(result["gearTimes"], [when.isoformat(timespec="seconds")])
                self.assertEqual(copied.stat().st_mtime, datetime(2026, 4, 4, 18, 25).timestamp())

    def test_mixed_folder_import_keeps_source_and_orders_by_score_date(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / "source"
            nested = source / "exports"
            nested.mkdir(parents=True)
            data = root / "data"
            image = source / "2026-11-4_1.png"
            Image.new("RGB", (30, 40), "red").save(image)
            Image.new("RGB", (30, 40), "green").save(source / "rename-me.png")
            (source / "duplicate.png").write_bytes(image.read_bytes())
            gear = nested / "my-equipment.json"
            gear.write_text(json.dumps({"items": [{"gear": "Weapon", "main": {}, "substats": []}]}),
                            encoding="utf-8")
            draft = _preview(data, source, True)
            self.assertEqual(draft["skipped"], 1)
            self.assertEqual(len(draft["rows"]), 3)
            for row in draft["rows"]:
                row["order"] = int(row["order"]) if row["order"] else None
                if row["name"] == "rename-me.png":
                    row["date"] = "2026-10"
                    row["order"] = 2
            result = _save_batch(data, draft["rows"])
            self.assertEqual((result["images"], result["gears"], result["failures"]), (2, 1, []))
            self.assertEqual(Path(result["gearUrls"][0].toLocalFile()).read_bytes(), gear.read_bytes())
            archive = ScoreArchive(data / "scores")
            self.assertEqual((archive.gallery / "2026-11-04_01.png").read_bytes(), image.read_bytes())
            self.assertTrue((archive.gallery / "2026-10_02.png").is_file())

            records = sorted(archive.records(), key=lambda row: score_sort_key(row[1][0], row[0]))
            self.assertEqual([row[1][0]["scoreDate"] for row in records], ["2026-10", "2026-11-04"])
            self.assertTrue(image.is_file())
            self.assertTrue(gear.is_file())
            self.assertEqual(_save_batch(data, draft["rows"])["duplicates"], 3)

    def test_short_month_and_day_normalization_validates_the_calendar(self):
        self.assertEqual(normalized_date("2026-4-4"), "2026-04-04")
        self.assertEqual(normalized_date("2026-4"), "2026-04")
        self.assertEqual(normalized_date("2024-2-29"), "2024-02-29")
        self.assertEqual(normalized_date("2026-2-29"), "")

    def test_migration_keeps_original_bytes_and_scoped_cleanup_uses_gallery_path(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            archive = ScoreArchive(root / "scores")
            key = "20261128-130000-12345678"
            record = archive.root / key
            record.mkdir(parents=True)
            original = record / "score.jpg"
            Image.new("RGB", (30, 40), "blue").save(original)
            content = original.read_bytes()
            (record / "score.json").write_text(json.dumps({
                "createdAt": "2026-11-28T13:00:00+08:00", "image": original.name,
                "scores": {"recognized": True, "values": {"total": 400}},
            }), encoding="utf-8")
            archive.migrate_legacy()
            archive.migrate_legacy()
            metadata, stored = read_record(archive.root, key)
            self.assertEqual(stored, archive.gallery / "2026-11-28_01.jpg")
            self.assertEqual(stored.read_bytes(), content)
            self.assertEqual(metadata["scores"]["values"]["total"], 400)
            self.assertFalse(original.exists())
            unmanaged = archive.gallery / "2026-11-28_02.jpg"
            unmanaged.write_bytes(content)
            storage = LocalStorage(root, "")
            self.assertEqual(storage.execute(storage.plan(["scores"], score_id=key)), (2, 0))
            self.assertFalse(stored.exists())
            self.assertTrue(unmanaged.is_file())
