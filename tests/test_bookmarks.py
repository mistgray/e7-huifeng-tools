from pathlib import Path
from tempfile import TemporaryDirectory
from types import SimpleNamespace
import unittest
from unittest.mock import Mock, patch

from app.bookmarks import BookmarkRequest, BookmarkWorker, read_bookmark_history


class BookmarkWorkerTests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name) / "bookmarks"
        self.worker = BookmarkWorker(BookmarkRequest("test", 7, 30, False), self.root)

    def test_cancel_before_device_setup(self):
        self.worker.stop_event.set()
        with patch("app.bookmarks.Device") as device:
            self.worker.run()
        device.assert_not_called()
        self.assertEqual(self.worker.result["status"], "已停止")
        self.assertFalse(self.root.exists())

    def test_confirmed_progress_reaches_history_without_recounting(self):
        stats = {
            "refreshes": 30, "found": {"mul_誓约书签": 5, "mul_神秘奖牌": 50},
            "spent_diamond": 87, "spent_gold": 620000, "minutes": 1.4,
        }
        with patch("app.bookmarks.Device") as device_type, patch("app.bookmarks.BookmarkBot") as bot_type:
            device = device_type.return_value
            device.is_running.return_value = False
            device.launch.return_value = True
            device.wait_for_adb.return_value = True
            bot = bot_type.return_value
            bot.end_status, bot.end_reason = "completed", ""
            bot.stats = SimpleNamespace(as_dict=lambda: stats)
            def publish():
                bot.on_run_ready()
                session = bot_type.call_args.kwargs["cfg"]["session"]
                session.log("[!] 游戏响应较慢，继续等待刷新结果")
                session.snapshot(stats)
            bot.run.side_effect = publish
            bot.finish_diagnostics.side_effect = OSError("diagnostics unavailable")
            received = Mock()
            self.worker.updated.connect(received)
            with self.assertLogs(level="ERROR"):
                self.worker.run()
            self.assertIs(device.stop_event, self.worker.stop_event)
            device.wait_for_adb.assert_called_once()
            self.assertEqual(device_type.call_args.kwargs["index"], 7)
            self.assertFalse(bot_type.call_args.kwargs["cfg"]["fast_mode"])
            device.close.assert_called_once()
        self.assertEqual(self.worker.result["skystones"], 87)
        self.assertEqual(self.worker.result["gold"], 620000)
        updates = [call.args[0] for call in received.call_args_list]
        self.assertIn({"status": "响应较慢 · 等待刷新结果"}, updates)
        self.assertEqual(updates[-1]["status"], "正在刷取秘密商店")
        self.assertEqual(updates[-1]["refreshes"], 30)
        view = read_bookmark_history(self.root, 0, 50)
        self.assertEqual(view["summary"]["runs"], 1)
        self.assertEqual(view["rows"][0]["skystones"], 87)
        self.assertEqual(view["rows"][0]["bookmarks"], 5)

    def test_unconfirmed_stop_is_visible_but_outside_legacy_totals(self):
        with patch("app.bookmarks.Device") as device_type, patch("app.bookmarks.BookmarkBot") as bot_type:
            device_type.return_value.is_running.return_value = True
            device_type.return_value.wait_for_adb.return_value = True
            bot = bot_type.return_value
            bot.stats = SimpleNamespace(as_dict=lambda: {"refreshes": 2, "spent_diamond": 6})
            bot.end_status = "stopped"
            bot.end_reason = "结束前未确认本次刷新"
            self.worker.run()
        self.assertEqual(self.worker.result["status"], "待核实")
        view = read_bookmark_history(self.root, 0, 50)
        self.assertEqual(view["summary"]["runs"], 0)
        self.assertEqual(view["rows"][0]["refreshes"], 2)
        self.assertEqual(view["rows"][0]["reason"], bot.end_reason)
