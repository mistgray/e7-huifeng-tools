from pathlib import Path

from PySide6.QtCore import QObject, Property, QStandardPaths, QUrl, Signal, Slot
from PySide6.QtGui import QDesktopServices, QGuiApplication

from bot.gear_scan import GearScanError, fribbels_save_directory, gear_count


SCORE_URL = "https://e7bot.top/gs/"


def default_gear_folder():
    documents = QStandardPaths.writableLocation(QStandardPaths.StandardLocation.DocumentsLocation)
    folder = Path(documents) if documents else Path.home()
    try:
        fribbels = fribbels_save_directory(folder)
        if fribbels.is_dir():
            return fribbels
    except OSError:
        pass
    return folder


class EquipmentController(QObject):
    """Local file selection and explicit handoff to the scoring page."""

    changed = Signal()

    def __init__(self, parent=None):
        super().__init__(parent)
        self._path = None
        self._count = 0
        self._error = ""
        self._notice = ""
        self._folder = default_gear_folder()

    @Property("QVariantMap", notify=changed)
    def selection(self):
        return {
            "name": self._path.name if self._path else "",
            "path": str(self._path) if self._path else "",
            "count": self._count, "error": self._error, "notice": self._notice,
        }

    @Property(QUrl, notify=changed)
    def folder(self):
        return QUrl.fromLocalFile(str(self._folder))

    @Slot(QUrl)
    def chooseFile(self, url):
        self._path = None
        self._count = 0
        self._notice = ""
        try:
            if not url.isLocalFile() or not url.toLocalFile():
                raise GearScanError("请选择电脑上的装备文件。")
            path = Path(url.toLocalFile())
            self._folder = path.parent
            self._count = gear_count(path)
        except GearScanError as error:
            self._error = str(error)
        else:
            self._path = path
            self._error = ""
        self.changed.emit()

    def _current_file(self):
        if self._path is None:
            return None
        try:
            if self._path.is_file():
                return self._path
        except OSError:
            pass
        self._path = None
        self._count = 0
        self._notice = ""
        self._error = "选中的装备文件已无法访问，请重新选择。"
        self.changed.emit()
        return None

    def _open(self, url, error):
        self._error = "" if QDesktopServices.openUrl(url) else error
        self._notice = ""
        self.changed.emit()

    @Slot()
    def openScore(self):
        if self._current_file():
            self._open(QUrl(SCORE_URL), "无法打开评分网页，请检查系统默认浏览器。")

    @Slot()
    def openFolder(self):
        path = self._current_file()
        if path is not None:
            self._open(QUrl.fromLocalFile(str(path.parent)), "无法打开文件夹，请检查文件位置。")

    @Slot()
    def copyPath(self):
        path = self._current_file()
        if path is not None:
            QGuiApplication.clipboard().setText(str(path))
            self._error = ""
            self._notice = "已复制路径。请粘贴到「打开」窗口底部的「文件名」栏，再点「打开」。"
            self.changed.emit()
