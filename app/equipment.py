from datetime import datetime
from itertools import count
import logging
import os
from pathlib import Path
from uuid import uuid4

from PySide6.QtCore import QFile, QFileInfo, QObject, Property, QStandardPaths, QUrl, Signal, Slot
from PySide6.QtGui import QDesktopServices, QGuiApplication

from bot.gear_scan import GearScanError, fribbels_save_directory, gear_count


SCORE_URL = "https://e7bot.top/gs/"


def documents_folder():
    documents = QStandardPaths.writableLocation(QStandardPaths.StandardLocation.DocumentsLocation)
    return Path(documents) if documents else Path.home()


def default_gear_folder():
    folder = documents_folder()
    try:
        fribbels = fribbels_save_directory(folder)
        if fribbels.is_dir():
            return fribbels
    except OSError:
        pass
    return folder


def shortcut_target(path):
    target = QFileInfo(str(path)).symLinkTarget()
    return Path(target) if target else None


def _create_shortcut(link, target):
    if not QFile.link(str(target), str(link)) and shortcut_target(link) != target:
        raise OSError(f"无法创建装备快捷方式：{link.name}")


def _index_export(folder, export):
    stamp = datetime.fromtimestamp(export.stat().st_mtime).strftime("%Y%m%d-%H%M%S")
    for number in count(1):
        suffix = "" if number == 1 else f"-{number}"
        link = folder / f"gear-{stamp}{suffix}.lnk"
        if not link.exists():
            _create_shortcut(link, export)
            return
        if shortcut_target(link) == export:
            return


def _index_fribbels_folder(folder):
    target = fribbels_save_directory(documents_folder())
    if not target.is_dir():
        return
    link = folder / "Fribbels 默认装备文件夹.lnk"
    if not link.exists():
        _create_shortcut(link, target)
        return
    if shortcut_target(link) == target or not QFileInfo(str(link)).isShortcut():
        return

    staged = folder / f".fribbels-{uuid4().hex}.lnk"
    try:
        _create_shortcut(staged, target)
        staged.replace(link)
    finally:
        staged.unlink(missing_ok=True)


def index_gear_shortcuts(data_root):
    folder = data_root / "gears"
    folder.mkdir(parents=True, exist_ok=True)
    if os.name == "nt":
        for export in sorted((data_root / "equipment").glob("*/gear.txt")):
            try:
                if export.is_file():
                    _index_export(folder, export)
            except OSError:
                logging.warning("未能收录装备文件 %s", export.name, exc_info=True)
        try:
            _index_fribbels_folder(folder)
        except OSError:
            logging.warning("未能创建 Fribbels 默认装备文件夹快捷方式。", exc_info=True)
    return folder


class EquipmentController(QObject):
    """Local file selection and explicit handoff to the scoring page."""

    changed = Signal()
    selectionSucceeded = Signal()

    def __init__(self, parent=None, *, data_root=None):
        super().__init__(parent)
        self._path = None
        self._count = 0
        self._error = ""
        self._notice = ""
        self._data_root = data_root.resolve() if data_root is not None else None
        self._folder = self._data_root / "gears" if self._data_root else default_gear_folder()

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

    @Property(QUrl, notify=changed)
    def selectedFile(self):
        return QUrl.fromLocalFile(str(self._path)) if self._path is not None else QUrl()

    @Slot(result=QUrl)
    def prepareGearFolder(self):
        if self._data_root is not None:
            try:
                folder = index_gear_shortcuts(self._data_root)
            except OSError:
                logging.warning("无法打开装备快捷方式目录。", exc_info=True)
                folder = default_gear_folder()
            if folder != self._folder:
                self._folder = folder
                self.changed.emit()
        return self.folder

    @Slot(QUrl)
    def acceptExport(self, url):
        self.chooseFile(url)
        self.prepareGearFolder()

    @Slot(QUrl, result=QUrl)
    def chooseFile(self, url):
        path = Path(url.toLocalFile()) if url.isLocalFile() and url.toLocalFile() else None
        if path is not None and path.suffix.casefold() == ".lnk":
            path = shortcut_target(path)
            if path is not None and path.is_dir():
                return QUrl.fromLocalFile(str(path))
        self._path = None
        self._count = 0
        self._notice = ""
        try:
            if path is None:
                if url.isLocalFile() and url.toLocalFile():
                    raise GearScanError("快捷方式的目标已无法访问，请重新选择装备文件。")
                raise GearScanError("请选择电脑上的装备文件。")
            if self._data_root is None:
                self._folder = path.parent
            self._count = gear_count(path)
        except GearScanError as error:
            self._error = str(error)
        else:
            self._path = path
            self._error = ""
        self.changed.emit()
        if self._path is not None:
            self.selectionSucceeded.emit()
        return QUrl()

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

    @Slot()
    def refreshSelection(self):
        self._current_file()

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
