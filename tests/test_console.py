import logging
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from app.console import ConsoleController


class ConsoleControllerTests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name) / "data"
        self.logs = ConsoleController(self.root)

    def test_combines_this_launch_without_reading_old_files(self):
        archive = self.root / "logs" / "previous.log"
        archive.parent.mkdir(parents=True)
        archive.write_text("上次启动", encoding="utf-8")
        self.logs.append("工具箱", "已启动")
        self.logs.append("刷取", "第 1 刷")
        self.logs.append("装备获取", "已导出")
        self.assertEqual([line["message"] for line in self.logs.lines()], ["已启动", "第 1 刷", "已导出"])
        saved = (archive.parent / self.logs.filename).read_text(encoding="utf-8")
        self.assertIn("[刷取] 第 1 刷", saved)
        self.assertIn("[装备获取] 已导出", saved)
        self.assertNotIn("上次启动", saved)
        self.assertEqual(archive.read_text(encoding="utf-8"), "上次启动")
        restarted = ConsoleController(self.root)
        self.assertNotEqual(restarted.filename, self.logs.filename)
        self.assertEqual(restarted.lines(), [])
        with patch("app.console.QDesktopServices.openUrl", return_value=True) as opening:
            self.logs.openFolder()
        self.assertEqual(Path(opening.call_args.args[0].toLocalFile()), archive.parent)

    def test_styles_item_events_and_keeps_literal_log_text(self):
        self.logs.append("刷取", "★ mul_誓约书签 <找到>")
        self.logs.append("刷取", "    已购买 神秘奖牌 (本局累计 1 抽)")
        self.logs.append("刷取", "★ mul_神秘奖牌 第2件")
        self.logs.append("刷取", "    已购买 誓约书签 (本局累计 1 抽)")
        self.logs.append("刷取", "[!] 正在重试")
        self.logs.append("刷取", "[X] 刷取失败")
        self.logs.append("刷取", "[ok] 已连接")
        lines = self.logs.lines()
        self.assertEqual([line["style"] for line in lines],
                         ["bookmark", "medal", "medal", "bookmark", "warning", "error", "success"])
        self.assertEqual(lines[0]["message"], "★ mul_誓约书签 <找到>")

    def test_captures_application_warnings_and_errors_only_during_this_launch(self):
        logger = logging.getLogger("app.test_console")
        handlers = logging.getLogger().handlers[:]
        with self.logs.capture_application_logs():
            logger.warning("配置读取较慢")
            try:
                raise ValueError("解析配置失败")
            except ValueError:
                logger.exception("未能读取配置")
        self.assertEqual(logging.getLogger().handlers, handlers)
        lines = self.logs.lines()
        self.assertEqual([line["style"] for line in lines], ["warning", "error"])
        self.assertIn("[工具箱]", lines[0]["prefix"])
        self.assertIn("解析配置失败", lines[-1]["message"])

    def test_window_limits_display_without_truncating_session_file(self):
        with patch("app.console.MAX_VISIBLE_ENTRIES", 2):
            logs = ConsoleController(self.root)
        for message in ("初始消息", "下一条", "最新一条"):
            logs.append("工具箱", message)
        self.assertEqual(logs.dropped, 1)
        self.assertEqual([line["message"] for line in logs.lines()], ["下一条", "最新一条"])
        self.assertIn("初始消息", (self.root / "logs" / logs.filename).read_text(encoding="utf-8"))

    def test_disk_failure_keeps_live_messages_visible(self):
        self.root.mkdir(parents=True)
        (self.root / "logs").touch()
        self.logs.append("装备获取", "扫描中的日志")
        self.assertEqual(self.logs.lines()[0]["message"], "扫描中的日志")
        self.assertIn("未能保存", self.logs.error)
