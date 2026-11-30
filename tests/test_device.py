from threading import Event
import unittest
from unittest.mock import Mock, call, patch

from bot.device import Device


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
