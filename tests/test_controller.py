import json
from pathlib import Path
import sqlite3
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from PySide6.QtCore import QCoreApplication

from app.controller import DEMO_STEPS, MAX_REFRESH_COUNT, DemoController


class DemoControllerTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.app = QCoreApplication.instance() or QCoreApplication([])

    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.path = Path(directory.name) / "config.json"
        self.controller = DemoController(self.path)

    def tearDown(self):
        self.controller.deleteLater()
        self.app.processEvents()

    def test_stop_freezes_progress_and_adds_one_history_record(self):
        controller = self.controller
        self.assertEqual(len(controller.history), 2)
        self.assertTrue(controller.latestRecord["sample"])
        self.assertTrue(controller.start(100))
        for _ in range(7):
            controller._tick()
        confirmed = controller.run["refreshes"]
        self.assertGreater(confirmed, 0)
        self.assertTrue(controller.stop())
        self.assertEqual(controller.phase, "stopping")
        self.assertFalse(controller.start(30))
        self.assertFalse(controller.stop())
        controller._tick()
        self.assertEqual(controller.run["refreshes"], confirmed)
        self.assertEqual(controller.historyInfo["summary"]["runs"], 0)

        controller._finish_stopping()
        controller._finish_stopping()
        self.assertEqual(controller.phase, "finished")
        self.assertEqual(len(controller.history), 1)
        self.assertEqual(controller.latestRecord["status"], "已停止")
        self.assertEqual(controller.latestRecord["refreshes"], confirmed)
        self.assertEqual(controller.latestRecord["skystones"], confirmed * 3)
        restarted = DemoController(self.path)
        self.assertEqual(restarted.history, controller.history)
        self.assertEqual(restarted.historyInfo["summary"]["runs"], 1)
        self.assertEqual(restarted.historyInfo["summary"]["refreshes"], confirmed)

    def test_complete_target_and_start_another_run(self):
        controller = self.controller
        self.assertFalse(controller.start(0))
        self.assertTrue(controller.start(50))
        self.assertFalse(controller.start(100))
        for _ in range(DEMO_STEPS + 2):
            controller._tick()
        self.assertEqual(controller.latestRecord["status"], "已完成")
        self.assertEqual(controller.latestRecord["refreshes"], 50)
        self.assertEqual(controller.latestRecord["skystones"], 150)
        self.assertTrue(controller.start(30))
        self.assertEqual(controller.run["refreshes"], 0)
        self.assertEqual(controller.latestRecord["refreshes"], 50)

    def test_resume_is_hidden_during_bookmark_runs_and_cleared_for_new_equipment_scan(self):
        controller = self.controller
        old_export = object()
        controller._pending_gear_export = old_export
        self.assertTrue(controller.gearScan["canResume"])

        self.assertTrue(controller.start(30))
        self.assertFalse(controller.gearScan["canResume"])
        self.assertFalse(controller.resumeGearExport())
        self.assertTrue(controller.stop())
        controller._finish_stopping()
        self.assertTrue(controller.gearScan["canResume"])

        executable = self.path.with_name("FribbelsE7Optimizer.exe")
        executable.touch()
        controller._fribbels = str(executable)
        controller._device_index = 0
        controller._device_path = str(self.path.parent)
        with patch("app.controller.GearScanWorker") as worker_type:
            worker = worker_type.return_value
            worker.result = {"outcome": "failed"}
            worker.pending_export = None
            self.assertTrue(controller.startGearScan())
            self.assertIsNone(controller._pending_gear_export)
            controller._gear_finished()
        self.assertFalse(controller.gearScan["canResume"])

    def test_custom_count_validates_and_progresses_on_each_short_run_tick(self):
        controller = self.controller
        for invalid in ("", "0", "-3", "2.5", "abc", str(MAX_REFRESH_COUNT + 1)):
            self.assertEqual(controller.parseRefreshCount(invalid), 0)
        self.assertEqual(controller.parseRefreshCount(" ００３ "), 3)
        self.assertEqual(controller.parseRefreshCount(str(MAX_REFRESH_COUNT)), MAX_REFRESH_COUNT)
        self.assertFalse(controller.start(MAX_REFRESH_COUNT + 1))
        self.assertTrue(controller.start(controller.parseRefreshCount("3")))
        for refreshes in range(1, 4):
            controller._tick()
            self.assertEqual(controller.run["refreshes"], refreshes)
        self.assertEqual(controller.latestRecord["status"], "已完成")
        self.assertEqual(controller.latestRecord["skystones"], 9)

    def test_theme_restores_and_preserves_other_settings(self):
        self.assertEqual(self.controller.theme, "dark")
        self.path.write_text('{"existing": true}', encoding="utf-8")
        original = DemoController(self.path)
        original.setTheme("light")
        self.assertEqual(original.settingsError, "")
        self.assertEqual(
            json.loads(self.path.read_text(encoding="utf-8")),
            {"existing": True, "theme": "light"},
        )
        self.assertEqual(DemoController(self.path).theme, "light")

    def test_failed_history_write_leaves_result_available_until_retry(self):
        controller = self.controller
        self.assertTrue(controller.start(30))
        with patch.object(
            controller._store, "load_page", side_effect=sqlite3.OperationalError("read only")
        ), self.assertLogs(level="WARNING"):
            for _ in range(DEMO_STEPS):
                controller._tick()
        self.assertEqual(controller.latestResult["refreshes"], 30)
        self.assertTrue(controller.historyInfo["pending"])
        self.assertTrue(controller.historyInfo["error"])
        self.assertTrue(DemoController(self.path).latestRecord["sample"])

        controller.showHistoryPage(0)
        controller.showHistoryPage(0)
        self.assertEqual(controller.historyInfo["error"], "")
        self.assertFalse(controller.historyInfo["pending"])
        self.assertEqual(DemoController(self.path).historyInfo["summary"]["runs"], 1)


if __name__ == "__main__":
    unittest.main()
