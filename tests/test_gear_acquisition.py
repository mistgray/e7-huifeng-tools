import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import Mock, patch

from app.bookmarks import acquire_device_task_lock
from app.gear_acquisition import GearScanWorker
from bot.fribbels import GearExportPending, GearExportUnavailable, GearScanStage, PendingGearExport


class GearScanWorkerTests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.data = Path(directory.name)
        self.worker = GearScanWorker({"mumu_index": 7}, "unused-test", self.data)

    def test_scan_uses_the_bookmark_task_lock(self):
        bookmark_lock = acquire_device_task_lock(self.data / "bookmarks")
        try:
            with patch("app.gear_acquisition.scan_equipment") as scan:
                self.worker.run()
            scan.assert_not_called()
            self.assertEqual(self.worker.result["outcome"], "failed")
            self.assertIn("MuMu", self.worker.result["detail"])
        finally:
            bookmark_lock.unlock()

    def test_success_keeps_a_new_export_and_log_together(self):
        stages = []
        self.worker.updated.connect(stages.append)

        def fake_scan(config, executable, stop, log, *, progress, output_directory):
            self.assertEqual(config["mumu_index"], 7)
            progress(GearScanStage.SAVING)
            log("正在测试保存")
            destination = output_directory / "gear.txt"
            destination.write_text(json.dumps({"items": [{"gear": "Weapon", "main": {}, "substats": []}]}))
            return destination, 1

        with patch("app.gear_acquisition.scan_equipment", side_effect=fake_scan):
            self.worker.run()
        result = self.worker.result
        self.assertEqual(result["outcome"], "saved")
        export, log = Path(result["path"]), Path(result["logPath"])
        self.assertEqual(export.parent, log.parent)
        self.assertEqual(export.parent.parent, self.data / "equipment")
        self.assertIn("正在测试保存", log.read_text(encoding="utf-8"))
        self.assertEqual(stages[-1]["step"], 5)
        lock = acquire_device_task_lock(self.data / "bookmarks")
        lock.unlock()

    def test_resume_uses_same_task_directory_without_rescanning(self):
        scanner = Mock()

        def pause(config, executable, stop, log, *, progress, output_directory):
            progress(GearScanStage.SAVING)
            raise GearExportPending(PendingGearExport(scanner, output_directory), "等待结果超时")

        with patch("app.gear_acquisition.scan_equipment", side_effect=pause) as scan:
            self.worker.run()
            self.assertEqual(self.worker.result["outcome"], "pending")
            pending = self.worker.pending_export

            def produce(path, *, resume):
                self.assertTrue(resume)
                self.assertEqual(path.parent, pending.directory)
                path.write_text("test output", encoding="utf-8")
                return 1

            scanner.export.side_effect = produce
            resumed = GearScanWorker({}, "", self.data, pending_export=pending)
            resumed.run()
            scan.assert_called_once()

        self.assertEqual(resumed.result["outcome"], "saved")
        self.assertEqual(resumed.result["logPath"], self.worker.result["logPath"])
        self.assertIsNone(resumed.pending_export)

    def test_resume_drops_unavailable_results(self):
        scanner = Mock()
        scanner.export.side_effect = GearExportUnavailable("原扫描对应的 Fribbels 窗口已关闭。")
        worker = GearScanWorker({}, "", self.data, pending_export=PendingGearExport(scanner, self.data))
        worker.run()
        self.assertIsNone(worker.pending_export)
        self.assertEqual(worker.result["status"], "无法继续导出")
        self.assertEqual(worker.result["outcome"], "failed")
