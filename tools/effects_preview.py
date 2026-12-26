"""Launch the visual comparison with in-memory task data and no emulator automation."""

from pathlib import Path
import sys
from tempfile import TemporaryDirectory

from PySide6.QtCore import QObject, Property, QRect, QTimer, QUrl, Signal, Slot
from PySide6.QtGui import QGuiApplication, QIcon
from PySide6.QtQml import QQmlApplicationEngine
from PySide6.QtQuick import QQuickWindow
from PySide6.QtQuickControls2 import QQuickStyle


ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from app.bookmarks import bookmark_evaluation
from app.console import ConsoleController
from app.controller import DemoController
from bot.items import BOOKMARK_PRICE, MEDAL_PRICE
from bot.luck import P_BK, P_MD


LUCK_EXAMPLES = {"lucky": (80, 8, 3), "double_lucky": (80, 4, 2), "euro": (80, 5, 1),
                 "typical": (100, 4, 1), "double_unlucky": (80, 1, 0),
                 "unlucky": (80, 0, 0), "small": (16, 1, 0)}


def counters(refreshes=0, bookmarks=0, medals=0):
    return {"refreshes": refreshes, "bookmarks": bookmarks, "medals": medals,
            "skystones": 3 * refreshes, "gold": BOOKMARK_PRICE * bookmarks + MEDAL_PRICE * medals}


def record(refreshes, bookmarks, medals, index):
    stats = counters(refreshes, bookmarks, medals)
    return {**stats, "mode": "real", "sort_at": index, "time": f"12月{index:02}日 19:32",
            "target": refreshes, "status": "已完成", "evaluation": bookmark_evaluation(stats)}


class PreviewInstallers(QObject):
    changed = Signal()
    installed = Signal(str, str, bool)

    def __init__(self, parent):
        super().__init__(parent)
        self._active = ""
        self._ready = set()
        self._progress = 0
        self._timer = QTimer(self, interval=130)
        self._timer.timeout.connect(self._advance)

    @Property("QVariantMap", notify=changed)
    def state(self):
        components = {}
        for name, filename, size in (("Fribbels", "FribbelsE7Optimizer.zip", 217533462),
                                     ("Java", "OpenJDK11U-jre_x64.msi", 31543296),
                                     ("Python", "python-amd64.exe", 26964224),
                                     ("Npcap", "npcap.exe", 1325256)):
            active = name == self._active
            ready = name in self._ready
            components[name] = {"file": filename, "size": size, "sources": "预览用安装包",
                                "canInstall": name != "Npcap", "prepared": ready,
                                "phase": "working" if active else "ready" if ready else "",
                                "received": round(size * self._progress / 8) if active else 0,
                                "hint": "模拟安装状态", "status": "正在模拟下载" if active
                                else "模拟下载完成" if ready else ""}
        return {"active": self._active, "components": components, "batch": {}, "folderError": ""}

    @Slot(str, bool)
    @Slot(str)
    def download(self, name, automatic=True):
        if self._active:
            return
        self._active = name
        self._progress = 0
        self._timer.start()
        self.changed.emit()

    def _advance(self):
        self._progress += 1
        if self._progress >= 8:
            self._ready.add(self._active)
            self.cancel()
        else:
            self.changed.emit()

    @Slot()
    def cancel(self):
        self._timer.stop()
        self._active = ""
        self.changed.emit()

    @Slot(str, QUrl)
    def useLocalFile(self, name, url):
        if url.isLocalFile():
            self._ready.add(name)
            self.changed.emit()

    @Slot(str)
    def install(self, name):
        self.download(name)

    @Slot(str)
    def openInstaller(self, name):
        self.download(name)

    @Slot()
    def openCacheFolder(self):
        pass


class PreviewEquipment(QObject):
    changed = Signal()
    selectionSucceeded = Signal()

    def __init__(self, folder, parent):
        super().__init__(parent)
        self._folder = folder
        self._selection = {}

    @Property("QVariantMap", notify=changed)
    def selection(self):
        return {"path": "", "name": "", "count": 0, "notice": "", "error": "", **self._selection}

    @Property(QUrl, constant=True)
    def folder(self):
        return QUrl.fromLocalFile(str(self._folder))

    @Slot(result=QUrl)
    def prepareGearFolder(self):
        return self.folder

    @Slot(QUrl, result=QUrl)
    def chooseFile(self, url):
        if url.isLocalFile():
            self._select(Path(url.toLocalFile()).name)
        return QUrl()

    @Slot()
    def example(self):
        self._select("gear.txt")

    def _select(self, name):
        self._selection = {"path": f"{self._folder / name}", "name": name, "count": 1710}
        self.changed.emit()
        self.selectionSucceeded.emit()

    def _notice(self, message):
        self._selection["notice"] = message
        self.changed.emit()

    @Slot()
    def openScore(self):
        self._notice("预览中的评分网页入口。")

    @Slot()
    def openFolder(self):
        self._notice("预览中的装备文件夹入口。")

    @Slot()
    def copyPath(self):
        self._notice("预览中的路径复制反馈。")


class PreviewToolbox(QObject):
    themeChanged = Signal()
    motionChanged = Signal()
    runChanged = Signal()
    devicesChanged = Signal()
    fribbelsEnvironmentChanged = Signal()
    gearSettingsChanged = Signal()
    historyChanged = Signal()
    gearReviewRequested = Signal()
    completionReady = Signal(str, str, str)
    taskAttentionReady = Signal(str, str, str)

    def __init__(self, folder):
        super().__init__()
        self.equipment = PreviewEquipment(folder, self)
        self._console = ConsoleController(folder, self)
        self._installers = PreviewInstallers(self)
        self._theme = "light"
        self._motion = True
        self._index = 0
        self._devices_checking = False
        self._checking = False
        self._executable = r"工具箱\data\programs\Fribbels\FribbelsE7Optimizer.exe"
        self._include_simulations = False
        self._include_abnormal = True
        self._recent = 500
        self._records = [record(n, b, m, i) for i, (n, b, m) in enumerate(
            [(80, 3, 1), (80, 8, 3), (100, 8, 3), (80, 0, 0), (100, 0, 0), (100, 0, 0), (80, 5, 1)], 1)]
        self._result = self._records[-1]
        self._visual_record = None
        self._target = 80
        self._tick_number = 0
        self._timer = QTimer(self, interval=690)
        self._timer.timeout.connect(self._tick)
        self.reset()
        for source, message, style in (("工具箱", "动效预览已启动", "normal"),
                                       ("刷取", "已打开秘密商店", "success"),
                                       ("刷取", "已购买 誓约书签", "bookmark"),
                                       ("刷取", "已购买 神秘奖牌", "medal")):
            self._console.append(source, message, style)

    @Property(QObject, constant=True)
    def console(self):
        return self._console

    @Property(QObject, constant=True)
    def fribbelsInstallers(self):
        return self._installers

    @Property(str, notify=themeChanged)
    def theme(self):
        return self._theme

    @Slot(str)
    def setTheme(self, value):
        if value != self._theme:
            self._theme = value
            self.themeChanged.emit()

    @Property(bool, notify=motionChanged)
    def animationsEnabled(self):
        return self._motion

    @Property(bool, notify=motionChanged)
    def startupAnimationEnabled(self):
        return self._motion

    @Slot()
    def toggleMotion(self):
        self._motion = not self._motion
        self.motionChanged.emit()

    @Property(str, constant=True)
    def settingsError(self):
        return ""

    @Property(bool, constant=True)
    def fastPreference(self):
        return True

    @Property(bool, constant=True)
    def resultPending(self):
        return False

    @Property("QVariantList", constant=True)
    def refreshOptions(self):
        return [30, 50, 100]

    @Property("QVariantList", constant=True)
    def recentWindows(self):
        return [200, 500, 1000]

    @Property("QVariantMap", constant=True)
    def dropRates(self):
        return {"bookmarks": P_BK, "medals": P_MD}

    @Slot(str, result=int)
    def parseRefreshCount(self, text):
        return DemoController.parseRefreshCount(self, text)

    @Slot(int, result="QVariantMap")
    def bookmarkEstimate(self, count):
        return DemoController.bookmarkEstimate(self, count)

    def estimatedSkystones(self, count):
        return 3 * count

    @Slot(QObject, result=QRect)
    def windowWorkArea(self, window):
        return DemoController.windowWorkArea(self, window)

    @Property("QVariantMap", notify=devicesChanged)
    def deviceInfo(self):
        choices = [{"index": 0, "label": "0 · MuMu 主实例"}, {"index": 1, "label": "1 · MuMu 测试实例"}]
        return {"selected": self._index, "selectedLabel": choices[self._index]["label"], "choices": choices,
                "directory": r"C:\MuMuPlayer", "checking": self._devices_checking, "error": ""}

    @Property(bool, notify=devicesChanged)
    def mumuLocationReady(self):
        return not self._devices_checking

    @Slot(int)
    def selectDevice(self, index):
        if index in (0, 1):
            self._index = index
            self.devicesChanged.emit()

    @Slot()
    def discoverDevices(self):
        self._devices_checking = True
        self.devicesChanged.emit()
        QTimer.singleShot(450, self, self._finish_device_check)

    def _finish_device_check(self):
        self._devices_checking = False
        self.devicesChanged.emit()

    @Slot(QUrl)
    def discoverDevicesAt(self, url):
        self.discoverDevices()

    @Property("QVariantMap", notify=gearSettingsChanged)
    def gearSettings(self):
        return {"executable": self._executable, "error": "", "locationReady": bool(self._executable), "waitComplete": True}

    @Property("QVariantMap", notify=fribbelsEnvironmentChanged)
    def fribbelsEnvironment(self):
        return {"checking": self._checking, "ready": not self._checking, "detected": "", "error": "",
                "restartRequired": False, "items": [{"name": name, "status": "就绪", "state": "ready",
                    "detail": detail, "needsDownload": False} for name, detail in (
                    ("Fribbels", "已找到工具箱内的程序"), ("Java", "64 位 Java 11"),
                    ("Python", "64 位 Python 3.12"), ("Npcap", "已安装驱动"))]}

    @Slot()
    def checkFribbelsEnvironment(self):
        self._checking = True
        self.fribbelsEnvironmentChanged.emit()
        QTimer.singleShot(630, self, self.cancelFribbelsEnvironmentCheck)

    @Slot()
    def cancelFribbelsEnvironmentCheck(self):
        self._checking = False
        self.fribbelsEnvironmentChanged.emit()

    @Slot(result=bool)
    def findManagedFribbels(self):
        return True

    @Slot(QUrl)
    def chooseFribbels(self, url):
        if url.isLocalFile():
            self._executable = url.toLocalFile()
            self.gearSettingsChanged.emit()

    @Slot()
    def useDetectedFribbels(self):
        self.checkFribbelsEnvironment()

    @Slot()
    def downloadMissingFribbelsInstallers(self):
        self._installers.download("Fribbels")

    @Property("QVariantList", notify=historyChanged)
    def history(self):
        return list(reversed(self._records))

    @Property("QVariantMap", notify=historyChanged)
    def latestRecord(self):
        return self._visual_record or self._records[-1]

    @Slot(str, result="QVariantMap")
    def luckExample(self, key):
        return record(*LUCK_EXAMPLES[key], 6)

    @Slot(str)
    def selectLuckExample(self, key):
        self._visual_record = self.luckExample(key)
        self.historyChanged.emit()

    @Slot(str)
    def playLuckExample(self, key):
        self._timer.stop()
        self._phase, self._mode, self._target = "running", "real", 100
        self._shop_ready = True
        self._stats = counters(*LUCK_EXAMPLES[key])
        self._status = "正在刷取秘密商店"
        self.runChanged.emit()

    @Property("QVariantMap", notify=runChanged)
    def latestResult(self):
        return self._result

    @Property("QVariantMap", notify=historyChanged)
    def historyInfo(self):
        def sum_records(rows):
            stats = {key: sum(row[key] for row in rows) for key in counters()}
            return {**stats, "runs": len(rows), "evaluation": bookmark_evaluation(stats)}

        points = [dict(row, single=row["evaluation"]["total"], recent=chunk["evaluation"]["total"],
                       recentRefreshes=chunk["refreshes"])
                  for index, row in enumerate(self._records)
                  for chunk in [sum_records(self._records[max(0, index - 2):index + 1])]]
        recent = sum_records(self._records[-2:] if self._recent == 200 else self._records)
        return {"summary": sum_records(self._records), "recentWindow": self._recent,
                "overview": {"recent": recent, "trend": points}, "page": 0, "pages": 1,
                "count": len(self._records), "error": "", "pending": False,
                "includeSimulations": self._include_simulations, "includeAbnormal": self._include_abnormal}

    @Slot(bool)
    def setHistoryIncludeSimulations(self, enabled):
        self._include_simulations = enabled
        self.historyChanged.emit()

    @Slot(bool)
    def setHistoryIncludeAbnormal(self, enabled):
        self._include_abnormal = enabled
        self.historyChanged.emit()

    @Slot(int)
    def setHistoryRecent(self, amount):
        self._recent = amount
        self.historyChanged.emit()

    @Slot()
    def prepareHistory(self):
        pass

    @Slot(int)
    def showHistoryPage(self, page):
        self.historyChanged.emit()

    @Property(str, notify=runChanged)
    def phase(self):
        return self._phase

    @Property(bool, notify=runChanged)
    def busy(self):
        return self._phase in ("running", "stopping")

    @Property("QVariantMap", notify=runChanged)
    def run(self):
        if self._mode == "equipment":
            return {"mode": "equipment", "steps": 5, **self._gear}
        return {**self._stats, "mode": self._mode, "target": self._target, "shopReady": self._shop_ready,
                "status": self._status, "evaluation": bookmark_evaluation(self._stats)}

    @Property("QVariantMap", notify=runChanged)
    def gearScan(self):
        return self._gear

    @Slot()
    def reset(self):
        self._timer.stop()
        self._mode, self._phase, self._status = "real", "idle", ""
        self._stats = counters()
        self._shop_ready = False
        self._gear = {"step": 0, "outcome": "", "detail": "", "logPath": "", "status": "", "canResume": False}
        self.runChanged.emit()

    @Slot(result=bool)
    def startGearScan(self):
        self.gearStep(1)
        self._timer.start()
        return True

    @Slot(result=bool)
    def resumeGearExport(self):
        self.gearStep(5)
        self._timer.start()
        return True

    @Slot(int, result=bool)
    def start(self, target):
        return self._start_refresh(target, "simulation")

    @Slot(int, bool, result=bool)
    def startBookmarks(self, target, fast):
        return self._start_refresh(target, "real")

    def _start_refresh(self, target, mode):
        self.reset()
        self._mode, self._phase, self._target = mode, "running", target
        self._status = "正在准备模拟刷取" if mode == "simulation" else "正在打开秘密商店"
        self._tick_number = 0
        self._timer.start()
        self.runChanged.emit()
        return True

    @Slot(bool)
    def shopStage(self, ready):
        self._timer.stop()
        self._phase, self._mode, self._target = "running", "real", 80
        self._shop_ready = ready
        self._status = "正在刷取秘密商店" if ready else "正在打开秘密商店"
        self._stats = counters(28, 2, 0) if ready else counters()
        self.runChanged.emit()

    @Slot(str)
    def reward(self, kind):
        if not self._shop_ready or self._mode == "equipment":
            self.shopStage(True)
        self._stats = counters(min(self._target, self._stats["refreshes"] + 3),
                               self._stats["bookmarks"] + (kind == "bookmark"),
                               self._stats["medals"] + (kind == "medal"))
        self._status = "已购买神秘奖牌" if kind == "medal" else "已购买誓约书签"
        self.runChanged.emit()

    @Slot(int)
    def gearStep(self, step):
        self._phase, self._mode = "running", "equipment"
        self._shop_ready = False
        self._gear = {**self._gear, "step": step, "outcome": "", "detail": "",
                      "status": ("准备 Fribbels", "正在启动 MuMu", "正在打开装备页",
                                 "正在停止扫描", "正在等待解析并保存")[step - 1]}
        self.runChanged.emit()

    @Slot(bool)
    def complete(self, gear):
        self._timer.stop()
        self._phase = "finished"
        if gear:
            self._mode = "equipment"
            self._gear = {**self._gear, "step": 5, "status": "装备获取完成", "outcome": "saved",
                          "detail": "已保存 1,710 件装备"}
            self.equipment.example()
            self.runChanged.emit()
            self.completionReady.emit("equipment", "装备获取完成", "已选中本次导出的 gear.txt，共 1,710 件装备。")
        else:
            sample = self._records[-1]
            self._mode, self._target = "real", sample["target"]
            self._finish_refresh(sample["bookmarks"], sample["medals"])

    def _finish_refresh(self, bookmarks, medals):
        self._timer.stop()
        self._phase, self._status = "finished", "刷取完成"
        self._stats = counters(self._target, bookmarks, medals)
        self._result = {**self._stats, "mode": self._mode, "target": self._target, "time": "预览记录",
                        "sort_at": 100, "status": "已完成", "evaluation": bookmark_evaluation(self._stats)}
        self.runChanged.emit()
        details = f"完成 {self._target} 刷，获得誓约书签 {bookmarks} 抽、神秘奖牌 {medals} 抽。"
        self.completionReady.emit(self._mode, self._status, details)

    def _tick(self):
        if self._mode == "equipment":
            if self._gear["step"] == 5:
                self.complete(True)
            else:
                self.gearStep(self._gear["step"] + 1)
            return
        self._tick_number += 1
        if self._tick_number == 4:
            self._finish_refresh(self._stats["bookmarks"], self._stats["medals"])
            return
        self._shop_ready = True
        self._stats = counters(max(1, round(self._target * self._tick_number / 4)),
                               int(self._tick_number >= 2), int(self._tick_number == 3 and self._target >= 2))
        self._status = ("正在刷取秘密商店", "已购买誓约书签", "已购买神秘奖牌")[self._tick_number - 1]
        self.runChanged.emit()

    @Slot(result=bool)
    def stop(self):
        self.reset()
        return True


def load_preview(folder, *, visuals=False):
    QQuickWindow.setDefaultAlphaBuffer(True)
    toolbox = PreviewToolbox(folder)
    engine = QQmlApplicationEngine()
    engine.setInitialProperties({"toolbox": toolbox, "equipment": toolbox.equipment, "visualPreview": visuals})
    engine.load(QUrl.fromLocalFile(str(ROOT / "tools" / "EffectsPreview.qml")))
    return engine, toolbox


def main():
    visuals = "--visuals" in sys.argv
    app = QGuiApplication([arg for arg in sys.argv if arg != "--visuals"])
    app.setApplicationName("e7灰风工具箱 · 视觉预览" if visuals else "e7灰风工具箱 · 动效预览")
    app.setWindowIcon(QIcon(str(ROOT / "app" / "assets" / "merurin.ico")))
    QQuickStyle.setStyle("Basic")
    with TemporaryDirectory(prefix="huifeng-effects-") as folder:
        engine, toolbox = load_preview(Path(folder), visuals=visuals)
        if not engine.rootObjects():
            return 1
        return app.exec()


if __name__ == "__main__":
    sys.exit(main())
