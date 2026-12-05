import json
from pathlib import Path
import sqlite3
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import Mock, patch

from PySide6.QtCore import QCoreApplication, QUrl

from app.controller import DEMO_STEPS, MAX_REFRESH_COUNT, DemoController
from bot.fribbels_environment import COMPONENTS
from bot.fribbels_deploy import managed_fribbels


def ready_environment(executable):
    return {"checkedExecutable": str(executable), "items": [
        {"name": name, "state": "ready", "status": "就绪", "detail": ""} for name in COMPONENTS
    ]}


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
        self.assertEqual(controller.history, [])
        self.assertEqual(controller.latestRecord, {})
        self.assertFalse(controller.historyInfo["includeSimulations"])
        self.assertTrue(controller.historyInfo["includeAbnormal"])
        controller.setHistoryIncludeSimulations(True)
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
        self.assertEqual(controller.latestResult["status"], "已停止")
        self.assertEqual(controller.latestResult["refreshes"], confirmed)
        self.assertEqual(controller.latestResult["skystones"], confirmed * 3)
        restarted = DemoController(self.path)
        restarted.setHistoryIncludeSimulations(True)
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
        self.assertEqual(controller.latestResult["status"], "已完成")
        self.assertEqual(controller.latestResult["refreshes"], 50)
        self.assertEqual(controller.latestResult["skystones"], 150)
        self.assertFalse(controller.historyInfo["includeSimulations"])
        self.assertEqual(controller.latestRecord, {})
        self.assertTrue(controller.start(30))
        self.assertEqual(controller.run["refreshes"], 0)
        self.assertEqual(controller.latestResult["refreshes"], 50)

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
        controller._fribbels_environment = ready_environment(executable)
        controller._fribbels_verified = True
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
        self.assertEqual(controller.latestResult["status"], "已完成")
        self.assertEqual(controller.latestResult["skystones"], 9)

    def test_bookmark_estimate_uses_purchase_counts_and_prices(self):
        self.assertEqual(self.controller.bookmarkEstimate(0), {})
        self.assertEqual(self.controller.bookmarkEstimate(30),
                         {"skystones": 90, "gold": 304800, "bookmarks": 1.2, "medals": 0.3})
        self.assertEqual(self.controller.bookmarkEstimate(100)["gold"], 1016000)

    def test_theme_restores_and_preserves_other_settings(self):
        self.assertEqual(self.controller.theme, "light")
        self.path.write_text('{"existing": true}', encoding="utf-8")
        original = DemoController(self.path)
        original.setTheme("dark")
        self.assertEqual(original.settingsError, "")
        self.assertEqual(
            json.loads(self.path.read_text(encoding="utf-8")),
            {"existing": True, "theme": "dark"},
        )
        self.assertEqual(DemoController(self.path).theme, "dark")

    def test_failed_history_write_leaves_result_available_until_retry(self):
        controller = self.controller
        controller.setHistoryIncludeSimulations(True)
        self.assertTrue(controller.start(30))
        with patch.object(
            controller._store, "load_page", side_effect=sqlite3.OperationalError("read only")
        ), self.assertLogs(level="WARNING"):
            for _ in range(DEMO_STEPS):
                controller._tick()
        self.assertEqual(controller.latestResult["refreshes"], 30)
        self.assertTrue(controller.historyInfo["pending"])
        self.assertTrue(controller.historyInfo["error"])
        restarted = DemoController(self.path)
        restarted.setHistoryIncludeSimulations(True)
        self.assertEqual(restarted.history, [])

        controller.showHistoryPage(0)
        controller.showHistoryPage(0)
        self.assertEqual(controller.historyInfo["error"], "")
        self.assertFalse(controller.historyInfo["pending"])
        restarted.showHistoryPage(0)
        self.assertEqual(restarted.historyInfo["summary"]["runs"], 1)

    def test_saved_legacy_mumu_default_is_available_without_rechecking(self):
        directory = str(self.path.parent)
        self.path.write_text(json.dumps({"mumu_dir": directory, "mumu_index": 3}), encoding="utf-8")
        with patch("app.controller.DeviceQuery") as query, patch("app.controller.BookmarkWorker") as worker_type:
            restarted = DemoController(self.path)
            self.assertEqual(restarted.deviceInfo["selectedLabel"], "实例 3")
            self.assertTrue(restarted.startBookmarks(30, True))
            query.assert_not_called()
            request = worker_type.call_args.args[0]
            self.assertEqual((request.directory, request.index), (directory, 3))

    def test_devices_and_fribbels_are_saved_without_starting_a_task(self):
        devices = [{"index": 0, "label": "实例甲"}, {"index": 2, "label": "实例乙"}]
        directory = str(self.path.parent)
        executable = self.path.with_name("FribbelsE7Optimizer.exe")
        executable.touch()
        with patch("app.controller.DeviceQuery") as query_type:
            self.controller.discoverDevices()
            query_type.return_value.result = {"directory": directory, "choices": devices}
            self.controller._devices_ready()
        self.controller.selectDevice(2)
        self.controller.chooseFribbels(QUrl.fromLocalFile(str(executable)))
        restarted = DemoController(self.path)
        self.assertEqual(restarted.deviceInfo["selected"], 2)
        self.assertEqual(restarted.deviceInfo["choices"], devices)
        self.assertEqual(Path(restarted.gearSettings["executable"]), executable)

    def test_environment_check_can_use_detected_fribbels_without_installing_anything(self):
        executable = self.path.with_name("FribbelsE7Optimizer.exe")
        executable.touch()
        checks = [{"name": "Fribbels", "state": "ready", "status": "已找到", "detail": ""}]
        with patch("app.controller.FribbelsEnvironmentCheck") as check_type:
            self.controller.checkFribbelsEnvironment()
            self.assertTrue(self.controller.fribbelsEnvironment["checking"])
            check_type.return_value.result = {"items": checks, "checkedExecutable": str(executable)}
            check_type.return_value.cached_installers = {"Npcap": "npcap-1.90.exe"}
            check_type.return_value.stop_event.is_set.return_value = False
            self.controller._fribbels_environment_ready()
        self.assertFalse(self.controller.fribbelsEnvironment["checking"])
        self.assertEqual(self.controller.fribbelsInstallers.state["components"]["Npcap"]["phase"], "ready")
        self.assertEqual(self.controller.gearSettings["executable"], "")
        self.controller.useDetectedFribbels()
        self.assertEqual(self.controller.fribbelsEnvironment["items"], checks)
        self.assertEqual(Path(self.controller.gearSettings["executable"]), executable)

    def test_managed_path_is_filled_and_saved_snapshot_only_opens_gate_after_recheck(self):
        program = managed_fribbels(self.path.parent / "data")
        program.parent.mkdir(parents=True)
        program.touch()
        with patch.object(self.controller, "checkFribbelsEnvironment"):
            self.controller._fribbels_installation_finished("Fribbels", str(program), False)
        self.assertEqual(Path(self.controller.gearSettings["executable"]), program)
        self.assertTrue(json.loads(self.path.read_text(encoding="utf-8"))["fribbels_managed"])
        with patch("app.controller.FribbelsEnvironmentCheck") as worker:
            worker.return_value.result = ready_environment(program)
            worker.return_value.cached_installers = None
            worker.return_value.stop_event.is_set.return_value = False
            self.controller.checkFribbelsEnvironment()
            self.controller._fribbels_environment_ready()
            self.assertTrue(self.controller.fribbelsEnvironment["ready"])
            reopened = DemoController(self.path)
            reopened._device_path = str(self.path.parent)
            reopened._device_index = 0
            self.assertEqual(len(reopened.fribbelsEnvironment["items"]), 4)
            self.assertFalse(reopened.startGearScan())
            reopened.checkFribbelsEnvironment()
            self.assertFalse(reopened.startGearScan())
            reopened._fribbels_environment_ready()
        with patch.object(reopened, "_run_gear_worker", return_value=True), patch("app.controller.GearScanWorker"):
            self.assertTrue(reopened.startGearScan())
            reopened._fribbels_environment["items"][-1]["state"] = "warning"
            self.assertFalse(reopened.startGearScan())

    def test_default_fribbels_lookup_keeps_external_path_until_managed_install_is_complete(self):
        external = self.path.with_name("FribbelsE7Optimizer.exe")
        external.touch()
        self.controller.chooseFribbels(QUrl.fromLocalFile(str(external)))
        program = managed_fribbels(self.path.parent / "data")
        program.parent.mkdir(parents=True)
        program.touch()
        with patch.object(self.controller, "checkFribbelsEnvironment") as check:
            self.assertFalse(self.controller.findManagedFribbels())
            self.assertEqual(Path(self.controller.gearSettings["executable"]), external)
            for name in ("resources/app.asar", "data/jar/backend.jar", "data/py/scanner.py"):
                file = program.parent / name
                file.parent.mkdir(parents=True, exist_ok=True)
                file.touch()
            self.assertTrue(self.controller.findManagedFribbels())
        check.assert_called_once()
        self.assertEqual(Path(self.controller.gearSettings["executable"]), program)
        self.assertTrue(json.loads(self.path.read_text(encoding="utf-8"))["fribbels_managed"])

    def test_required_restart_blocks_ready_probes_until_next_windows_boot(self):
        controller = self.controller
        executable = self.path.with_name("FribbelsE7Optimizer.exe")
        executable.touch()
        controller.chooseFribbels(QUrl.fromLocalFile(str(executable)))
        with patch("app.controller.windows_boot_time", return_value=10000), patch.object(controller, "checkFribbelsEnvironment"):
            controller._fribbels_installation_finished("Java", "", True)
            controller._fribbels_environment = ready_environment(executable)
            controller._fribbels_verified = True
            self.assertTrue(controller.fribbelsEnvironment["restartRequired"])
            self.assertFalse(controller.fribbelsEnvironment["ready"])
        with patch("app.controller.windows_boot_time", return_value=10100), patch("app.controller.FribbelsEnvironmentCheck") as worker:
            reopened = DemoController(self.path)
            self.assertFalse(reopened.fribbelsEnvironment["ready"])
            worker.return_value.result = ready_environment(executable)
            worker.return_value.cached_installers = None
            worker.return_value.stop_event.is_set.return_value = False
            reopened.checkFribbelsEnvironment()
            reopened._fribbels_environment_ready()
            self.assertTrue(reopened.fribbelsEnvironment["ready"])
            self.assertIsNone(json.loads(self.path.read_text(encoding="utf-8"))["fribbels_restart_boot"])

    def test_batch_download_uses_only_confirmed_environment_gaps(self):
        self.controller._fribbels_environment = {"items": [
            {"name": "Fribbels", "state": "ready"},
            {"name": "Java", "state": "warning", "needsDownload": True},
            {"name": "Npcap", "state": "warning", "needsDownload": False},
        ]}
        with patch.object(self.controller.fribbelsInstallers, "download_many") as batch:
            self.controller.downloadMissingFribbelsInstallers()
        batch.assert_called_once_with(["Java"])

    def test_batch_installations_save_restart_and_defer_one_recheck_until_queue_finishes(self):
        controller = self.controller
        installers = controller.fribbelsInstallers
        installers._batch = {"phase": "working"}
        with patch("app.controller.windows_boot_time", return_value=10000), patch.object(controller, "checkFribbelsEnvironment") as check:
            installers.installed.emit("Java", "", True)
            installers.installed.emit("Python", "", False)
            check.assert_not_called()
            self.assertTrue(controller.fribbelsEnvironment["restartRequired"])
            installers._batch = {"phase": "done"}
            installers.changed.emit()
            check.assert_called_once()

    def test_device_refresh_failure_keeps_default_and_removed_instance_is_unset(self):
        directory = str(self.path.parent)
        self.path.write_text(json.dumps({"mumu_dir": directory, "mumu_index": 1}), encoding="utf-8")
        restarted = DemoController(self.path)
        restarted._device_query = Mock(result={"error": "读取失败"})
        restarted._devices_ready()
        self.assertEqual(restarted.deviceInfo["selected"], 1)
        restarted._device_query = Mock(result={"directory": directory, "choices": [{"index": 2, "label": "实例 2"}]})
        restarted._devices_ready()
        self.assertEqual(restarted.deviceInfo["selected"], -1)
        self.assertEqual(DemoController(self.path).deviceInfo["selected"], -1)


if __name__ == "__main__":
    unittest.main()
