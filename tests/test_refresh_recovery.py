"""用商店截图和模拟断线验证付费刷新恢复，不连接游戏。"""
from pathlib import Path
from tempfile import TemporaryDirectory
from threading import Event
from types import SimpleNamespace
import unittest
from unittest.mock import Mock, patch

from PIL import Image

from bot.bot import BookmarkBot, SHOP_MARKS
from bot.fast_shop import FastShop
from bot.fast_vision import BOTTOM_CENTERS, TOP_CENTERS, SKY_ICON_SEARCH
from bot.network import NetworkRestart
from bot.vision import rgb


ROOT = Path(__file__).resolve().parents[1]


class RefreshRecoveryTests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.clock = 0.
        self.messages = []
        with Image.open(ROOT / "tests/fixtures/fast_shop_top.png") as image:
            self.top = image.convert("RGB")
        with Image.open(ROOT / "tests/fixtures/fast_shop_bottom.png") as image:
            self.bottom = image.convert("RGB")
        # 两张现有样例不是同一批商品，按实际上下屏偏移构造同一批的下屏。
        for top, bottom in zip(TOP_CENTERS[2:], BOTTOM_CENTERS[:2]):
            self.bottom.paste(self.top.crop((550, top - 78, 980, top)), (550, bottom - 78))
        self.device = SimpleNamespace(stop_event=Event(),
                                      screenshot=Mock(side_effect=lambda **kwargs: self.top.copy()),
                                      tap=Mock())
        self.bot = BookmarkBot(self.device, ROOT / "point_2026.lua",
                               cfg={"save_dir": directory.name, "result_timeout": 3},
                               log=self.messages.append)
        for mark in SHOP_MARKS:
            for x, y, color in self.bot.p["cmp"][mark]:
                self.top.putpixel((x, y), rgb(color))
        self.bot._pause = self.advance
        self.bot._persist_stats = Mock()
        self.bot.stats.refreshes, self.bot.stats.spent_diamond = 34, 102
        self.fast = self.make_fast()
        self.balance = self.fast.reader.read(self.top)
        self.assertEqual(self.balance, 13047)
        timer = patch("bot.bot.time.monotonic", side_effect=lambda: self.clock)
        timer.start()
        self.addCleanup(timer.stop)

    def advance(self, seconds):
        self.clock += seconds

    def make_fast(self):
        fast = FastShop(self.bot)
        fast._stock_top_after_scan = self.top
        fast.old_bottom = self.bottom
        return fast

    def recover(self, *, reconnect_clicked=True):
        self.bot._fast = self.fast
        self.fast.pending = {"before": self.balance, "paid": True}
        self.bot._disable_fast_mode(NetworkRestart("断线", reconnect_clicked=reconnect_clicked))
        self.assertTrue(self.bot.snap())
        return self.bot._confirm_recovered_refresh()

    def test_same_balance_and_products_release_exactly_one_retry_without_counting(self):
        self.assertTrue(self.recover())
        self.assertGreaterEqual(self.clock, 3)
        self.assertIsNone(self.fast.pending)
        self.assertIsNone(self.bot._pending_refresh)
        self.assertEqual(self.bot.stats.refreshes, 34)
        self.assertEqual(self.bot.stats.spent_diamond, 102)
        self.bot._persist_stats.assert_not_called()
        self.device.tap.assert_not_called()

        self.assertFalse(self.recover())
        self.assertIsNotNone(self.fast.pending)
        self.assertIn("自动重试后仍无法确认", self.bot.end_reason)
        self.assertEqual(self.bot.stats.refreshes, 34)
        self.device.tap.assert_not_called()

    def test_late_debit_on_last_frame_counts_original_refresh_only_once(self):
        self.fast.reader.read = Mock(
            side_effect=lambda _: self.balance - 3 if self.clock >= 3 else self.balance)
        self.assertTrue(self.recover())
        self.fast.observe_refresh()
        self.assertEqual(self.bot.stats.refreshes, 35)
        self.assertEqual(self.bot.stats.spent_diamond, 105)
        self.bot._persist_stats.assert_called_once()
        self.assertIsNone(self.bot._recovered_refresh_retry_at)
        self.device.tap.assert_not_called()

    def test_changed_product_name_with_the_same_icon_keeps_result_unconfirmed(self):
        changed = self.top.copy()
        row = TOP_CENTERS[2]
        changed.paste((60, 60, 60), (690, row - 63, 970, row - 18))
        self.device.screenshot.side_effect = lambda: changed.copy()
        self.assertFalse(self.recover())
        self.assertIsNotNone(self.fast.pending)
        self.assertEqual(self.bot.stats.refreshes, 34)
        self.assertNotIn("天空石不足", " ".join(self.messages))
        self.device.tap.assert_not_called()

    def test_missing_final_screenshot_discards_earlier_match(self):
        self.device.screenshot.side_effect = lambda: self.top.copy() if self.clock < 2.75 else None
        self.assertFalse(self.recover())
        self.assertIsNotNone(self.fast.pending)
        self.device.tap.assert_not_called()

    def test_unchanged_stock_without_a_confirmed_reconnect_keeps_pending(self):
        self.assertFalse(self.recover(reconnect_clicked=False))
        self.assertIsNotNone(self.fast.pending)
        self.device.tap.assert_not_called()

    def test_run_scans_recovered_stock_before_retrying_and_scans_final_stock(self):
        self.bot.cfg["max_refresh"] = 35
        self.bot.ensure_ready = self.bot.snap
        self.bot.settlement = Mock()
        self.bot._start_fast_mode = Mock(side_effect=lambda: setattr(self.bot, "_fast", self.fast))
        actions = []
        self.bot.on_run_ready = lambda: actions.append("ready")
        self.fast.scan_stock = lambda: actions.append("scan")

        restarted = self.make_fast()
        restarted.scan_stock = lambda: actions.append("scan")

        def first_attempt():
            actions.append("refresh")
            self.fast.pending = {"before": self.balance, "paid": True}
            raise NetworkRestart("断线", reconnect_clicked=True)

        def retry():
            actions.append("refresh")
            restarted.pending = {"before": self.balance, "paid": True}
            restarted._record_refresh(self.balance - 3, True)
            return True

        self.fast.refresh = first_attempt
        restarted.refresh = retry
        self.bot._resume_fast_mode = Mock(side_effect=lambda: setattr(self.bot, "_fast", restarted)
                                         if self.bot._fast_resume_pending else None)

        self.bot._run()
        self.assertEqual(actions, ["ready", "scan", "refresh", "scan", "refresh", "scan"])
        self.assertEqual(self.bot.end_status, "completed")
        self.assertEqual(self.bot.stats.refreshes, 35)
        self.assertEqual(self.bot.stats.spent_diamond, 105)


class FastStartupTests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.directory = Path(directory.name)
        self.clock = 0.
        self.messages = []
        with Image.open(ROOT / "tests/fixtures/fast_shop_top.png") as image:
            self.top = image.convert("RGB")
        self.device = SimpleNamespace(stop_event=Event(), fast_capture_active=False,
                                      start_fast_capture=Mock(side_effect=self.start_native),
                                      close=Mock(side_effect=self.close_native), tap=Mock())
        self.bot = BookmarkBot(self.device, ROOT / "point_2026.lua",
                               cfg={"save_dir": directory.name}, log=self.messages.append)
        for mark in SHOP_MARKS:
            for x, y, color in self.bot.p["cmp"][mark]:
                self.top.putpixel((x, y), rgb(color))
        self.unreadable = self.top.copy()
        self.unreadable.paste((0, 0, 0), SKY_ICON_SEARCH)
        self.bot._pause = self.advance
        timer = patch("bot.bot.time.monotonic", side_effect=lambda: self.clock)
        timer.start()
        self.addCleanup(timer.stop)

    def advance(self, seconds):
        self.clock += seconds

    def start_native(self, retry=False):
        self.device.fast_capture_active = True
        return True

    def close_native(self):
        self.device.fast_capture_active = False

    def test_native_refusal_tries_adb_and_keeps_verified_source_for_scanning(self):
        self.device.screenshot = Mock(side_effect=lambda **kwargs: (
            self.unreadable if self.device.fast_capture_active else self.top).copy())
        self.assertTrue(self.bot._start_fast_mode())
        self.assertEqual(self.bot._fast.balance, 13047)
        self.assertGreaterEqual(self.clock, 4)
        self.assertLess(self.clock, 5)
        self.assertFalse(self.device.fast_capture_active)
        self.assertTrue(any("已用 ADB 核对天空石余额" in entry for entry in self.messages))
        with Image.open(self.directory / "startup-wallet-native.png") as screenshot:
            self.assertEqual(screenshot.size, (260, 50))
        self.assertFalse((self.directory / "startup-wallet-adb.png").exists())
        self.bot._fast.buy_slot = Mock()
        self.bot._fast.scroll_bottom = Mock()
        self.bot._fast.scan_stock()
        self.device.start_fast_capture.assert_called_once_with()
        self.assertEqual(self.bot.stats.refreshes, 0)
        self.device.tap.assert_not_called()

    def test_both_sources_unreadable_finish_startup_without_charging(self):
        self.device.screenshot = Mock(side_effect=lambda **kwargs: self.unreadable.copy())
        self.assertFalse(self.bot._start_fast_mode())
        self.assertGreaterEqual(self.clock, 8)
        self.assertLess(self.clock, 9)
        self.assertTrue((self.directory / "startup-wallet-native.png").is_file())
        self.assertTrue((self.directory / "startup-wallet-adb.png").is_file())
        self.assertTrue(any("本局使用普通模式" in entry and "图标相似度不足" in entry
                            for entry in self.messages))
        self.assertEqual(self.bot.stats.spent_diamond, 0)
        self.device.tap.assert_not_called()

    def test_late_shop_entry_keeps_the_full_startup_window(self):
        blank = Image.new("RGB", (1280, 720))
        self.device.screenshot = Mock(side_effect=lambda **kwargs: (blank if self.clock < 9 else self.top).copy())
        self.assertTrue(self.bot._start_fast_mode())
        self.assertGreaterEqual(self.clock, 9)
        self.assertTrue(self.device.fast_capture_active)
        self.device.close.assert_not_called()
        self.assertFalse(list(self.directory.glob("startup-wallet-*.png")))


if __name__ == "__main__":
    unittest.main()
