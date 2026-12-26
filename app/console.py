"""Collect and display this launch's toolbox and task logs."""

from collections import deque
from contextlib import contextmanager
from datetime import datetime
from itertools import islice
import logging
import os
from pathlib import Path
from uuid import uuid4

from PySide6.QtCore import QObject, Property, QUrl, Signal, Slot
from PySide6.QtGui import QColor, QDesktopServices, QTextCharFormat, QTextCursor
from PySide6.QtQuick import QQuickTextDocument


MAX_VISIBLE_ENTRIES = 1500


def log_style(message):
    line = message.strip()
    if line.startswith(("★ ", "已购买 ")):
        item = line.split(maxsplit=2)[1].removeprefix("mul_")
        return {"誓约书签": "bookmark", "神秘奖牌": "medal"}.get(item, "normal")
    if line.startswith(("[X]", "未能获取装备", "无法继续导出")):
        return "error"
    if line.startswith("[!]"):
        return "warning"
    if line.startswith("[ok]"):
        return "success"
    return "normal"


class _ApplicationLogHandler(logging.Handler):
    def __init__(self, relay):
        super().__init__(logging.WARNING)
        self._relay = relay

    def emit(self, record):
        style = "error" if record.levelno >= logging.ERROR else "warning"
        try:
            self._relay.emit("工具箱", self.format(record), style)
        except Exception:
            self.handleError(record)


class ConsoleController(QObject):
    logsChanged = Signal()
    statusChanged = Signal()
    applicationLog = Signal(str, str, str)

    def __init__(self, root, parent=None):
        super().__init__(parent)
        self._folder = Path(root).resolve() / "logs"
        stamp = datetime.now().strftime("%Y%m%d-%H%M%S")
        self._path = self._folder / f"toolbox-{stamp}-p{os.getpid()}-{uuid4().hex[:8]}.log"
        self._lines = deque(maxlen=MAX_VISIBLE_ENTRIES)
        self._count = 0
        self._write_error = ""
        self._folder_error = ""
        self.applicationLog.connect(self.append)

    @contextmanager
    def capture_application_logs(self):
        logger = logging.getLogger()
        handler = _ApplicationLogHandler(self.applicationLog)
        logger.addHandler(handler)
        try:
            yield
        finally:
            logger.removeHandler(handler)
            handler.close()

    @Property(str, constant=True)
    def filename(self):
        return self._path.name

    @Property(int, notify=logsChanged)
    def dropped(self):
        return self._count - len(self._lines)

    @Property(str, notify=statusChanged)
    def error(self):
        return self._folder_error or self._write_error

    def lines(self):
        return list(self._lines)

    @Slot(QQuickTextDocument, int, int, "QVariantMap", result=float)
    def syncDocument(self, target, first_entry, next_entry, colors):
        document = target.textDocument()
        document.setUndoRedoEnabled(False)
        cursor = QTextCursor(document)
        height_removed = 0.0
        cursor.beginEditBlock()
        if next_entry < 0:
            cursor.select(QTextCursor.SelectionType.Document)
            cursor.removeSelectedText()
        elif first_entry < self.dropped:
            layout = document.documentLayout()
            first_retained = document.findBlockByNumber(self.dropped - first_entry)
            if first_retained.isValid():
                height_removed = (layout.blockBoundingRect(first_retained).top()
                                  - layout.blockBoundingRect(document.firstBlock()).top())
                cursor.setPosition(first_retained.position(), QTextCursor.MoveMode.KeepAnchor)
            else:
                height_removed = layout.documentSize().height()
                cursor.select(QTextCursor.SelectionType.Document)
            cursor.removeSelectedText()

        cursor.movePosition(QTextCursor.MoveOperation.End)
        formats = {}
        for name, color in colors.items():
            char_format = QTextCharFormat()
            char_format.setForeground(QColor(color))
            formats[name] = char_format
        for entry in islice(self._lines, max(0, next_entry - self.dropped), None):
            if not document.isEmpty():
                cursor.insertBlock()
            cursor.insertText(entry["prefix"] + " ", formats["prefix"])
            # One block per entry keeps trimming independent of wrapped or multiline messages.
            message = entry["message"].replace("\n", "\u2028").replace("\u2029", "\u2028")
            cursor.insertText(message, formats.get(entry["style"], formats["normal"]))
        cursor.endEditBlock()
        return height_removed

    @Property(int, notify=logsChanged)
    def count(self):
        return self._count

    @Slot(str, str)
    @Slot(str, str, str)
    def append(self, source, message, style=""):
        stamp = datetime.now().astimezone()
        message = message.replace("\r\n", "\n").replace("\r", "\n").rstrip("\n")
        self._lines.append({
            "prefix": f"[{stamp:%H:%M:%S}] [{source}]",
            "message": message,
            "style": style or log_style(message),
        })
        self._count += 1
        self.logsChanged.emit()
        try:
            self._folder.mkdir(parents=True, exist_ok=True)
            with self._path.open("a", encoding="utf-8", errors="backslashreplace") as stream:
                stream.write(f"[{stamp.isoformat(timespec='milliseconds')}] [{source}] {message}\n")
        except OSError:
            error = "本次日志有内容未能保存，仍可在运行日志查看。"
            if self._write_error != error:
                self._write_error = error
                self.statusChanged.emit()

    @Slot()
    def openFolder(self):
        try:
            self._folder.mkdir(parents=True, exist_ok=True)
            opened = QDesktopServices.openUrl(QUrl.fromLocalFile(str(self._folder)))
        except OSError:
            opened = False
        self._folder_error = "" if opened else "未能打开日志文件夹，请检查程序目录。"
        self.statusChanged.emit()
