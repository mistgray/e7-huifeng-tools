import unittest
from unittest.mock import Mock, patch

from bot.gear_scan import GearScanError, open_all_equipment


class LobbyNoticeTests(unittest.TestCase):
    def setUp(self):
        self.bot = Mock()
        self.bot.v.img.size = (1280, 720)
        self.bot.v.color_at.return_value = (26, 38, 56)
        self.bot.v.find_template.return_value = (1066, 33)
        self.bot.classify_page.return_value = "unknown"
        self.clock = 0
        self.bot._pause.side_effect = self.advance

    def advance(self, delay):
        self.clock += delay

    def navigate(self, pages=None):
        with patch("bot.gear_scan.time.monotonic", side_effect=lambda: self.clock), \
                patch("bot.gear_scan.equipment_page", return_value=None, side_effect=pages):
            open_all_equipment(self.bot, timeout=10)

    def test_general_notice_then_lobby_and_bag(self):
        self.bot.classify_page.side_effect = ["unknown"] * 5 + ["lobby"]
        self.navigate([None] * 6 + ["all_equipment"] * 2)
        self.assertEqual([c.args[1] for c in self.bot._nav_input.call_args_list],
                         ["通用通知_关闭", "打开背包"])

    def test_persistent_notice_is_bounded(self):
        with self.assertRaisesRegex(GearScanError, "大厅弹窗"):
            self.navigate()
        self.assertEqual(self.bot._nav_input.call_count, 3)

    def test_no_blind_tap_without_both_anchors_or_on_known_pages(self):
        for page, color, bag in [("unknown", (68, 135, 235), True),
                                 ("unknown", (26, 38, 56), None),
                                 ("maintenance", (26, 38, 56), True)]:
            self.clock = 0
            self.bot.classify_page.return_value = page
            self.bot.v.color_at.return_value = color
            self.bot.v.find_template.return_value = bag
            with self.assertRaises(GearScanError):
                self.navigate()
            self.bot._nav_input.assert_not_called()

    def test_no_notice_tap_after_entering_bag(self):
        self.navigate(["backpack"] + [None] * 9 + ["all_equipment"] * 2)
        self.bot._nav_input.assert_called_once()
        self.assertEqual(self.bot._nav_input.call_args.args[1], "切到装备页")
