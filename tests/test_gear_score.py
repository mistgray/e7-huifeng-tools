import base64
from io import BytesIO
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import Mock, patch

from PIL import Image, ImageDraw
from PySide6.QtCore import QCoreApplication, QEventLoop, QTimer, QUrl

from app.gear_score import GearScorer
from app.score_archive import read_timestamp
from app.score_history import ScoreHistory
from app.score_recognition import RECOGNITION_VERSION, ScoreRecognizer
from app.storage import LocalStorage


class ScoreRecognizerTests(unittest.TestCase):
    def test_rescaled_and_framed_score_images_keep_partial_results(self):
        reader = ScoreRecognizer.__new__(ScoreRecognizer)
        card = Image.new("RGB", (445, 599), "white")
        drawing = ImageDraw.Draw(card)
        drawing.rounded_rectangle((0, 0, 444, 598), radius=9, outline="#dddddd")
        drawing.rectangle((180, 26, 265, 48), fill="#e65a14")
        screenshot = Image.new("RGB", (485, 619), "white")
        screenshot.paste(card, (20, 10))
        markers = [[], [(485, 442, 80)], [], [], [], []]

        with TemporaryDirectory() as directory:
            path = Path(directory) / "score.png"
            for image in (card, screenshot):
                with (
                    self.subTest(size=image.size),
                    patch.object(reader, "_read", return_value=("百里战力v5.0", 0.99)),
                    patch.object(reader, "_read_digits", side_effect=[(1250, True), (210, True)]),
                    patch.object(reader, "_read_chart_scale", return_value=None),
                    patch("app.score_recognition._axis_markers", return_value=markers),
                ):
                    image.save(path)
                    self.assertEqual(reader.read_score(path), {
                        "values": {"total": 1250}, "candidates": {"speed": 210}, "issue": "chart_scale",
                    })

    def test_similar_size_and_color_need_matching_score_title(self):
        reader = ScoreRecognizer.__new__(ScoreRecognizer)
        image = Image.new("RGB", (890, 1197), "white")
        ImageDraw.Draw(image).rectangle((320, 50, 570, 105), fill="#e65a14")
        with (
            TemporaryDirectory() as directory,
            patch.object(reader, "_read", return_value=("10000", 0.99)),
            patch.object(reader, "_read_digits") as read_digits,
        ):
            path = Path(directory) / "unrelated.png"
            image.save(path)
            self.assertEqual(reader.read_score(path), {"values": {}, "candidates": {}, "issue": "layout"})
            read_digits.assert_not_called()


class GearScorerTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.app = QCoreApplication.instance() or QCoreApplication([])

    def test_consecutive_readings_share_refresh_and_axis_edits_keep_trend(self):
        with TemporaryDirectory() as directory:
            history = ScoreHistory(Path(directory) / "scores")
            image = BytesIO()
            Image.new("RGB", (40, 54), "white").save(image, "PNG")
            keys = [history.archive.save(image.getvalue(), {"scoreDate": f"2026-04-0{i}"})[0]
                    for i in (1, 2)]
            history.prepare()
            updated = Mock()
            history.pointsChanged.connect(updated)
            for index, key in enumerate(keys):
                history._active = key
                history._pending.pop(key)
                history._apply_reading(key, {"values": {"total": 500 + index}, "candidates": {}}, False)
                self.assertEqual(updated.call_count, index)
            self.assertFalse(history._publish_timer.isActive())
            self.assertEqual(len(history.trendPoints), 2)
            self.assertEqual(history.visibleRecord("")["id"], keys[1])
            self.assertEqual(history.updateScores(keys[1], {"tank": "123"}), "")
            self.assertEqual(history.visibleRecord(keys[1])["scores"]["values"]["tank"], 123)
            updated.assert_called_once()
            self.assertEqual(history.updateScores(keys[1], {"total": "700"}), "")
            self.assertEqual(updated.call_count, 2)
            self.assertEqual(history.trendPoints[-1]["value"], 700)

    def test_restore_initial_scores_survives_reopen_without_changing_classification(self):
        with TemporaryDirectory() as directory, BytesIO() as image:
            root = Path(directory) / "scores"
            history = ScoreHistory(root)
            Image.new("RGB", (40, 54), "white").save(image, "PNG")
            key = history.archive.save(image.getvalue(), {"scoreDate": "2026-04-02"})[0]
            history.prepare()
            history._active = key
            history._pending.pop(key)
            history._apply_reading(key, {"values": {"total": 510}, "candidates": {"speed": 99},
                                         "issue": "chart_scale"}, False)
            self.assertEqual(history.updateLocalRecord(key, {"total": "600", "speed": "90"},
                                                       "2026-5-3", "2", "朋友"), "")
            self.assertEqual(history.updateScores(key, {"total": "800"}), "")
            self.assertEqual(history.trendPoints[0]["value"], 800)
            self.assertEqual(history.updateScores(key, {}, True), "")
            reopened = ScoreHistory(root)
            reopened.prepare()
            record = reopened.visibleRecord(key)
            self.assertEqual((record["localPrefix"], record["localDate"], record["localOrder"]),
                             ("朋友", "2026-05-03", "2"))
            self.assertEqual(reopened.trendPoints[0]["value"], 510)
            self.assertEqual(record["scores"]["candidates"], {"speed": 99})
            self.assertEqual(record["scores"]["recognitionIssue"], "chart_scale")
            self.assertFalse(record["scores"]["edited"])

    def test_previously_edited_record_cannot_invent_initial_scores(self):
        with TemporaryDirectory() as directory, BytesIO() as image:
            history = ScoreHistory(Path(directory) / "scores")
            Image.new("RGB", (40, 54), "white").save(image, "PNG")
            key = history.archive.save(image.getvalue(), {"scoreDate": "2026-05-01", "scores": {
                "values": {"total": 700}, "edited": ["total"], "recognized": True,
                "recognitionVersion": RECOGNITION_VERSION}})[0]
            history.prepare()
            self.assertEqual(history.updateScores(key, {"total": "710"}), "")
            self.assertFalse(history.visibleRecord(key)["initialFields"])
            self.assertTrue(history.updateScores(key, {}, True))
            self.assertEqual(history.trendPoints[0]["value"], 710)

    def test_score_folders_persist_filter_and_preserve_manual_assignments(self):
        with TemporaryDirectory() as directory, BytesIO() as buffer:
            root = Path(directory) / "scores"
            history = ScoreHistory(root)
            Image.new("RGB", (40, 54), "white").save(buffer, format="PNG")
            keys = []
            for number, prefix in enumerate(("朋友 A", "朋友 A", "自己"), 1):
                key, _, _ = history.archive.save(buffer.getvalue(), {
                    "scoreDate": f"2026-04-0{number}", "scorePrefix": prefix,
                    "scores": {"values": {"total": 400 + number}, "recognized": True,
                               "recognitionVersion": RECOGNITION_VERSION},
                })
                keys.append(key)
            history.prepare()
            self.assertEqual(history.state["folders"], [])
            self.assertEqual(history.scoreSummary(keys[1])["comparison"]["totalChange"], 1)
            self.assertNotIn("comparison", history.scoreSummary(keys[2]))
            paths = {record["id"]: record["imageUrl"] for record in history.state["records"]}
            self.assertEqual(history.createScoreFolder("手动归类", keys[0]), "")
            first = history.state["folders"][0]["id"]
            plan = history.previewPrefixFolders()["groups"]
            self.assertEqual({key for group in plan for key in group["records"]}, set(keys[1:]))
            self.assertEqual(history.organizeScoreFolders(plan), "")
            second = next(folder["id"] for folder in history.state["folders"] if folder["name"] == "朋友 A")
            self.assertEqual(history.reorderScoreFolder(second, first, False), "")
            self.assertEqual(history.renameScoreFolder(second, "朋友的新名字"), "")
            self.assertEqual(history.showFolder(second), "")
            self.assertEqual(history.scoreSummary("")["id"], keys[2])
            self.assertNotIn("comparison", history.scoreSummary(keys[1]))
            self.assertEqual([record["id"] for record in history.state["records"]], [keys[1]])
            self.assertEqual([point["id"] for point in history.state["points"]], [keys[1]])
            reopened = ScoreHistory(root)
            reopened.prepare()
            self.assertEqual(reopened.state["folders"][0]["name"], "朋友的新名字")
            self.assertEqual({record["id"]: record["imageUrl"] for record in reopened.state["records"]}, paths)
            self.assertEqual(reopened.removeScoreFolder(first), "")
            self.assertEqual(reopened.showFolder("unfiled"), "")
            self.assertEqual([record["id"] for record in reopened.state["records"]], [keys[0]])

    def test_gear_data_time_orders_history_and_can_be_changed_without_changing_generated_time(self):
        with TemporaryDirectory() as directory, BytesIO() as buffer:
            root = Path(directory)
            scorer = GearScorer(root, Mock())
            scorer._source = root / "gear.txt"
            scorer._gear_time = "2026-04-03T09:15:23+08:00"
            Image.new("RGB", (40, 54), "white").save(buffer, format="PNG")
            image = base64.b64encode(buffer.getvalue()).decode("ascii")
            result = scorer._save_result({"image": image})
            history = scorer.history
            history.prepare()
            key = result["id"]
            self.assertEqual(result["displayTime"], "2026-04-03 09:15")
            self.assertNotEqual(result["createdAt"], result["gearDataAt"])
            self.assertTrue(history.updateGearRecord(key, {"total": "450"}, "2026-4-31 19:30"))
            self.assertEqual(history.updateGearRecord(key, {"total": "450"}, "2026-4-4 19:30"), "")
            updated = history.state["records"][0]
            self.assertTrue(updated["isGearScore"])
            self.assertFalse(updated["isLocal"])
            self.assertEqual(updated["createdAt"], result["createdAt"])
            self.assertEqual(updated["gearTime"], "2026-04-04 19:30")
            self.assertEqual(history.state["points"][0]["when"], read_timestamp(updated["gearDataAt"]).timestamp())
            self.assertEqual(history.updateGearRecord(key, {}, ""), "")
            self.assertEqual(history.state["points"][0]["when"], read_timestamp(result["createdAt"]).timestamp())

    def test_local_record_edit_updates_order_and_trend_and_keeps_unreviewed_candidates(self):
        with TemporaryDirectory() as directory:
            data = Path(directory)
            scorer = GearScorer(data, Mock())
            history = scorer.history
            with BytesIO() as buffer:
                Image.new("RGB", (40, 54), "white").save(buffer, format="PNG")
                image = buffer.getvalue()
            scores = {"values": {"total": 420}, "candidates": {"speed": 50}, "recognized": True,
                      "recognitionVersion": RECOGNITION_VERSION}
            local, _, _ = history.archive.save(image, {"scoreDate": "2026-04", "scores": scores}, preferred=2)
            online, _, _ = history.archive.save(image, {"createdAt": "2026-04-30T12:00:00+08:00", "scores": scores})
            history.prepare()
            before = {entry["id"]: entry for entry in history.state["records"]}
            self.assertTrue(before[local]["isLocal"])
            self.assertEqual(before[local]["localOrder"], "2")
            self.assertFalse(before[online]["isLocal"])
            self.assertTrue(history.updateLocalRecord(online, {}, "2026-5-4", "7"))
            self.assertTrue(history.updateLocalRecord(local, {"total": "460"}, "2026-2-29", "7"))
            self.assertTrue(history.updateLocalRecord(local, {}, "2026-5-4", "00"))
            self.assertEqual(history.state["points"][0]["value"], 420)

            self.assertEqual(history.updateLocalRecord(local, {}, "2026-5-4", "7", "朋友 A"), "")
            current = history.state["records"][0]
            self.assertEqual((current["id"], current["displayTime"]), (local, "朋友 A · 2026-05-04 · 07"))
            self.assertEqual((current["localDate"], current["localOrder"]), ("2026-05-04", "7"))
            self.assertEqual(current["imageUrl"], before[local]["imageUrl"])
            self.assertEqual(current["scores"]["candidates"], {"speed": 50})
            self.assertEqual(history.state["points"][-1]["id"], local)
            self.assertIn("朋友 A", history.state["points"][-1]["label"])
            self.assertEqual(scorer.state["result"]["id"], local)

            self.assertEqual(history.updateLocalRecord(local, {"total": "460"}, "2026-5", ""), "")
            reopened = ScoreHistory(history.root)
            reopened.prepare()
            current = reopened.state["records"][0]
            self.assertEqual((current["localDate"], current["localOrder"], current["scoreText"]),
                             ("2026-05", "", "460"))
            self.assertEqual(current["localPrefix"], "朋友 A")

    def test_saves_original_format_and_recovers_latest_result(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            scorer = GearScorer(root, Mock())
            scorer._source = root / "gear.txt"
            scorer._count = 24
            scorer._phase = "scoring"
            scorer._job = 2
            with BytesIO() as buffer:
                Image.new("RGB", (40, 54), "white").save(buffer, format="JPEG")
                original = buffer.getvalue()
            code = "gs-" + "a" * 32
            response = json.dumps({"image": base64.b64encode(original).decode("ascii"), "code": code})

            scorer._on_probe(1, response)
            self.assertEqual(scorer.state["phase"], "scoring")
            scorer._on_probe(2, response)

            self.assertEqual(scorer.state["phase"], "saved")
            result = scorer.state["result"]
            image = Path(result["imageUrl"].toLocalFile())
            self.assertEqual(image.suffix, ".jpg")
            self.assertEqual(image.read_bytes(), original)
            self.assertEqual(result["code"], code)
            self.assertEqual(GearScorer(root, Mock()).state["result"], result)

    def test_current_gear_result_survives_opening_newer_history(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            scorer = GearScorer(root, Mock())
            with BytesIO() as buffer:
                Image.new("RGB", (40, 54), "white").save(buffer, format="PNG")
                image = buffer.getvalue()
            newer, _, _ = scorer.history.archive.save(image, {
                "scoreDate": "2026-05-01", "scores": {"values": {"total": 500},
                "recognized": True, "recognitionVersion": RECOGNITION_VERSION},
            })
            scorer._source = root / "gear.txt"
            scorer._gear_time = "2026-01-01T12:00:00+08:00"
            scorer._phase = "scoring"
            scorer._on_probe(0, {"image": base64.b64encode(image).decode("ascii")})
            current = scorer.state["result"]["id"]
            self.assertNotEqual(current, newer)
            scorer.history.prepare()
            self.assertEqual(scorer.history.state["records"][0]["id"], newer)
            self.assertEqual(scorer.history.scoreSummary("")["id"], newer)
            self.assertEqual(scorer.history.scoreSummary(current)["id"], current)
            self.assertNotIn("comparison", scorer.history.scoreSummary(current))
            self.assertEqual(scorer.state["result"]["id"], current)
            self.assertEqual(scorer.history.updateGearRecord(current, {}, "2026-01-02 12:00"), "")
            self.assertEqual(scorer.state["result"]["displayTime"], "2026-01-02 12:00")
            self.assertEqual(GearScorer(root, Mock()).state["result"]["id"], newer)

    def test_invalid_image_can_be_retried_without_creating_a_record(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            scorer = GearScorer(root, Mock())
            scorer._source = root / "gear.txt"
            scorer._phase = "scoring"

            scorer._on_probe(0, json.dumps({"image": "not-an-image"}))

            self.assertEqual(scorer.state["phase"], "failed")
            self.assertTrue(scorer.state["retry"])
            self.assertFalse((root / "scores").exists())
            scorer.dismissRetry()
            self.assertFalse(scorer.state["retry"])
            self.assertEqual(scorer.state["phase"], "idle")

    def test_history_backfills_local_scores_and_keeps_manual_edits(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            scorer = GearScorer(root, Mock())
            scorer._source = root / "gear.txt"
            with BytesIO() as buffer:
                Image.new("RGB", (40, 54), "white").save(buffer, format="PNG")
                original = buffer.getvalue()
            result = scorer._save_result({"image": base64.b64encode(original).decode("ascii")})
            key = result["id"]
            saved = root / "scores" / key / "score.json"
            metadata = json.loads(saved.read_text(encoding="utf-8"))
            metadata["scores"] = {"recognized": True, "values": {}, "recognitionVersion": RECOGNITION_VERSION - 1}
            saved.write_text(json.dumps(metadata), encoding="utf-8")
            history = scorer.history
            history.prepare()
            self.assertTrue(history.state["records"][0]["reading"])
            self.assertEqual(history.updateScores(key, {"total": "456", "tank": "0"}), "")
            self.assertTrue(history.updateScores(key, {"total": "uncertain"}))

            loop = QEventLoop()
            timeout = QTimer(loop, interval=3000, singleShot=True)
            timeout.timeout.connect(loop.quit)

            def finish_after_read():
                if not history.state["records"][0]["reading"]:
                    loop.quit()

            history.changed.connect(finish_after_read)
            with patch("app.score_history.ScoreRecognizer") as recognizer:
                recognizer.return_value.read_score.return_value = {
                    "values": {"total": 450, "tank": 20, "speed": 41},
                    "candidates": {"bruiser": 39, "tank": 20},
                    "issue": "chart_scale",
                }
                timeout.start()
                loop.exec()

            scores = json.loads(saved.read_text(encoding="utf-8"))["scores"]
            self.assertEqual(scores["values"], {"total": 456, "speed": 41, "tank": 0})
            self.assertEqual(scores["edited"], ["total", "tank"])
            self.assertEqual(scores["candidates"], {"bruiser": 39})
            self.assertEqual(scores["recognitionIssue"], "chart_scale")
            self.assertEqual(history.state["points"][0]["value"], 456)
            self.assertEqual(history.state["records"][0]["unknownCount"], 4)
            self.assertIn("刻度", history.state["records"][0]["recognitionHint"])
            bruiser = next(field for field in history.state["records"][0]["fields"] if field["key"] == "bruiser")
            self.assertEqual(bruiser["candidate"], "39")
            self.assertFalse(bruiser["known"])
            self.assertEqual(history.updateScores(key, {"bruiser": "39"}), "")
            self.assertEqual(history.state["records"][0]["unknownCount"], 3)

            reopened = GearScorer(root, Mock())
            new_history = reopened.history
            new_history.prepare()
            self.assertFalse(new_history.state["records"][0]["reading"])
            destination = root / "copy.png"
            self.assertEqual(history.saveImage(key, QUrl.fromLocalFile(str(destination))), "")
            self.assertEqual(destination.read_bytes(), original)

    def test_comparison_uses_reviewed_values_and_persists_one_baseline(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            scores = root / "scores"
            baseline = "20261220-140000-aaaaaaaa"
            latest = "20261201-140000-bbbbbbbb"
            for key, when, values in (
                (baseline, "2026-11-10T12:00:00+08:00", {"total": 400, "output": 120, "opener": 30, "tank": 310}),
                (latest, "2026-12-03T14:00:00+08:00", {"total": 585, "output": 162, "opener": 22}),
            ):
                record = scores / key
                record.mkdir(parents=True)
                (record / "score.jpg").write_bytes(b"score image")
                (record / "score.json").write_text(json.dumps({
                    "image": "score.jpg", "createdAt": when,
                    "scores": {"recognized": True, "values": values},
                }), encoding="utf-8")

            history = ScoreHistory(scores)
            history.prepare()
            self.assertEqual(history.state["comparison"], {})
            self.assertEqual(history.setBaseline(baseline), "")
            comparison = history.state["comparison"]
            self.assertEqual(comparison["latest"]["id"], latest)
            self.assertEqual(comparison["elapsed"], "23 天")
            self.assertEqual(comparison["totalChange"], 185)
            self.assertEqual(comparison["bestLabels"], "输出")
            self.assertEqual(comparison["bestChange"], 42)
            self.assertEqual(comparison["openerChange"], -8)
            self.assertEqual([entry["id"] for entry in history.state["records"] if entry["isBaseline"]], [baseline])

            reopened = ScoreHistory(scores)
            reopened.prepare()
            self.assertEqual(reopened.state["baselineId"], baseline)
            self.assertEqual(reopened.updateScores(latest, {"total": "", "opener": "85"}), "")
            self.assertIsNone(reopened.state["comparison"]["totalChange"])
            self.assertEqual(reopened.state["comparison"]["bestLabels"], "一速")
            self.assertEqual(reopened.state["comparison"]["bestChange"], 55)
            self.assertEqual(reopened.setBaseline(latest), "")
            self.assertTrue(reopened.state["comparison"]["waiting"])
            self.assertEqual(reopened.setBaseline(""), "")
            self.assertEqual(reopened.state["comparison"], {})

            self.assertEqual(reopened.setBaseline(baseline), "")
            storage = LocalStorage(root, "")
            plan = storage.plan(["scores"], score_id=baseline)
            self.assertEqual(storage.execute(plan), (2, 0))
            reopened.refresh()
            self.assertEqual(reopened.state["baselineId"], "")
            self.assertEqual(reopened.state["comparison"], {})
            self.assertEqual(json.loads((scores / "baseline.json").read_text(encoding="utf-8")), "")

    def test_batch_stop_or_failure_does_not_offer_to_retry_only_last_file(self):
        with TemporaryDirectory() as directory:
            scorer = GearScorer(Path(directory), Mock())
            scorer._available = True
            urls = [QUrl.fromLocalFile(str(Path(directory) / f"{n}.txt")) for n in range(2)]
            for cancel in (True, False):
                self.assertTrue(scorer.startBatch(urls))
                if cancel:
                    scorer.cancel()
                else:
                    scorer._advance_batch()
                    scorer._advance_batch()
                self.assertFalse(scorer.busy)
                self.assertTrue(scorer.state["batchStopped"])
                self.assertFalse(scorer.state["retry"])
                self.assertFalse(scorer.retry())
                scorer.dismissRetry()
                self.assertFalse(scorer.state["batchStopped"])

    def test_batch_scores_in_order_and_reports_partial_failure_once(self):
        with TemporaryDirectory() as directory:
            scorer = GearScorer(Path(directory), Mock())
            scorer._available = True
            urls = [QUrl.fromLocalFile(str(Path(directory) / f"{index}.txt")) for index in range(3)]
            loop = QEventLoop()
            completed = Mock(side_effect=loop.quit)
            attention = Mock()
            scorer.completed.connect(completed)
            scorer.attentionRequested.connect(attention)
            started = []

            def run_one(url):
                index = len(started)
                started.append(url)
                scorer._phase = "scoring"
                phase = "failed" if index == 1 else "saved"
                QTimer.singleShot(0, scorer, lambda: scorer._finish(phase, phase))
                return True

            with patch.object(scorer, "_start", side_effect=run_one):
                self.assertTrue(scorer.startBatch(urls))
                self.assertFalse(scorer.startBatch(urls))
                QTimer.singleShot(2000, loop, loop.quit)
                loop.exec()
            self.assertEqual(started, urls)
            completed.assert_called_once()
            attention.assert_called_once_with("批量评分结束，成功 2 份，未完成 1 份。")
            self.assertFalse(scorer.busy)
            self.assertIn("成功 2 份，未完成 1 份", scorer.state["detail"])
