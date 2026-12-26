import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import Mock, patch

from app.bookmarks import acquire_device_task_lock
from bot.progress import Progress
from app.gear_acquisition import GearScanWorker
from bot.fribbels import GearExportPending, GearExportUnavailable, GearScanStage, PendingGearExport
from bot.title import ServerMaintenance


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

    def test_maintenance_is_reported_instead_of_retrying_or_leaving_pending_export(self):
        message = "第七史诗服务器维护中，请在维护结束后重试。"
        with patch("app.gear_acquisition.scan_equipment", side_effect=ServerMaintenance(message)) as scan:
            self.worker.run()
        scan.assert_called_once()
        self.assertEqual(self.worker.result["detail"], message)
        self.assertIsNone(self.worker.pending_export)

    def test_success_keeps_a_new_export_and_log_together(self):
        stages = []
        live_logs = []
        self.worker.updated.connect(stages.append)
        self.worker.logLine.connect(lambda source, line: live_logs.append((source, line)))

        def fake_scan(config, executable, stop, log, *, progress, on_progress, fribbels_ready, output_directory):
            self.assertEqual(config["mumu_index"], 7)
            progress(GearScanStage.STARTING_SCAN)
            fribbels_ready(Mock(window="123456", window_pid=42))
            on_progress(Progress.DEVICE_START)
            on_progress(Progress.ADB_WAIT)
            on_progress(Progress.SCAN_START)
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
        self.assertIn(("装备获取", "正在测试保存"), live_logs)
        self.assertEqual(export.parent, log.parent)
        self.assertEqual(export.parent.parent, self.data / "equipment")
        self.assertIn("正在测试保存", log.read_text(encoding="utf-8"))
        self.assertIn({"fribbelsWindow": "123456", "fribbelsPid": 42}, stages)
        self.assertIn({"status": "正在启动 MuMu"}, stages)
        self.assertIn({"status": "正在等待 MuMu ADB 就绪"}, stages)
        self.assertIn({"status": "正在启动装备扫描"}, stages)
        self.assertEqual(stages[-1]["step"], 5)
        lock = acquire_device_task_lock(self.data / "bookmarks")
        lock.unlock()

    def test_validation_logs_stage_and_counts_without_values(self):
        from bot.gear_scan import validate_gear_export

        def invalid(*args, progress, **kwargs):
            progress(GearScanStage.SAVING)
            validate_gear_export({"items": [{"gear": "private", "main": {}}, {"gear": "private"}]})

        with patch("app.gear_acquisition.scan_equipment", side_effect=invalid):
            self.worker.run()
        log = Path(self.worker.result["logPath"]).read_text(encoding="utf-8")
        for text in ("仅导出装备", "第 5 步", "main 1", "substats 2"):
            self.assertIn(text, log)
        self.assertNotIn("private", log)

    def test_resume_uses_same_task_directory_without_rescanning(self):
        scanner = Mock(window="123456", window_pid=42)

        def pause(config, executable, stop, log, *, progress, on_progress, fribbels_ready, output_directory):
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
            resumed_updates = []
            resumed.updated.connect(resumed_updates.append)
            resumed.run()
            scan.assert_called_once()

        self.assertEqual(resumed.result["outcome"], "saved")
        self.assertEqual(resumed.result["logPath"], self.worker.result["logPath"])
        self.assertIn({"fribbelsWindow": "123456", "fribbelsPid": 42}, resumed_updates)
        self.assertIsNone(resumed.pending_export)

    def test_resume_drops_unavailable_results(self):
        scanner = Mock()
        scanner.export.side_effect = GearExportUnavailable("原扫描对应的 Fribbels 窗口已关闭。")
        worker = GearScanWorker({}, "", self.data, pending_export=PendingGearExport(scanner, self.data))
        worker.run()
        self.assertIsNone(worker.pending_export)
        self.assertEqual(worker.result["status"], "无法继续导出")
        self.assertEqual(worker.result["outcome"], "failed")

    def test_interrupted_export_ends_task_and_retains_resume_option(self):
        pending = PendingGearExport(Mock(), self.data)

        def interrupted(_config, _executable, stop, _log, **_options):
            stop.set()
            raise GearExportPending(pending, "已取消装备扫描。")

        with patch("app.gear_acquisition.scan_equipment", side_effect=interrupted):
            self.worker.run()
        self.assertIs(self.worker.pending_export, pending)
        self.assertEqual(self.worker.result["status"], "装备导出已中止")
        self.assertEqual(self.worker.result["outcome"], "pending")
        lock = acquire_device_task_lock(self.data / "bookmarks")
        lock.unlock()
