from pathlib import Path
import subprocess
from threading import Event
import unittest
from unittest.mock import Mock, call, patch

from bot.device import Device
from bot.mumu import MuMuError, read_instances, run_manager
from bot.process import ProcessCancelled


class DeviceLaunchTests(unittest.TestCase):
    def test_game_installation_requires_a_complete_answer(self):
        self.device.shell = Mock(side_effect=["", "package:com.zlongame.cn.epicseven\r\nE7_QUERY_DONE"])
        self.device.check_game_installation()
        self.assertEqual(self.device.shell.call_count, 2)
        self.device.shell = Mock(return_value="Error: unavailable\nE7_QUERY_DONE")
        with self.assertRaisesRegex(MuMuError, "ADB"):
            self.device.check_game_installation()
        self.device.shell = Mock(return_value="package:com.zlongame.cn.epicseven.other\nE7_QUERY_DONE")
        with self.assertRaisesRegex(MuMuError, "实例 0 未安装"):
            self.device.check_game_installation()

    def setUp(self):
        self.device = Device.__new__(Device)
        self.device.index = 0
        self.device.stop_event = Event()
        self.device.log = Mock()
        self.device._run_mgr = Mock()
        self.device.instance_info = Mock()
        self.clock = 0.
        self.device._stop_sleep = self.sleep
        clock = patch("bot.device.time.monotonic", side_effect=lambda: self.clock)
        clock.start()
        self.addCleanup(clock.stop)

    def sleep(self, seconds):
        self.clock += seconds
        return self.device.stop_event.is_set()

    def test_interruptible_adb_releases_wait_without_retrying_the_command(self):
        self.device.adb_path = Path('adb.exe')
        self.device._adb_env = {}
        self.device._interruptible_adb = False
        with patch('bot.device.run_captured', side_effect=ProcessCancelled) as run:
            self.assertEqual(self.device._adb_result(['shell', 'echo ok'], timeout=40, interruptible=True), (False, b''))
        run.assert_called_once()
        self.assertIs(run.call_args.kwargs['stop_event'], self.device.stop_event)

    def test_initial_android_state_retries_when_the_field_is_missing(self):
        self.device.instance_info.side_effect = [{"index": 0}, {"is_android_started": True}]
        self.assertTrue(self.device.is_running())
        self.assertEqual(self.device.instance_info.call_args_list, [call(timeout=3)] * 2)

    def test_booting_instance_can_survive_brief_missing_status_and_take_time(self):
        online = {"is_process_started": True, "is_android_started": True}
        booting = {"is_process_started": True, "is_android_started": False}
        self.device.instance_info.side_effect = [booting, {}, *([booting] * 20), online]
        self.assertTrue(self.device.launch())
        self.assertGreater(self.clock, 15)
        self.device._run_mgr.assert_called_once_with(["control", "-v", "0", "launch"], timeout=10)

    def test_confirmed_process_exit_during_boot_relaunches_once(self):
        booting = {"is_process_started": True, "is_android_started": False}
        closed = {"is_process_started": False, "is_android_started": False}
        online = {"is_process_started": True, "is_android_started": True}
        self.device.instance_info.side_effect = [booting, closed, {}, closed, closed, online]
        self.assertTrue(self.device.launch())
        self.assertEqual(self.device.instance_info.call_count, 6)
        self.assertEqual(self.clock, 4)
        self.assertEqual(self.device._run_mgr.call_count, 2)

    def test_second_confirmed_exit_ends_without_a_third_launch(self):
        booting = {"is_process_started": True, "is_android_started": False}
        closed = {"is_process_started": False, "is_android_started": False}
        self.device.instance_info.side_effect = [booting, closed, closed] * 2
        with self.assertRaisesRegex(MuMuError, "安卓就绪前已关闭"):
            self.device.launch()
        self.assertEqual(self.device.instance_info.call_count, 6)
        self.assertEqual(self.clock, 4)
        self.assertEqual(self.device._run_mgr.call_count, 2)

    def test_stopped_from_start_and_unreadable_state_have_separate_errors(self):
        for reply, detail, expected_time, attempts in (
            ({"is_process_started": False, "is_android_started": False}, "没有进入启动状态", 30, 2),
            ({}, "连续无法读取", 15, 1),
        ):
            with self.subTest(reply=reply):
                self.clock = 0.
                self.device._run_mgr.reset_mock()
                self.device.instance_info.return_value = reply
                with self.assertRaisesRegex(MuMuError, detail):
                    self.device.launch()
                self.assertEqual(self.clock, expected_time)
                self.assertEqual(self.device._run_mgr.call_count, attempts)

    def test_command_and_state_probes_share_one_deadline(self):
        def launch_command(_args, timeout):
            self.clock += timeout

        def status_query(timeout):
            self.clock += timeout
            return {"is_process_started": True, "is_android_started": False}

        self.device._run_mgr.side_effect = launch_command
        self.device.instance_info.side_effect = status_query
        with self.assertRaisesRegex(MuMuError, "安卓启动超时"):
            self.device.launch(timeout=12.5)
        self.device.instance_info.assert_called_once_with(timeout=2.5)
        self.assertEqual(self.clock, 12.5)

    def test_relaunch_inherits_the_first_launchs_deadline(self):
        booting = {"is_process_started": True, "is_android_started": False}
        closed = {"is_process_started": False, "is_android_started": False}
        self.device.instance_info.side_effect = [booting, closed, closed]

        def launch_command(_args, timeout):
            self.clock += min(6, timeout)

        self.device._run_mgr.side_effect = launch_command
        with self.assertRaisesRegex(MuMuError, "安卓启动超时"):
            self.device.launch(timeout=9.5)
        self.assertEqual([entry.kwargs["timeout"] for entry in self.device._run_mgr.call_args_list],
                         [9.5, 1.5])
        self.assertEqual(self.clock, 9.5)

    def test_cancel_requested_after_confirmed_exit_prevents_relaunch(self):
        self.device.instance_info.side_effect = [
            {"is_process_started": True}, {"is_process_started": False}, {"is_process_started": False},
        ]

        def stop_during_retry_notice(message):
            if "重试" in message:
                self.device.stop_event.set()

        self.device.log.side_effect = stop_during_retry_notice
        self.assertFalse(self.device.launch())
        self.device._run_mgr.assert_called_once()

    def test_stop_during_launch_skips_state_queries(self):
        self.device._run_mgr.side_effect = lambda *args, **kwargs: self.device.stop_event.set()
        self.assertFalse(self.device.launch())
        self.device.instance_info.assert_not_called()

    def test_cancel_wait_kills_only_the_manager_command(self):
        stop_event = Event()
        process = Mock()

        def expire(timeout):
            stop_event.set()
            raise subprocess.TimeoutExpired("MuMuManager.exe", timeout)

        process.wait.side_effect = expire
        process.poll.return_value = None
        with patch("bot.mumu.subprocess.Popen") as spawn:
            spawn.return_value.__enter__.return_value = process
            result = run_manager(Path("MuMuManager.exe"), ["control", "-v", "0", "launch"],
                                 10, Mock(), stop_event=stop_event)
        self.assertEqual(result, "")
        process.wait.assert_called_once_with(timeout=.25)
        process.kill.assert_called_once()


class DeviceConnectionTests(unittest.TestCase):
    def setUp(self):
        self.device = Device.__new__(Device)
        self.device.index = 0
        self.device.serial = None
        self.device.stop_event = Event()
        self.device.log = Mock()
        self.device.port = Mock(return_value=16384)
        self.device._adb_result = Mock()
        self.device._stop_sleep = Mock(return_value=False)

    def use_fake_clock(self):
        self.clock = 0.
        clock = patch("bot.device.time.monotonic", side_effect=lambda: self.clock)
        clock.start()
        self.addCleanup(clock.stop)

        def sleep(seconds):
            self.clock += seconds
            return self.device.stop_event.is_set()

        self.device._stop_sleep.side_effect = sleep

    def expired_adb(self, _args, timeout, *, interruptible):
        self.assertTrue(interruptible)
        self.clock += timeout
        return False, b""

    def test_startup_waits_for_command_after_port_and_device_appear(self):
        self.device._adb_result.side_effect = [
            (True, b""),
            (False, b"connection refused"),
            (True, b"127.0.0.1:16384\toffline\n127.0.0.1:16385\tdevice\n"),
            (True, b"already connected"),
            (True, b"127.0.0.1:16384\tdevice\n"),
            (False, b"error: device offline"),
            (True, b"already connected"),
            (True, b"127.0.0.1:16384\tdevice\n"),
            (True, b"ok\r\n"),
        ]
        self.assertTrue(self.device.wait_for_adb())
        commands = [entry.args[0] for entry in self.device._adb_result.call_args_list]
        self.assertEqual(commands.count(["start-server"]), 1)
        self.assertEqual(commands.count(["connect", "127.0.0.1:16384"]), 3)
        self.assertEqual(commands.count(["-s", "127.0.0.1:16384", "shell", "echo ok"]), 2)
        self.assertTrue(all(args[0] not in ("disconnect", "kill-server") for args in commands))
        log = "\n".join(entry.args[0] for entry in self.device.log.call_args_list)
        self.assertIn("设备状态=offline", log)
        self.assertIn("connection refused", log)
        self.assertIn("MuMu ADB 已就绪", log)

    def test_stop_during_early_connection_skips_subsequent_commands(self):
        def connect(args, **kwargs):
            if args[0] == "connect":
                self.device.stop_event.set()
            return True, b""

        self.device._adb_result.side_effect = connect
        self.assertFalse(self.device.wait_for_adb())
        self.assertEqual([entry.args[0] for entry in self.device._adb_result.call_args_list],
                         [["start-server"], ["connect", "127.0.0.1:16384"]])
        self.device._stop_sleep.assert_not_called()

    def test_timeout_keeps_connection_attempts_bounded(self):
        self.use_fake_clock()
        self.device._adb_result.side_effect = self.expired_adb
        self.assertFalse(self.device.wait_for_adb(timeout=2))
        self.device._adb_result.assert_called_once_with(["start-server"], timeout=2, interruptible=True)
        self.device.log.assert_called_with("[device] 等待 MuMu ADB 就绪超时")

    def test_existing_connection_recovery_prefers_selected_instance(self):
        self.device.serial = "127.0.0.1:16384"
        self.device._adb_result.side_effect = [(True, b""), (True, b""), (True, b"ok\n")]
        self.assertTrue(self.device.heal())
        self.assertEqual(self.device._adb_result.call_args_list, [
            call(["disconnect", self.device.serial], timeout=3, interruptible=True),
            call(["connect", self.device.serial], timeout=3, interruptible=True),
            call(["-s", self.device.serial, "shell", "echo ok"], timeout=3, interruptible=True),
        ])

    def test_recovery_uses_selected_instances_current_port_only(self):
        self.device.serial = "127.0.0.1:16384"
        self.device.port.return_value = 16416
        self.device._adb_result.side_effect = [(True, b""), (True, b""), (True, b"ok\n")]
        self.assertTrue(self.device.heal())
        commands = [entry.args[0] for entry in self.device._adb_result.call_args_list]
        self.assertEqual(commands, [["disconnect", "127.0.0.1:16416"], ["connect", "127.0.0.1:16416"],
                                    ["-s", "127.0.0.1:16416", "shell", "echo ok"]])

    def test_recovery_steps_share_remaining_time_with_the_caller(self):
        self.use_fake_clock()
        self.device.serial = "127.0.0.1:16384"
        self.device._adb_result.side_effect = self.expired_adb
        self.assertFalse(self.device._ensure(deadline=7.5))
        self.assertEqual([entry.kwargs["timeout"] for entry in self.device._adb_result.call_args_list], [3, 3, 1.5])
        self.assertEqual(self.clock, 7.5)
        self.device.log.assert_called_with("[device] 重连超时")

    def test_runtime_recovery_is_capped_at_thirty_seconds_even_with_a_longer_outer_wait(self):
        self.use_fake_clock()
        self.device.serial = "127.0.0.1:16384"
        self.device._adb_result.side_effect = self.expired_adb

        def port(timeout, *, fallback):
            self.clock += timeout
            return fallback

        self.device.port.side_effect = port
        self.assertFalse(self.device._ensure(deadline=120))
        self.assertEqual(self.clock, 30)
        self.device.log.assert_called_with("[device] 重连超时")

    def test_adb_screenshot_keeps_raw_and_png_attempts_in_one_budget(self):
        self.use_fake_clock()
        self.device.serial = "127.0.0.1:16384"
        self.device._alive = Mock(return_value=True)
        self.device._adb_result.side_effect = self.expired_adb
        self.assertIsNone(self.device.screenshot(deadline=60))
        calls = self.device._adb_result.call_args_list
        self.assertEqual([call.kwargs["timeout"] for call in calls], [10, 10, 10])
        self.assertEqual(self.clock, 30)
        self.assertEqual([call.args[0][-1] for call in calls], ["screencap", "-p", "-p"])

    def test_adb_screenshot_reconnect_uses_the_callers_remaining_time(self):
        self.use_fake_clock()
        self.device.serial = "127.0.0.1:16384"

        def capture(args, timeout, **kwargs):
            if args[-1] == "screencap":
                self.clock += 1
                return False, b""
            return self.expired_adb(args, timeout, **kwargs)

        self.device._adb_result.side_effect = capture
        self.assertIsNone(self.device.screenshot(deadline=6))
        calls = self.device._adb_result.call_args_list
        self.assertEqual([call.kwargs["timeout"] for call in calls], [6, 3, 2])
        self.assertEqual([call.args[0][0] for call in calls], ["-s", "-s", "disconnect"])
        self.assertEqual(self.clock, 6)

    def test_stop_during_raw_screenshot_prevents_png_or_reconnect(self):
        self.device.serial = "127.0.0.1:16384"

        def stop_capture(*args, **kwargs):
            self.assertTrue(kwargs["interruptible"])
            self.device.stop_event.set()
            return False, b""

        self.device._adb_result.side_effect = stop_capture
        self.assertIsNone(self.device.screenshot())
        self.device._adb_result.assert_called_once()

    def test_stop_during_targeted_reconnect_skips_remaining_commands(self):
        self.device.serial = "127.0.0.1:16384"

        def stop_during_disconnect(_args, **_kwargs):
            self.device.stop_event.set()
            return False, b""

        self.device._adb_result.side_effect = stop_during_disconnect
        self.assertFalse(self.device.heal())
        self.device._adb_result.assert_called_once_with(["disconnect", self.device.serial], timeout=3, interruptible=True)

    def test_instance_list_retries_an_incomplete_reply_within_one_budget(self):
        read_command = Mock(side_effect=['{"0":', '{"0":{"index":0,"name":"MuMu"}}'])
        with patch("bot.mumu.monotonic", side_effect=[0, 0, 2]):
            self.assertEqual(read_instances(read_command), [(0, "MuMu")])
        self.assertEqual(read_command.call_args_list, [
            call(["info", "-v", "all"], timeout=8),
            call(["info", "-v", "all"], timeout=6),
        ])

    def test_instance_list_does_not_retry_an_explicit_manager_error(self):
        read_command = Mock(return_value='{"error_code":3}')
        with self.assertRaisesRegex(MuMuError, "错误码 3"):
            read_instances(read_command)
        read_command.assert_called_once()

    def test_swipe_and_back_report_adb_failures_without_repeating_input(self):
        self.device.serial = "127.0.0.1:16384"
        self.device._ensure = Mock(return_value=True)
        self.device._adb_result.return_value = False, b"offline"
        self.assertFalse(self.device.swipe(1, 2, 3, 4))
        self.assertFalse(self.device.back())
        self.assertEqual(self.device._adb_result.call_args_list, [
            call(["-s", self.device.serial, "shell", "input swipe 1 2 3 4 350"], timeout=30),
            call(["-s", self.device.serial, "shell", "input", "keyevent", "KEYCODE_BACK"], timeout=30),
        ])

    def test_stop_during_connection_prevents_navigation_input(self):
        def ensure():
            self.device.stop_event.set()
            return True

        self.device._ensure = Mock(side_effect=ensure)
        self.assertFalse(self.device.swipe(1, 2, 3, 4))
        self.assertFalse(self.device.back())
        self.device._ensure.assert_called_once()
        self.device._adb_result.assert_not_called()

    def test_foreground_wait_stops_before_querying_and_caps_sleep(self):
        self.use_fake_clock()

        def foreground(**_kwargs):
            self.clock += 1
            return "com.game.other"

        self.device.foreground_package = Mock(side_effect=foreground)
        self.device.stop_event.set()
        self.assertFalse(self.device.wait_foreground("com.game"))
        self.device.foreground_package.assert_not_called()
        self.device.stop_event.clear()
        self.assertFalse(self.device.wait_foreground("com.game", timeout=2))
        self.device.foreground_package.assert_called_once_with(deadline=2)
        self.device._stop_sleep.assert_called_once_with(1)

    def test_launch_requires_known_foreground_and_never_repeats_a_sent_command(self):
        self.use_fake_clock()
        self.device.serial = "127.0.0.1:16384"
        self.device._ensure = Mock(return_value=True)
        frames = iter((b"mCurrentFocus=null", b"mCurrentFocus: Window{1 u0 com.android.launcher/.Main}",
                       b"mCurrentFocus=Window{1 u0 com.android.launcher/.Main}",
                       b"mCurrentFocus=Window{2 u0 com.example.game/.Main}"))

        def adb(args, **_kwargs):
            if args[-1].startswith("monkey"):
                return False, b""
            return True, next(frames)

        self.device._adb_result.side_effect = adb
        self.assertTrue(self.device.launch_game("com.example.game", timeout=15))
        commands = [entry.args[0][-1] for entry in self.device._adb_result.call_args_list]
        self.assertEqual([command.split()[0] for command in commands], ["dumpsys", "dumpsys", "monkey", "dumpsys", "dumpsys"])

    def test_launch_does_not_treat_missing_adb_or_focus_as_the_game_being_closed(self):
        self.use_fake_clock()
        self.device._ensure = Mock(return_value=False)
        with self.assertRaisesRegex(MuMuError, "ADB 连接"):
            self.device.launch_game(timeout=5)
        self.device._adb_result.assert_not_called()

        self.device._ensure.return_value = True
        self.device._adb_result.return_value = True, b"mCurrentFocus=null"
        with self.assertRaisesRegex(MuMuError, "未能确认前台应用"):
            self.device.launch_game(timeout=5)
        self.assertTrue(all(entry.args[0][-1].startswith("dumpsys") for entry in self.device._adb_result.call_args_list))

    def test_launch_command_and_foreground_poll_use_one_budget(self):
        self.use_fake_clock()
        self.device.serial = "127.0.0.1:16384"
        self.device._ensure = Mock(return_value=True)

        def adb(args, timeout, **_kwargs):
            if args[-1].startswith("monkey"):
                self.clock += 3
                self.assertEqual(timeout, 4)
                return True, b""
            self.clock += timeout if self.clock else 1
            return True, b"mCurrentFocus=Window{1 u0 com.android.launcher/.Main}"

        self.device._adb_result.side_effect = adb
        with self.assertRaisesRegex(MuMuError, "进入前台超时"):
            self.device.launch_game(timeout=5)
        self.assertEqual([entry.kwargs["timeout"] for entry in self.device._adb_result.call_args_list], [3, 4, 1])
        self.assertEqual(self.clock, 5)
