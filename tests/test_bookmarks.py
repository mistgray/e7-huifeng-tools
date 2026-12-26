from contextlib import closing
import json
from pathlib import Path
from tempfile import TemporaryDirectory
from types import SimpleNamespace
import unittest
from unittest.mock import Mock, patch

from app.bookmarks import BookmarkRequest, BookmarkWorker, bookmark_evaluation, read_bookmark_history
from bot.progress import Progress
from bot.history import evaluate
from bot.records import DataStore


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

    def test_fast_start_fallback_is_reported_with_subsequent_progress(self):
        received = Mock()
        self.worker.updated.connect(received)
        self.worker._on_progress(Progress.FAST_CHECK)
        self.worker._on_progress(Progress.FAST_DISABLED)
        self.worker._confirmed({"refreshes": 1, "bookmarks": 0, "medals": 0})
        self.assertEqual([entry.args[0]["status"] for entry in received.call_args_list],
                         ["正在核对天空石余额", "快刷未就绪 · 改用普通模式", "正在刷取秘密商店 · 普通模式"])

    def test_store_startup_and_network_recovery_publish_distinct_statuses(self):
        received = Mock()
        self.worker.updated.connect(received)
        self.worker._on_progress(Progress.SHOP)
        self.worker._shop_ready()
        self.worker._on_log("[nav] 恢复商店：大厅")  # Log text alone must not change the overlay.
        self.worker._on_progress(Progress.NETWORK_WAIT)
        self.worker._on_progress(Progress.NETWORK_RETRY)
        self.worker._on_progress(Progress.ADB_RECONNECT)
        self.worker._on_progress(Progress.GAME_RESTART)
        self.worker._on_progress(Progress.SHOP)
        self.worker._confirmed({"refreshes": 1, "bookmarks": 0, "medals": 0})
        self.assertEqual([entry.args[0]["status"] for entry in received.call_args_list], [
            "正在打开秘密商店", "正在刷取秘密商店", "等待游戏网络重连",
            "正在重连游戏", "正在重连 MuMu ADB", "正在重启第七史诗", "正在恢复商店", "正在刷取秘密商店",
        ])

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
                bot.on_progress(Progress.GAME_START)
                bot.on_progress(Progress.SHOP)
                bot.on_run_ready()
                session = bot_type.call_args.kwargs["cfg"]["session"]
                bot.on_progress(Progress.SLOW_RESPONSE, "刷新结果")
                session.log("[!] 游戏响应较慢，继续等待刷新结果")
                session.snapshot(stats)
            bot.run.side_effect = publish
            bot.finish_diagnostics.side_effect = OSError("diagnostics unavailable")
            received = Mock()
            live_logs = []
            self.worker.updated.connect(received)
            self.worker.logLine.connect(lambda source, line: live_logs.append((source, line)))
            with self.assertLogs(level="ERROR"):
                self.worker.run()
            self.assertIs(device_type.call_args.kwargs["stop_event"], self.worker.stop_event)
            device.wait_for_adb.assert_called_once()
            self.assertEqual(device_type.call_args.kwargs["index"], 7)
            self.assertFalse(bot_type.call_args.kwargs["cfg"]["fast_mode"])
            device.close.assert_called_once()
        self.assertEqual(self.worker.result["skystones"], 87)
        self.assertEqual(self.worker.result["gold"], 620000)
        self.assertTrue(any(source == "刷取" and "游戏响应较慢" in line for source, line in live_logs))
        log_path, = self.root.glob("logs/*/*.log")
        self.assertIn("游戏响应较慢", log_path.read_text(encoding="utf-8"))
        updates = [call.args[0] for call in received.call_args_list]
        self.assertEqual([item["status"] for item in updates[:6]], [
            "正在启动 MuMu", "正在连接 MuMu", "正在检查游戏状态",
            "正在启动第七史诗", "正在打开秘密商店", "正在刷取秘密商店",
        ])
        self.assertIn({"status": "响应较慢 · 等待刷新结果"}, updates)
        self.assertIn({"status": "正在连接 MuMu", "deviceReady": True}, updates)
        self.assertEqual(updates[-1]["status"], "正在刷取秘密商店")
        self.assertEqual(updates[-1]["refreshes"], 30)
        self.assertEqual(updates[-1]["evaluation"], self.worker.result["evaluation"])
        self.assertTrue(updates[-1]["evaluation"]["total"]["rated"])
        self.assertEqual(updates[-1]["evaluation"]["total"]["gate"], "样本较少")
        view = read_bookmark_history(self.root, 0, 50)
        self.assertEqual(view["summary"]["runs"], 1)
        self.assertEqual(view["rows"][0]["skystones"], 87)
        self.assertEqual(view["rows"][0]["bookmarks"], 5)
        self.assertEqual(view["rows"][0]["evaluation"], self.worker.result["evaluation"])
        self.assertFalse(view["rows"][0]["evaluationRecalculated"])

    def test_unconfirmed_stop_is_included_in_totals_only_when_requested(self):
        with patch("app.bookmarks.Device") as device_type, patch("app.bookmarks.BookmarkBot") as bot_type:
            device_type.return_value.is_running.return_value = True
            device_type.return_value.wait_for_adb.return_value = True
            bot = bot_type.return_value
            bot.stats = SimpleNamespace(as_dict=lambda: {"refreshes": 2, "spent_diamond": 6})
            bot.end_status = "stopped"
            bot.end_reason = "结束前未确认本次刷新"
            self.worker.run()
        self.assertEqual(self.worker.result["status"], "待核实")
        view = read_bookmark_history(self.root, 0, 50, latest_real=True)
        self.assertEqual(view["rows"], [])
        self.assertEqual(view["summary"]["runs"], 0)
        self.assertEqual(view["latestReal"]["status"], "待核实")
        view = read_bookmark_history(self.root, 0, 50, include_abnormal=True, recent=500)
        self.assertEqual(view["summary"]["runs"], 1)
        self.assertEqual(view["summary"]["refreshes"], 2)
        self.assertEqual(view["overview"]["trend"][0]["status"], "待核实")
        self.assertEqual(view["rows"][0]["refreshes"], 2)
        self.assertEqual(view["rows"][0]["reason"], bot.end_reason)

    def test_luck_gates_clear_only_after_the_confirmed_sample_thresholds(self):
        amounts = {"refreshes": 24, "bookmarks": 1, "medals": 1}
        total = bookmark_evaluation(amounts)["total"]
        self.assertFalse(total["rated"])
        self.assertEqual(total["percentile"], "")
        self.assertEqual(bookmark_evaluation({**amounts, "refreshes": 25})["total"]["gate"], "样本较少")
        self.assertEqual(bookmark_evaluation({**amounts, "refreshes": 50})["total"]["gate"], "")

    def test_history_prefers_saved_evaluation_and_recalculates_missing_values(self):
        stats = {"refreshes": 50, "found": {"mul_誓约书签": 2, "mul_神秘奖牌": 1}}
        with closing(DataStore(self.root)) as store:
            run = store.start_run("real", 50, "test")
            run.finish(stats, "completed")
            saved = evaluate(50, 2, 1)
            saved["total"].update(tier="旧评价", pct=66)
            with store.connection:
                store.connection.execute("UPDATE runs SET evaluation_json=? WHERE id=?", (json.dumps(saved), run.id))

        row = read_bookmark_history(self.root, 0, 50)["rows"][0]
        self.assertEqual(row["evaluation"]["total"]["percentile"], "66%")
        self.assertEqual(row["evaluation"]["total"]["tier"], "旧评价")
        self.assertFalse(row["evaluationRecalculated"])

        with closing(DataStore(self.root)) as store, store.connection:
            store.connection.execute("UPDATE runs SET evaluation_json=NULL WHERE id=?", (run.id,))
        view = read_bookmark_history(self.root, 0, 50)
        self.assertTrue(view["rows"][0]["evaluationRecalculated"])
        self.assertEqual(view["rows"][0]["evaluation"], view["summary"]["evaluation"])
