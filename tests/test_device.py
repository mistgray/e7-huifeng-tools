from pathlib import Path
import subprocess
from threading import Event
import unittest
from unittest.mock import Mock, call, patch

from bot.device import Device
from bot.mumu import MuMuError, read_instances, run_manager
from bot.process import ProcessCancelled


class DeviceLaunchTests(unittest.TestCase):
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
        self.device._interruptible_adb = True
        with patch('bot.device.run_captured', side_effect=ProcessCancelled) as run:
            self.assertEqual(self.device._adb_result(['shell', 'echo ok'], timeout=40), (False, b''))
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
        self.device._adb_result.return_value = False, b"server not ready"
        with patch("bot.device.time.monotonic", side_effect=[0, 0, 0, 1, 2]):
            self.assertFalse(self.device.wait_for_adb(timeout=2))
        self.device._adb_result.assert_called_once_with(["start-server"], timeout=2)
        self.device.log.assert_called_with("[device] 等待 MuMu ADB 就绪超时")

    def test_existing_connection_recovery_prefers_selected_instance(self):
        self.device.serial = "127.0.0.1:16384"
        self.device._adb_result.side_effect = [(True, b""), (True, b""), (True, b"ok\n")]
        self.assertTrue(self.device.heal())
        self.assertEqual(self.device._adb_result.call_args_list, [
            call(["disconnect", self.device.serial], 3),
            call(["connect", self.device.serial], 3),
            call(["-s", self.device.serial, "shell", "echo ok"], timeout=3),
        ])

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
        self.device.foreground_package = Mock(return_value="com.game.other")
        self.device.stop_event.set()
        self.assertFalse(self.device.wait_foreground("com.game"))
        self.device.foreground_package.assert_not_called()
        self.device.stop_event.clear()
        with patch("bot.device.time.monotonic", side_effect=[0, 0, 1, 2]):
            self.assertFalse(self.device.wait_foreground("com.game", timeout=2))
        self.device.foreground_package.assert_called_once()
        self.device._stop_sleep.assert_called_once_with(1)
