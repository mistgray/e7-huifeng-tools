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

    def test_skip_combines_remaining_simulation_once(self):
        controller = self.controller
        controller.setHistoryIncludeSimulations(True)
        self.assertFalse(controller.skipSimulation())
        controller.start(100)
        controller._tick()
        before = controller.run
        self.assertTrue(controller.skipSimulation())
        final = controller.run
        self.assertTrue(final["skipping"])
        self.assertEqual(final["refreshes"], 100)
        self.assertFalse(controller.skipSimulation())
        self.assertFalse(controller.stop())
        self.assertFalse(controller.start(30))
        self.assertLess(controller._tick_timer.interval(), 1000)
        controller._tick()
        controller._tick()
        self.assertEqual(len(controller.history), 1)
        for key in ("bookmarks", "medals"):
            self.assertGreaterEqual(final[key], before[key])
            self.assertEqual(controller.latestResult[key], final[key])
        self.assertEqual(controller.latestResult["status"], "已完成")
        self.assertTrue(controller.start(50))
        self.assertFalse(controller.run["skipping"])
        self.assertEqual(controller._tick_timer.interval(), 250)
        controller.stop()
        self.assertFalse(controller.skipSimulation())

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

    @patch("app.controller.installation_files", lambda path: None)
    def test_bookmark_failures_report_the_reason_even_when_success_notices_are_disabled(self):
        controller = self.controller
        controller._notify_on_completion = False
        controller._device_path = str(self.path.parent)
        controller._device_index = 0
        attention = Mock()
        controller.taskAttentionReady.connect(attention)
        with patch("app.controller.BookmarkWorker") as worker_type:
            for status, reason in (("已停止", ""), ("已完成", ""), ("刷取失败", "等待游戏补丁超时")):
                self.assertTrue(controller.startBookmarks(30, False))
                worker_type.return_value.result = {"status": status, "reason": reason, "refreshes": 0,
                                                   "bookmarks": 0, "medals": 0, "skystones": 0, "gold": 0}
                controller._bookmark_finished()
        attention.assert_called_once_with("real", "刷取失败", "等待游戏补丁超时")

    def test_completed_gear_wait_survives_onboarding_reset_and_restart(self):
        controller = self.controller
        self.assertFalse(controller.gearSettings["waitComplete"])
        controller.setOnboardingStep("gear", "done")
        controller.completeGearScanWait()
        self.assertTrue(controller.gearSettings["waitComplete"])

        controller.resetOnboarding()

        self.assertEqual(controller.onboardingProgress, {})
        self.assertTrue(controller.gearSettings["waitComplete"])
        reopened = DemoController(self.path)
        self.assertEqual(reopened.onboardingProgress, {})
        self.assertTrue(reopened.gearSettings["waitComplete"])

    @patch("app.controller.installation_files", lambda path: None)
    def test_only_consenting_scan_requests_scoring_after_export(self):
        controller = self.controller
        executable = self.path.with_name("FribbelsE7Optimizer.exe")
        executable.touch()
        controller._device_index = 0
        controller._device_path = str(self.path.parent)
        controller._fribbels = str(executable)
        controller._fribbels_environment = ready_environment(executable)
        controller._fribbels_verified = True
        exported, scored, closed = Mock(), Mock(), Mock()
        controller.gearExportReady.connect(exported)
        controller.gearScoreRequested.connect(scored)
        controller.gearWindowCloseRequested.connect(closed)
        export = self.path.with_name("gear.txt")
        self.assertFalse(controller.startGearScanAndScore())
        controller.allowGearScoring()
        self.assertTrue(DemoController(self.path).gearSettings["scoreAllowed"])

        with patch("app.controller.GearScanWorker") as worker_type:
            worker = worker_type.return_value
            worker.result = {"outcome": "saved", "path": str(export), "count": 5}
            worker.pending_export = None

            self.assertTrue(controller.startGearScanAndScore())
            self.assertEqual(controller.run["steps"], 6)
            controller._gear_progress({"fribbelsWindow": "42", "fribbelsPid": 123})
            scored.assert_not_called()
            controller._gear_finished()
            scored.assert_called_once_with(QUrl.fromLocalFile(str(export)))
            closed.assert_not_called()
            self.assertTrue(controller.busy)
            self.assertEqual(controller.run["step"], 6)
            controller.update_gear_scoring({"phase": "scoring", "detail": "正在等待百里生成评分"})
            self.assertEqual(controller.run["status"], "正在等待百里生成评分")
            controller.gearScoreCancelRequested.connect(
                lambda: controller.update_gear_scoring({"phase": "cancelled", "detail": "已取消等待评分。"})
            )
            self.assertTrue(controller.stop())
            self.assertFalse(controller.busy)
            self.assertEqual(controller.run["outcome"], "stopped")
            closed.assert_called_once_with("42", 123)

            self.assertTrue(controller.startGearScan())
            self.assertEqual(controller.run["steps"], 5)
            controller._gear_progress({"fribbelsWindow": "43", "fribbelsPid": 124})
            controller._gear_finished()
            self.assertEqual(exported.call_count, 2)
            self.assertEqual(scored.call_count, 1)
            self.assertEqual(closed.call_args.args, ("43", 124))

    @patch("app.controller.installation_files", lambda path: None)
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
        attention = Mock()
        controller.taskAttentionReady.connect(attention)
        with patch("app.controller.GearScanWorker") as worker_type:
            worker = worker_type.return_value
            worker.result = {"outcome": "failed", "status": "未能获取装备", "detail": "无法连接 MuMu"}
            worker.pending_export = None
            self.assertTrue(controller.startGearScan())
            self.assertIsNone(controller._pending_gear_export)
            controller._gear_finished()
        self.assertFalse(controller.gearScan["canResume"])
        attention.assert_called_once_with("equipment", "未能获取装备", "无法连接 MuMu")

    def test_dismiss_pending_export_only_clears_its_own_task(self):
        controller = self.controller
        controller._run_mode, controller._phase = "equipment", "running"
        controller._pending_gear_export = Mock()
        controller._score_after_export = True
        self.assertFalse(controller.dismissGearExport())
        controller._phase = "finished"
        self.assertTrue(controller.gearScan["resumeWithScore"])
        controller._gear_state["outcome"] = "failed"
        self.assertFalse(controller.dismissGearFailure())
        self.assertTrue(controller.dismissGearExport())
        self.assertFalse(controller.gearScan["canResume"])
        self.assertFalse(controller.gearScan["resumeWithScore"])
        self.assertFalse(controller.resumeGearExport())
        self.assertEqual(controller.phase, "idle")
        controller._run_mode, controller._phase = "simulation", "finished"
        controller._pending_gear_export = Mock()
        self.assertTrue(controller.dismissGearExport())
        self.assertEqual(controller.phase, "finished")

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

    def test_delete_one_score_even_if_recognition_finishes_during_confirmation(self):
        data = self.path.parent / "data"
        key = "20261206-120000-aaaaaaaa"
        other = "20261206-120001-bbbbbbbb"
        for name in (key, other):
            folder = data / "scores" / name
            folder.mkdir(parents=True)
            (folder / "score.png").write_bytes(b"test image")
            (folder / "score.json").write_text("{}", encoding="utf-8")
        export = data / "equipment" / key / "gear.txt"
        export.parent.mkdir(parents=True)
        export.write_text("retained", encoding="utf-8")
        changed = Mock()
        self.controller.scoreFilesChanged.connect(changed)

        self.assertIn("error", self.controller.previewScoreCleanup("../" + key))
        preview = self.controller.previewScoreCleanup(key)
        self.assertEqual(preview["fileCount"], 2)
        self.assertTrue(preview["scores"])
        selected = data / "scores" / key
        (selected / "score.json").write_text('{"scores":{"total":400}}', encoding="utf-8")
        self.assertEqual(self.controller.executeCleanup(), "")
        changed.assert_called_once()
        self.assertEqual(list(selected.iterdir()), [])
        self.assertTrue((data / "scores" / other / "score.png").is_file())
        self.assertTrue(export.is_file())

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

    @patch("app.controller.installation_files", lambda path: None)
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
        with patch.object(self.controller, "checkFribbelsEnvironment") as verify:
            self.controller.chooseFribbels(QUrl.fromLocalFile(str(executable)))
            verify.assert_called_once()
        restarted = DemoController(self.path)
        self.assertEqual(restarted.deviceInfo["selected"], 2)
        self.assertEqual(restarted.deviceInfo["choices"], devices)
        self.assertEqual(Path(restarted.gearSettings["executable"]), executable)

    def test_environment_check_automatically_selects_and_saves_detected_fribbels(self):
        executable = self.path.with_name("FribbelsE7Optimizer.exe")
        executable.touch()
        result = ready_environment(executable)
        with patch("app.controller.FribbelsEnvironmentCheck") as check_type:
            self.controller.checkFribbelsEnvironment()
            self.assertTrue(self.controller.fribbelsEnvironment["checking"])
            check_type.return_value.result = result
            check_type.return_value.cached_installers = {"Npcap": "npcap-1.90.exe"}
            check_type.return_value.stop_event.is_set.return_value = False
            self.controller._fribbels_environment_ready()
        self.assertFalse(self.controller.fribbelsEnvironment["checking"])
        self.assertEqual(self.controller.fribbelsInstallers.state["components"]["Npcap"]["phase"], "ready")
        self.assertEqual(self.controller.fribbelsEnvironment["items"], result["items"])
        self.assertTrue(self.controller.fribbelsEnvironment["ready"])
        self.assertEqual(Path(self.controller.gearSettings["executable"]), executable)
        self.assertEqual(Path(DemoController(self.path).gearSettings["executable"]), executable)

    @patch("app.controller.installation_files", lambda path: None)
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
        with patch.object(self.controller, "checkFribbelsEnvironment") as verify:
            self.controller.chooseFribbels(QUrl.fromLocalFile(str(external)))
            verify.assert_called_once()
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
        with patch.object(self.controller, "checkFribbelsEnvironment") as verify:
            controller.chooseFribbels(QUrl.fromLocalFile(str(executable)))
            verify.assert_called_once()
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

    def test_invalid_cached_device_cannot_start_or_pass_setup(self):
        self.controller._device_path = str(self.path.parent / "missing")
        self.controller._device_index = 0
        self.assertFalse(self.controller.deviceInfo["ready"])
        self.assertTrue(self.controller.onboardingSetupIssue("shop"))
        self.assertFalse(self.controller.startBookmarks(30, False))

    def test_game_guides_resume_and_skip_retired_click_effect_lesson(self):
        self.path.write_text(json.dumps({"onboarding_v1": {
            "shop": "gameClickEffects", "gear": "gameDisplay"}}), encoding="utf-8")
        reopened = DemoController(self.path)
        self.assertEqual(reopened.onboardingProgress, {"shop": "gameLobbyMode", "gear": "gameDisplay"})
        reopened.setOnboardingStep("gameTutorial", "done")
        reopened.replayChapter("shop")
        self.assertEqual(DemoController(self.path).onboardingProgress,
                         {"gameTutorial": "done", "gear": "gameDisplay"})

    def test_practice_survives_restart_and_replay_is_scoped(self):
        self.controller.setOnboardingStep("gear", "practiceEnvironment")
        self.controller.setOnboardingStep("shop", "done")
        reopened = DemoController(self.path)
        self.assertEqual(reopened.onboardingProgress["gear"], "practiceEnvironment")
        reopened.replayChapter("gear")
        self.assertEqual(reopened.onboardingProgress, {"shop": "done"})

    def test_reset_setup_preserves_data_and_preferences_and_revokes_consent(self):
        self.path.write_text(json.dumps({
            "theme": "dark", "mumu_dir": "old", "mumu_index": 0,
            "gear_scan_notice_seen": True, "gear_scoring_allowed": True,
            "fribbels_managed": True, "fribbels_environment": {"items": []},
            "onboarding_v1": {"gear": "practiceAuto"}, "fribbels_restart_boot": 123,
        }), encoding="utf-8")
        record = self.path.parent / "data" / "saved.txt"
        record.parent.mkdir(exist_ok=True)
        record.write_text("keep", encoding="utf-8")
        controller = DemoController(self.path)
        self.assertTrue(controller.resetSetup())
        self.assertEqual(controller.onboardingProgress, {})
        self.assertEqual(controller.deviceInfo["selected"], -1)
        self.assertFalse(controller.gearSettings["scoreAllowed"])
        self.assertFalse(controller.gearSettings["waitComplete"])
        self.assertFalse(controller.fribbelsEnvironment["verified"])
        self.assertEqual(json.loads(self.path.read_text(encoding="utf-8")),
                         {"theme": "dark", "fribbels_restart_boot": 123})
        self.assertEqual(record.read_text(encoding="utf-8"), "keep")

    def test_reset_refuses_active_query_and_failed_save(self):
        self.controller.setOnboardingStep("home", "done")
        with patch.object(self.controller, "_device_query", Mock()):
            self.assertFalse(self.controller.resetSetup())
        with patch("app.controller.QSaveFile") as output, self.assertLogs(level="WARNING"):
            output.return_value.open.return_value = False
            self.assertFalse(self.controller.resetSetup())
        self.assertEqual(self.controller.onboardingProgress, {"home": "done"})

    def test_batch_download_uses_only_confirmed_environment_gaps(self):
        self.controller._fribbels_environment = {"items": [
            {"name": "Fribbels", "state": "ready"},
            {"name": "Java", "state": "warning", "needsDownload": True},
            {"name": "Npcap", "state": "warning", "needsDownload": False},
        ]}
        with patch.object(self.controller.fribbelsInstallers, "download_many") as batch:
            self.controller.downloadMissingFribbelsInstallers()
            batch.assert_not_called()
            self.controller._fribbels_verified = True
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
