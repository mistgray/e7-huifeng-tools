import ctypes
from ctypes import wintypes
from datetime import datetime
import json
import logging
from pathlib import Path
import sqlite3
import sys
from uuid import uuid4

from PySide6.QtCore import QIODevice, QObject, Property, QRect, QSaveFile, QTimer, QUrl, Signal, Slot

from bot.items import BOOKMARK_AMOUNT, BOOKMARK_PRICE, MEDAL_AMOUNT, MEDAL_PRICE
from bot.luck import P_BK, P_MD

from . import __version__
from .bookmarks import BookmarkRequest, BookmarkWorker, DeviceQuery, bookmark_evaluation, read_bookmark_history, snapshot
from .console import ConsoleController
from .gear_acquisition import GearScanWorker, STEPS
from .history import END_STATUS, PAGE_SIZE, RECENT_CHOICES, TOTAL_FIELDS, DemoHistoryStore, SimulationProgress, display_record

THEMES = ("dark", "light")
REFRESH_OPTIONS = (30, 50, 100)
DEMO_STEPS = 24
SKYSTONES_PER_REFRESH = 3
# Counts and the estimated price are passed through Qt's signed int properties.
MAX_REFRESH_COUNT = (2 ** 31 - 1) // SKYSTONES_PER_REFRESH


def valid_refresh_count(count):
    return type(count) is int and 1 <= count <= MAX_REFRESH_COUNT


def fribbels_program(path):
    try:
        file = Path(path)
        name = "".join(part for part in file.stem.casefold() if part.isalnum())
        return file.is_absolute() and file.suffix.casefold() == ".exe" and name == "fribbelse7optimizer" and file.is_file()
    except (OSError, TypeError, ValueError):
        return False


def windows_animations_enabled():
    if sys.platform != "win32":
        return True
    enabled = wintypes.BOOL()
    # SPI_GETCLIENTAREAANIMATION reads the Windows Animations preference.
    if ctypes.windll.user32.SystemParametersInfoW(0x1042, 0, ctypes.byref(enabled), 0):
        return bool(enabled.value)
    return False


class DemoController(QObject):
    """Own the shared task state, regardless of which page is open."""

    themeChanged = Signal()
    motionChanged = Signal()
    runChanged = Signal()
    historyChanged = Signal()
    settingsErrorChanged = Signal()
    devicesChanged = Signal()
    gearSettingsChanged = Signal()
    gearExportReady = Signal(QUrl)
    gearReviewRequested = Signal()
    gearStarted = Signal(str, int)
    bookmarkStarted = Signal(str, int)
    completionReady = Signal(str, str, str, arguments=["mode", "title", "detail"])

    def __init__(self, config_path, parent=None, *, console=None):
        super().__init__(parent)
        self._config_path = config_path
        self._real_root = config_path.parent / "data" / "bookmarks"
        self._console = console if console is not None else ConsoleController(self._real_root.parent, self)
        self._console.append("工具箱", f"e7灰风工具箱 {__version__} 已启动")
        self._config = self._read_config()
        self._notify_on_completion = self._config.get("notify_on_completion") is not False
        stored_theme = self._config.get("theme")
        self._theme = stored_theme if stored_theme in THEMES else "light"
        self._animations_enabled = windows_animations_enabled()
        self._settings_error = ""
        saved_directory = self._config.get("mumu_dir")
        saved_index = self._config.get("mumu_index")
        self._device_path = saved_directory if isinstance(saved_directory, str) else ""
        self._device_index = saved_index if self._device_path and type(saved_index) is int and saved_index >= 0 else -1
        cached = self._config.get("mumu_instances")
        self._devices = [
            {"index": choice["index"], "label": choice["label"]} for choice in cached
            if isinstance(choice, dict) and type(choice.get("index")) is int and choice["index"] >= 0
            and isinstance(choice.get("label"), str)
        ] if self._device_path and isinstance(cached, list) else []
        if self._device_index >= 0 and all(choice["index"] != self._device_index for choice in self._devices):
            self._devices.append({"index": self._device_index, "label": f"实例 {self._device_index}"})
        self._device_error = ""
        self._device_query = None
        self._worker = None
        fribbels = self._config.get("fribbels_exe")
        self._fribbels = fribbels if fribbels_program(fribbels) else ""
        self._gear_settings_error = ""
        self._gear_state = {"status": "", "detail": "", "step": 0, "outcome": "", "logPath": ""}
        self._pending_gear_export = None
        self._run_mode = "simulation"
        self._real_stats = snapshot({})
        self._bookmark_ready = False
        self._bookmark_device_ready = False
        self._real_evaluation = {}
        self._include_simulations = False
        self._include_abnormal = True
        self._recent_window = 500
        self._history_overview_ready = False
        self._latest_real = {}
        self._history = []
        self._latest_result = {}
        self._pending_runs = []
        self._simulation_error = ""
        self._history_info = {
            "summary": dict.fromkeys(TOTAL_FIELDS, 0), "page": 0, "pages": 1,
            "count": 0, "error": "", "overview": {"recent": {}, "trend": []},
        }
        self._store = DemoHistoryStore(config_path.parent / "data" / "demo-history.sqlite")
        self._phase = "idle"
        self._target = 0
        self._refreshes = 0
        self._simulation = None
        self._step = 0
        self._status = ""

        self._tick_timer = QTimer(self)
        self._tick_timer.setInterval(650)
        self._tick_timer.timeout.connect(self._tick)
        self._stop_timer = QTimer(self)
        self._stop_timer.setSingleShot(True)
        self._stop_timer.setInterval(550)
        self._stop_timer.timeout.connect(self._finish_stopping)
        self._save_simulation_history()
        self._load_history(0, latest_real=True)

    def _read_config(self):
        try:
            with self._config_path.open(encoding="utf-8-sig") as stream:
                config = json.load(stream)
            if not isinstance(config, dict):
                raise ValueError("config.json must contain an object")
            return config
        except FileNotFoundError:
            return {}
        except (OSError, ValueError) as error:
            logging.warning("Could not read theme preferences: %s", error)
            return {}

    @Property(str, notify=themeChanged)
    def theme(self):
        return self._theme

    @Property(QObject, constant=True)
    def console(self):
        return self._console

    @Property(str, notify=settingsErrorChanged)
    def settingsError(self):
        return self._settings_error

    @Slot(str)
    def setTheme(self, theme):
        if theme not in THEMES or (theme == self._theme and not self._settings_error):
            return
        self._theme = theme
        self.themeChanged.emit()
        self._save_config({"theme": theme}, "主题未能保存，请检查程序目录是否可写。")

    def _save_config(self, updates, failure_text):
        config = {**self._config, **updates}
        data = (json.dumps(config, ensure_ascii=False, indent=2) + "\n").encode("utf-8")
        destination = QSaveFile(str(self._config_path))
        saved = False
        if destination.open(QIODevice.OpenModeFlag.WriteOnly):
            if destination.write(data) == len(data):
                saved = destination.commit()
            else:
                destination.cancelWriting()
        if saved:
            self._config = config
        else:
            logging.warning("Could not save theme preferences: %s", destination.errorString())
        error = "" if saved else failure_text
        if error != self._settings_error:
            self._settings_error = error
            self.settingsErrorChanged.emit()

    @Property(bool, notify=motionChanged)
    def animationsEnabled(self):
        return self._animations_enabled

    @Property(bool, notify=motionChanged)
    def startupAnimationEnabled(self):
        return self._animations_enabled and self._config.get("startup_animation") is not False

    @Slot()
    def refreshMotion(self):
        enabled = windows_animations_enabled()
        if enabled != self._animations_enabled:
            self._animations_enabled = enabled
            self.motionChanged.emit()

    @Property("QVariantList", constant=True)
    def refreshOptions(self):
        return list(REFRESH_OPTIONS)

    @Property("QVariantMap", constant=True)
    def dropRates(self):
        return {"bookmarks": P_BK, "medals": P_MD}

    @Property(bool, constant=True)
    def fastPreference(self):
        return self._config.get("fast_mode") is not False

    @Slot(int, result=int)
    def estimatedSkystones(self, refreshes):
        return refreshes * SKYSTONES_PER_REFRESH

    @Slot(int, result="QVariantMap")
    def bookmarkEstimate(self, refreshes):
        if not valid_refresh_count(refreshes):
            return {}
        bookmarks = round(refreshes * P_BK, 2)
        medals = round(refreshes * P_MD, 2)
        return {"skystones": self.estimatedSkystones(refreshes),
                "gold": round(bookmarks * BOOKMARK_PRICE + medals * MEDAL_PRICE),
                "bookmarks": bookmarks, "medals": medals}

    @Slot(str, result=int)
    def parseRefreshCount(self, value):
        text = value.strip()
        if not text.isdecimal() or len(text) > len(str(MAX_REFRESH_COUNT)):
            return 0
        count = int(text)
        return count if valid_refresh_count(count) else 0

    @Property(str, notify=runChanged)
    def phase(self):
        return self._phase

    @Property(bool, notify=runChanged)
    def busy(self):
        return self._phase in ("running", "stopping")

    @Property("QVariantMap", notify=runChanged)
    def run(self):
        if self._run_mode == "equipment":
            return {**self._gear_state, "mode": "equipment", "steps": len(STEPS)}
        if self._run_mode == "real":
            return {**self._real_stats, "status": self._status, "target": self._target, "mode": "real",
                    "evaluation": self._real_evaluation, "shopReady": self._bookmark_ready,
                    "deviceReady": self._bookmark_device_ready}
        counts = self._simulation.counts if self._simulation is not None else {"bookmarks": 0, "medals": 0}
        return {
            "status": self._status,
            "mode": "simulation",
            "refreshes": self._refreshes,
            "target": self._target,
            **counts,
            "gold": counts["bookmarks"] * BOOKMARK_PRICE + counts["medals"] * MEDAL_PRICE,
            "skystones": self.estimatedSkystones(self._refreshes),
        }

    @Property("QVariantList", notify=historyChanged)
    def history(self):
        return self._history

    @Property("QVariantMap", notify=historyChanged)
    def latestRecord(self):
        return self._latest_real

    @Property("QVariantMap", notify=runChanged)
    def latestResult(self):
        return self._latest_result

    @Property("QVariantMap", notify=historyChanged)
    def historyInfo(self):
        return {**self._history_info, "includeSimulations": self._include_simulations,
                "includeAbnormal": self._include_abnormal,
                "recentWindow": self._recent_window, "pending": bool(self._pending_runs),
                "error": self._simulation_error or self._history_info["error"]}

    @Property("QVariantList", constant=True)
    def recentWindows(self):
        return list(RECENT_CHOICES)

    @Property(bool, notify=historyChanged)
    def resultPending(self):
        return self._run_mode == "simulation" and bool(self._pending_runs)

    def _save_simulation_history(self):
        try:
            self._store.load_page(new_runs=self._pending_runs)
        except (OSError, sqlite3.Error, ValueError, KeyError) as error:
            logging.warning("Could not update simulation history: %s", error)
            self._simulation_error = ("本次结算暂未写入历史。请检查数据目录后重试。"
                                      if self._pending_runs else "无法读取模拟记录，请检查数据目录。")
        else:
            self._pending_runs.clear()
            self._simulation_error = ""

    def _load_history(self, page, *, overview=False, latest_real=False):
        try:
            view = read_bookmark_history(
                self._real_root, max(0, page), PAGE_SIZE,
                simulations=self._store.path if self._include_simulations else None,
                include_abnormal=self._include_abnormal,
                recent=self._recent_window if overview else None, latest_real=latest_real,
            )
        except (OSError, sqlite3.Error, ValueError, KeyError):
            logging.exception("Could not read bookmark history")
            self._history_info["error"] = "无法读取刷取历史，请检查数据目录。"
            if overview:
                self._history_overview_ready = False
                self._history = []
                self._history_info.update(summary=dict.fromkeys(TOTAL_FIELDS, 0), page=0, pages=1, count=0,
                                          overview={"recent": {}, "trend": []})
        else:
            self._history = view["rows"]
            self._history_info.update({key: view[key] for key in ("summary", "page", "pages", "count")})
            self._history_info["error"] = ""
            if latest_real:
                self._latest_real = view["latestReal"]
            if overview:
                self._history_info["overview"] = view["overview"]
                self._history_overview_ready = True
        self.historyChanged.emit()

    @Slot(bool)
    def setHistoryIncludeSimulations(self, enabled):
        if enabled != self._include_simulations:
            self._include_simulations = enabled
            self._load_history(0, overview=True)

    @Slot(bool)
    def setHistoryIncludeAbnormal(self, enabled):
        if enabled != self._include_abnormal:
            self._include_abnormal = enabled
            self._load_history(0, overview=True)

    @Slot(int)
    def setHistoryRecent(self, count):
        if count in RECENT_CHOICES and count != self._recent_window:
            self._recent_window = count
            self._load_history(self._history_info["page"], overview=True)

    @Slot()
    def prepareHistory(self):
        if not self._history_overview_ready:
            self._load_history(self._history_info["page"], overview=True)

    @Slot(int)
    def showHistoryPage(self, page):
        refresh_overview = not self._history_overview_ready or bool(self._simulation_error or self._history_info["error"])
        if self._simulation_error:
            self._save_simulation_history()
        self._load_history(page, overview=refresh_overview)

    @Property("QVariantMap", notify=devicesChanged)
    def deviceInfo(self):
        return {
            "checking": self._device_query is not None, "choices": self._devices,
            "directory": self._device_path, "selected": self._device_index, "error": self._device_error,
            "selectedLabel": next((choice["label"] for choice in self._devices
                                   if choice["index"] == self._device_index), ""),
        }

    @Slot()
    def discoverDevices(self):
        self._begin_device_query(self._device_path)

    @Slot(QUrl)
    def discoverDevicesAt(self, folder):
        if folder.isLocalFile() and folder.toLocalFile():
            self._begin_device_query(folder.toLocalFile())

    def _begin_device_query(self, directory):
        if self.busy or self._device_query is not None:
            return
        self._console.append("工具箱", "正在检测 MuMu 实例")
        self._device_error = ""
        self._device_query = DeviceQuery(directory, self)
        self._device_query.finished.connect(self._devices_ready)
        self.devicesChanged.emit()
        self._device_query.start()

    @Slot()
    def _devices_ready(self):
        query = self._device_query
        result = query.result
        self._device_query = None
        query.deleteLater()
        self._device_error = result.get("error", "")
        if not self._device_error:
            directory, choices = result["directory"], result["choices"]
            previous = self._device_index if self._device_path and Path(self._device_path) == Path(directory) else -1
            if previous >= 0:
                selected = previous if any(choice["index"] == previous for choice in choices) else -1
            else:
                selected = choices[0]["index"] if len(choices) == 1 else -1
            self._device_path, self._devices, self._device_index = directory, choices, selected
            self._save_device_settings()
            self._console.append("工具箱", f"MuMu 检测完成，共找到 {len(choices)} 个实例")
        else:
            self._console.append("工具箱", self._device_error, "warning")
        self.devicesChanged.emit()

    @Slot(int)
    def selectDevice(self, index):
        if not self.busy and self._device_query is None and any(device["index"] == index for device in self._devices):
            self._device_index = index
            self._save_device_settings()
            self.devicesChanged.emit()

    def _save_device_settings(self):
        self._save_config(
            {"mumu_dir": self._device_path, "mumu_index": self._device_index, "mumu_instances": self._devices},
            "MuMu 设置未能保存，请检查程序目录。",
        )

    @Property("QVariantMap", notify=gearSettingsChanged)
    def gearSettings(self):
        return {"executable": self._fribbels, "error": self._gear_settings_error}

    @Property("QVariantMap", notify=runChanged)
    def gearScan(self):
        return {**self._gear_state, "canResume": not self.busy and self._pending_gear_export is not None}

    def log_task_window(self, message):
        source = "装备小窗" if self._run_mode == "equipment" else "刷取小窗"
        self._console.append(source, message)

    @Slot(QObject, result=QRect)
    def windowWorkArea(self, window):
        screen = window.screen() if window is not None else None
        return screen.availableGeometry() if screen is not None else QRect()

    @Slot(QUrl)
    def chooseFribbels(self, url):
        if self.busy:
            return
        file = url.toLocalFile() if url.isLocalFile() else ""
        if not fribbels_program(file):
            self._gear_settings_error = "请选择已安装的 FribbelsE7Optimizer.exe。"
        else:
            self._fribbels = file
            self._gear_settings_error = ""
            self._save_config({"fribbels_exe": file}, "Fribbels 路径未能保存，请检查程序目录。")
        self.gearSettingsChanged.emit()

    @Slot(result=bool)
    def startGearScan(self):
        if self.busy or self._device_query is not None or self._device_index < 0 or not self._device_path:
            return False
        if not fribbels_program(self._fribbels):
            self._gear_settings_error = "Fribbels 程序已无法访问，请重新选择。"
            self._console.append("装备获取", self._gear_settings_error, "warning")
            self._fribbels = ""
            self.gearSettingsChanged.emit()
            return False
        config = {"mumu_index": self._device_index, "mumu_dir": self._device_path}
        self._pending_gear_export = None
        return self._run_gear_worker(GearScanWorker(config, self._fribbels, self._real_root.parent, self))

    @Slot(result=bool)
    def resumeGearExport(self):
        if self.busy or self._pending_gear_export is None:
            return False
        return self._run_gear_worker(GearScanWorker(
            {}, "", self._real_root.parent, self, pending_export=self._pending_gear_export,
        ), resume=True)

    def _run_gear_worker(self, worker, *, resume=False):
        self._worker = worker
        self._worker.updated.connect(self._gear_progress)
        self._worker.logLine.connect(self._console.append)
        self._worker.finished.connect(self._gear_finished)
        self._phase, self._run_mode = "running", "equipment"
        self._gear_state = {
            "status": "正在继续导出" if resume else "正在准备装备扫描",
            "detail": "", "step": len(STEPS) if resume else 0, "outcome": "", "logPath": "",
        }
        self._console.append("装备获取", self._gear_state["status"])
        self.runChanged.emit()
        target = ("", -1) if resume else (self._device_path, self._device_index)
        self.gearStarted.emit(*target)
        self._worker.start()
        return True

    @Slot(dict)
    def _gear_progress(self, updates):
        if self._run_mode != "equipment" or not self.busy:
            return
        if self._phase == "stopping":
            updates = {key: value for key, value in updates.items() if key != "status"}
        self._gear_state = {**self._gear_state, **updates}
        self.runChanged.emit()

    @Slot()
    def _gear_finished(self):
        worker = self._worker
        self._worker = None
        result = worker.result
        self._pending_gear_export = worker.pending_export
        worker.deleteLater()
        self._gear_state = {**self._gear_state, **result}
        self._phase = "finished"
        if result.get("outcome") == "saved":
            self.gearExportReady.emit(QUrl.fromLocalFile(result["path"]))
        self.runChanged.emit()
        if result.get("outcome") in ("pending", "stopped"):
            self.gearReviewRequested.emit()
        elif self._notify_on_completion and result.get("outcome") == "saved":
            self.completionReady.emit("equipment", "装备获取已完成", f"已保存 {result['count']:,} 件装备。")

    @Slot(int, bool, result=bool)
    def startBookmarks(self, target, fast):
        if (self.busy or self._device_query is not None or self._device_index < 0
                or not self._device_path or not valid_refresh_count(target)):
            return False
        self._save_config(
            {"fast_mode": fast},
            "刷取设置未能保存，请检查程序目录是否可写。",
        )
        request = BookmarkRequest(self._device_path, self._device_index, target, fast)
        self._worker = BookmarkWorker(request, self._real_root, self)
        self._worker.updated.connect(self._bookmark_progress)
        self._worker.logLine.connect(self._console.append)
        self._worker.finished.connect(self._bookmark_finished)
        self._phase, self._run_mode = "running", "real"
        self._target = target
        self._status = "正在核对 MuMu 设备"
        self._bookmark_ready = False
        self._bookmark_device_ready = False
        self._real_stats = snapshot({})
        self._real_evaluation = bookmark_evaluation(self._real_stats)
        mode = "快速模式" if fast else "普通模式"
        self._console.append("刷取", f"开始刷取 · 计划 {target:,} 次 · {mode}")
        self.runChanged.emit()
        self.bookmarkStarted.emit(request.directory, request.index)
        self._worker.start()
        return True

    @Slot(dict)
    def _bookmark_progress(self, updates):
        if self._run_mode != "real" or not self.busy or self._worker is None:
            return
        if "status" in updates and self._phase == "running":
            self._status = updates["status"]
        if "refreshes" in updates:
            self._real_stats = {key: updates[key] for key in self._real_stats}
        if "evaluation" in updates:
            self._real_evaluation = updates["evaluation"]
        if updates.get("shopReady"):
            self._bookmark_ready = True
        if updates.get("deviceReady"):
            self._bookmark_device_ready = True
        self.runChanged.emit()

    @Slot()
    def _bookmark_finished(self):
        worker = self._worker
        self._worker = None
        result = worker.result
        worker.deleteLater()
        self._phase = "finished"
        self._bookmark_ready = False
        self._latest_result = result
        self._status = result["status"]
        self._real_stats = {key: result[key] for key in ("refreshes", "bookmarks", "medals", "skystones", "gold")}
        self._real_evaluation = result.get("evaluation", {})
        self._load_history(0, overview=self._history_overview_ready, latest_real=True)
        self.runChanged.emit()
        if self._notify_on_completion and self._status == "已完成":
            self.completionReady.emit("real", "刷取已完成", f"本次刷新 {result['refreshes']:,} 次。")

    @Slot(int, result=bool)
    def start(self, target):
        if self.busy or not valid_refresh_count(target):
            return False
        self._run_mode = "simulation"
        self._phase = "running"
        self._status = "模拟刷取中"
        self._target = target
        self._refreshes = self._step = 0
        self._simulation = SimulationProgress()
        self._console.append("模拟刷取", f"开始模拟 · 计划 {target:,} 次")
        self._tick_timer.start()
        self.runChanged.emit()
        return True

    @Slot(result=bool)
    def stop(self):
        if self._phase != "running":
            return False
        self._phase = "stopping"
        self._status = "正在停止"
        if self._run_mode == "equipment":
            self._gear_state = {**self._gear_state, "status": "正在停止装备获取", "detail": "正在结束当前操作"}
        if self._worker is not None:
            self._worker.stop_event.set()
        else:
            self._tick_timer.stop()
            self._stop_timer.start()
        self.runChanged.emit()
        return True

    def _tick(self):
        if self._phase != "running":
            return
        self._step += 1
        steps = min(self._target, DEMO_STEPS)
        self._refreshes = self._target * self._step // steps
        self._simulation.advance(self._refreshes)
        if self._step == steps:
            self._finish("completed")
        else:
            self.runChanged.emit()

    def _finish_stopping(self):
        if self._phase == "stopping":
            self._finish("stopped")

    def _finish(self, status):
        self._tick_timer.stop()
        self._phase = "finished"
        self._status = END_STATUS[status]
        record = {
            **self.run,
            "run_id": uuid4().hex,
            "ended_at": datetime.now().astimezone().isoformat(timespec="seconds"),
            "status": status,
            "bookmarks": self._simulation.counts["bookmarks"] * BOOKMARK_AMOUNT,
            "medals": self._simulation.counts["medals"] * MEDAL_AMOUNT,
            "stats_json": json.dumps({"simulation_hits": self._simulation.recent_hits()}),
        }
        self._latest_result = display_record(record)
        self._latest_result["evaluation"] = bookmark_evaluation(self._latest_result)
        self._console.append("模拟刷取", f"{self._status} · 已刷新 {self._refreshes:,} 次")
        self._pending_runs.append(record)
        self._save_simulation_history()
        if self._include_simulations:
            self._load_history(0, overview=self._history_overview_ready)
        else:
            self.historyChanged.emit()
        self.runChanged.emit()
        if self._notify_on_completion and status == "completed":
            self.completionReady.emit("simulation", "模拟刷取已完成", f"本次模拟刷新 {self._refreshes:,} 次。")
