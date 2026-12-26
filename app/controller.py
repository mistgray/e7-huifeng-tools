from contextlib import nullcontext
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

from bot.fribbels_deploy import complete_fribbels, managed_fribbels, windows_boot_time
from bot.fribbels_environment import COMPONENTS, fribbels_program
from bot.items import BOOKMARK_AMOUNT, BOOKMARK_PRICE, MEDAL_AMOUNT, MEDAL_PRICE
from bot.luck import P_BK, P_MD
from bot.mumu import MuMuError, installation_files

from . import __version__
from .bookmarks import (
    BookmarkRequest, BookmarkWorker, DeviceQuery, acquire_device_task_lock, bookmark_evaluation, read_bookmark_history, snapshot,
)
from .console import ConsoleController
from .fribbels_setup import FribbelsInstallers
from .gear_acquisition import FribbelsEnvironmentCheck, GearScanWorker, STEPS
from .history import END_STATUS, PAGE_SIZE, RECENT_CHOICES, TOTAL_FIELDS, DemoHistoryStore, SimulationProgress, display_record
from .storage import CLEANUP_TYPES, IMPORTANT_CLEANUP_TYPES, LocalStorage

THEMES = ("dark", "light")
GAME_GUIDE = ("game", "gameMenu", "gameDisplay", "gameLobbyMode", "gameLobbySettings", "gameCafe")
ONBOARDING_STEPS = {
    "gameTutorial": ("done",),
    "home": ("shopLocation", "gearLocation", "start", "done"),
    "shop": (
        "why", "setup", "practiceAuto", "practice", "practiceDirectory", "practiceInstance", "practiceConfirm",
        *GAME_GUIDE, "controls", "done",
    ),
    "gear": ("why", "setup", "practiceAuto", "practice", "practiceIntro", "practiceProgram",
             "practiceEnvironment", "practiceInstall", "practiceConfirm", *GAME_GUIDE, "auto", "file", "done"),
    "history": ("summary", "done"),
    "scoreHistory": ("overview", "import", "done"),
}
REFRESH_OPTIONS = (30, 50, 100)
DEMO_STEPS = 24
DEMO_INTERVAL_MS = 250
DEMO_SETTLE_MS = 540
SKYSTONES_PER_REFRESH = 3
# Counts and the estimated price are passed through Qt's signed int properties.
MAX_REFRESH_COUNT = (2 ** 31 - 1) // SKYSTONES_PER_REFRESH


def valid_refresh_count(count):
    return type(count) is int and 1 <= count <= MAX_REFRESH_COUNT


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
    storageChanged = Signal()
    cleanupSucceeded = Signal(str)
    equipmentFilesChanged = Signal()
    scoreFilesChanged = Signal()
    onboardingChanged = Signal()
    settingsErrorChanged = Signal()
    devicesChanged = Signal()
    gearSettingsChanged = Signal()
    fribbelsEnvironmentChanged = Signal()
    gearExportReady = Signal(QUrl)
    gearScoreRequested = Signal(QUrl)
    gearScoreCancelRequested = Signal()
    gearWindowCloseRequested = Signal(str, int)
    gearReviewRequested = Signal()
    gearStarted = Signal(str, int)
    bookmarkStarted = Signal(str, int)
    completionReady = Signal(str, str, str, arguments=["mode", "title", "detail"])
    taskAttentionReady = Signal(str, str, str, arguments=["mode", "title", "detail"])

    def __init__(self, config_path, parent=None, *, console=None):
        super().__init__(parent)
        self._config_path = config_path
        self._real_root = config_path.parent / "data" / "bookmarks"
        self._console = console if console is not None else ConsoleController(self._real_root.parent, self)
        self._storage = LocalStorage(self._real_root.parent, self._console.filename)
        self._cleanup_plan = None
        self._storage_message = ""
        self._console.append("工具箱", f"e7灰风工具箱 {__version__} 已启动")
        self._config = self._read_config()
        # Keep the acknowledgment from earlier versions of the confirmation.
        self._gear_scan_wait_complete = self._config.get("gear_scan_notice_seen") is True
        self._gear_scoring_allowed = self._config.get("gear_scoring_allowed") is True
        saved_guides = self._config.get("onboarding_v1")
        if isinstance(saved_guides, dict) and saved_guides.get("shop") == "gameClickEffects":
            saved_guides["shop"] = "gameLobbyMode"
        self._onboarding_progress = {
            page: saved_guides[page] for page, steps in ONBOARDING_STEPS.items()
            if isinstance(saved_guides, dict) and saved_guides.get(page) in steps
        }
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
        self._device_location_missing = False
        self._device_query = None
        self._worker = None
        fribbels = self._config.get("fribbels_exe")
        if self._config.get("fribbels_managed") is True:
            fribbels = str(managed_fribbels(self._real_root.parent))
        self._fribbels = fribbels if fribbels_program(fribbels) else ""
        self._gear_settings_error = ""
        self._fribbels_check = None
        saved_environment = self._config.get("fribbels_environment")
        items = saved_environment.get("items") if isinstance(saved_environment, dict) else None
        self._fribbels_environment = saved_environment if isinstance(items, list) and all(
            isinstance(item, dict) and item.get("name") in COMPONENTS and item.get("state") in ("ready", "warning")
            for item in items
        ) else {}
        self._fribbels_verified = False
        self._fribbels_restart_boot = self._config.get("fribbels_restart_boot")
        self._fribbels_installers = FribbelsInstallers(self._real_root.parent / "installers" / "fribbels", self)
        self._fribbels_recheck_pending = False
        self._fribbels_installers.installed.connect(self._fribbels_installation_finished)
        self._fribbels_installers.changed.connect(self._recheck_after_install)
        self.runChanged.connect(self._recheck_after_install)
        self._gear_state = {"status": "", "detail": "", "step": 0, "steps": len(STEPS), "outcome": "", "logPath": ""}
        self._pending_gear_export = None
        self._score_after_export = False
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

    @Property("QVariantMap", notify=onboardingChanged)
    def onboardingProgress(self):
        return self._onboarding_progress

    @Slot(str, str)
    def setOnboardingStep(self, page, step):
        if step not in ONBOARDING_STEPS.get(page, ()) or self._onboarding_progress.get(page) == step:
            return
        self._save_onboarding({**self._onboarding_progress, page: step})

    @Slot(str)
    def replayChapter(self, chapter):
        if chapter in ONBOARDING_STEPS:
            self._save_onboarding({k: v for k, v in self._onboarding_progress.items() if k != chapter})

    @Slot()
    def resetOnboarding(self):
        self._save_onboarding({})

    @Slot(result=bool)
    def resetSetup(self):
        if (self.busy or self._device_query is not None or self._fribbels_check is not None
                or self._fribbels_installers.busy):
            return False
        # A system installer may still require a reboot even after a local reset.
        cleared = {"mumu_dir", "mumu_index", "mumu_instances", "fribbels_exe",
                   "fribbels_managed", "fribbels_environment", "gear_scan_notice_seen",
                   "gear_scoring_allowed", "onboarding_v1"}
        if not self._save_config({}, "重置失败，请检查程序目录是否可写。", remove=cleared):
            return False
        self._device_path = self._device_error = ""
        self._device_index = -1
        self._devices = []
        self._device_location_missing = False
        self._fribbels = self._gear_settings_error = ""
        self._fribbels_environment = {}
        self._fribbels_verified = self._fribbels_recheck_pending = False
        self._gear_scan_wait_complete = self._gear_scoring_allowed = False
        self._onboarding_progress = {}
        self.devicesChanged.emit()
        self.gearSettingsChanged.emit()
        self.fribbelsEnvironmentChanged.emit()
        self.onboardingChanged.emit()
        return True

    @Slot(str, result=str)
    def onboardingSetupIssue(self, chapter):
        if self._device_query is not None:
            return "MuMu 正在检测，请等检测完成。"
        if not self._device_path or self._device_location_missing:
            return "请检测 MuMu，或者手动选择安装目录。"
        if self._device_error:
            return "请重新检测 MuMu，确认实例列表能够读取。"
        if self._device_index < 0:
            return "请先选择安装了国服《第七史诗》的 MuMu 实例。"
        try:
            installation_files(self._device_path)
        except MuMuError as error:
            return str(error)

        if chapter == "gear":
            if self._fribbels_restart_required():
                return "请重启 Windows，然后回到设置复检。"
            if self._fribbels_check is not None or self._fribbels_installers.busy:
                return "装备环境正在检查或安装，请等它完成。"
            if not fribbels_program(self._fribbels):
                return "请先选择或安装 Fribbels 程序。"
            if not self._fribbels_ready():
                return "请检查 Fribbels、Java、Python 和 Npcap，补齐缺少的项目。"
        return ""

    def _save_onboarding(self, progress):
        self._onboarding_progress = progress
        self._save_config({"onboarding_v1": progress}, "引导进度未能保存，请检查程序目录是否可写。")
        self.onboardingChanged.emit()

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

    def _save_config(self, updates, failure_text, *, remove=()):
        config = {**self._config, **updates}
        for key in remove:
            config.pop(key, None)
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
            logging.warning("Could not save config: %s", destination.errorString())
        error = "" if saved else failure_text
        if error != self._settings_error:
            self._settings_error = error
            self.settingsErrorChanged.emit()
        return saved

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
            return {**self._gear_state, "mode": "equipment"}
        if self._run_mode == "real":
            return {**self._real_stats, "status": self._status, "target": self._target, "mode": "real",
                    "evaluation": self._real_evaluation, "shopReady": self._bookmark_ready,
                    "deviceReady": self._bookmark_device_ready}
        counts = self._simulation.counts if self._simulation is not None else {"bookmarks": 0, "medals": 0}
        return {
            "status": self._status,
            "mode": "simulation",
            "skipping": self._phase == "running" and self._refreshes == self._target,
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

    @Property(str, constant=True)
    def version(self):
        return __version__

    @Property("QVariantList", constant=True)
    def cleanupTypes(self):
        return [{"key": key, "label": label, "important": key in IMPORTANT_CLEANUP_TYPES}
                for key, label in CLEANUP_TYPES.items()]

    @Property(str, notify=storageChanged)
    def storageMessage(self):
        return self._storage_message

    def _pending_equipment_folder(self):
        return self._pending_gear_export.directory.resolve() if self._pending_gear_export else None

    @Slot("QVariantList", str, result="QVariantMap")
    def previewCleanup(self, types, run_id):
        return self._preview_cleanup(types, run_id=run_id)

    @Slot(str, result="QVariantMap")
    def previewScoreCleanup(self, score_id):
        if not score_id:
            self._cleanup_plan = None
            return {"error": "找不到这条装备评分记录。"}
        return self._preview_cleanup(["scores"], score_id=score_id)

    @Slot(str, "QVariantList", result="QVariantMap")
    def previewRecordCleanup(self, kind, keys):
        if kind not in ("history", "scores") or not keys or any(not isinstance(key, str) or not key for key in keys):
            self._cleanup_plan = None
            return {"error": "请选择要删除的记录。"}
        return self._preview_cleanup([kind], run_ids=keys if kind == "history" else (),
                                     score_ids=keys if kind == "scores" else ())

    def _preview_cleanup(self, types, **scope):
        self._cleanup_plan = None
        if self.busy:
            return {"error": "请等当前任务结束后再清理。"}
        try:
            plan = self._storage.plan(types, self._pending_equipment_folder(), **scope)
        except (OSError, sqlite3.Error, ValueError) as error:
            return {"error": f"无法统计清理内容。{error}"}
        if not plan.files and not plan.records:
            return {"error": "所选类型没有可清理的内容。"}
        self._cleanup_plan = plan
        return plan.summary()

    @Slot(result=str)
    def executeCleanup(self):
        plan, self._cleanup_plan = self._cleanup_plan, None
        if plan is None or self.busy:
            return "请等当前任务结束后重新选择清理内容。"
        lock = None
        try:
            lock = acquire_device_task_lock(self._real_root)
            archive_lock = self._storage.score_archive.locked() if "scores" in plan.types else nullcontext()
            with archive_lock:
                current = self._storage.plan(plan.types, self._pending_equipment_folder(), run_ids=plan.run_ids,
                                             score_ids=plan.score_ids)
                # OCR can replace the metadata while the confirmation is open.
                if plan.score_ids:
                    changed = plan.score_groups != current.score_groups or any(
                        info != current.files.get(file) for file, info in plan.files.items() if file.name != "score.json")
                else:
                    changed = plan != current
                if changed:
                    return "待删除的文件或记录有变化，请重新选择。"
                cleaned, failures = self._storage.execute(current)
        except (OSError, sqlite3.Error, MuMuError, ValueError) as error:
            return f"清理未完成。{error}"
        finally:
            if lock is not None:
                lock.unlock()
        if plan.records and not failures:
            self._load_history(self._history_info["page"], overview=True, latest_real=True)
        if "exports" in plan.types:
            self.equipmentFilesChanged.emit()
        if "scores" in plan.types:
            self.scoreFilesChanged.emit()
        if failures:
            result = f"已删除 {cleaned} 个文件，另有 {failures} 个文件删除失败。"
            if plan.records:
                result += "所选刷取记录仍可查看。"
        else:
            result = f"已删除 {cleaned} 个文件"
            if plan.records:
                result += f"、{len(plan.records)} 条刷取记录"
            result += "。"
        self._storage_message = result
        self.storageChanged.emit()
        if not failures:
            self.cleanupSucceeded.emit("已删除所选记录" if plan.run_ids or plan.score_ids else "已清理所选本地数据")
        return result if failures else ""

    @Slot(str, bool, result=str)
    def pinHistoryRecord(self, run_id, pinned):
        try:
            with self._storage.history() as store:
                if not store.pin_history(run_id, pinned):
                    return "找不到这条刷取记录。"
        except (OSError, sqlite3.Error, ValueError) as error:
            return f"未能更新置顶状态。{error}"
        self._load_history(0 if pinned else self._history_info["page"])
        return ""

    @Property("QVariantMap", notify=devicesChanged)
    def deviceInfo(self):
        return {
            "ready": self.mumuLocationReady and self._device_index >= 0,
            "checking": self._device_query is not None, "choices": self._devices,
            "directory": self._device_path, "selected": self._device_index, "error": self._device_error,
            "locationMissing": self._device_location_missing,
            "selectedLabel": next((choice["label"] for choice in self._devices
                                   if choice["index"] == self._device_index), ""),
        }

    @Property(bool, notify=devicesChanged)
    def mumuLocationReady(self):
        if not self._device_path or self._device_query is not None or self._device_error:
            return False
        try:
            installation_files(self._device_path)
        except MuMuError:
            return False
        return True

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
        self._device_location_missing = False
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
        self._device_location_missing = result.get("locationMissing", False)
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
        return {
            "executable": self._fribbels,
            "error": self._gear_settings_error,
            "locationReady": fribbels_program(self._fribbels),
            "waitComplete": self._gear_scan_wait_complete,
            "scoreAllowed": self._gear_scoring_allowed,
        }

    @Slot()
    def allowGearScoring(self):
        if not self._gear_scoring_allowed:
            self._gear_scoring_allowed = True
            self._save_config({"gear_scoring_allowed": True}, "百里评分授权未能保存，请检查程序目录是否可写。")
            self.gearSettingsChanged.emit()

    @Slot()
    def completeGearScanWait(self):
        if self._gear_scan_wait_complete:
            return
        self._gear_scan_wait_complete = True
        self._save_config({"gear_scan_notice_seen": True}, "装备获取确认状态未能保存，请检查程序目录是否可写。")
        self.gearSettingsChanged.emit()

    @Property(QObject, constant=True)
    def fribbelsInstallers(self):
        return self._fribbels_installers

    @Property("QVariantMap", notify=fribbelsEnvironmentChanged)
    def fribbelsEnvironment(self):
        checking = self._fribbels_check is not None
        result = self._fribbels_environment
        return {
            "checking": checking,
            "error": result.get("error", ""),
            "verified": self._fribbels_verified,
            "ready": self._fribbels_ready() and fribbels_program(self._fribbels),
            "restartRequired": self._fribbels_restart_required(),
            "detected": result.get("checkedExecutable", "") if not self._fribbels else "",
            "items": result.get("items") or [
                {"name": name, "state": "idle", "status": "检查中" if checking else "未检查", "detail": ""}
                for name in COMPONENTS
            ],
        }

    def _fribbels_restart_required(self):
        boot = self._fribbels_restart_boot
        return type(boot) is int and abs(boot - windows_boot_time()) <= 5

    def _fribbels_ready(self):
        checked = self._fribbels_environment.get("checkedExecutable", "")
        return (self._fribbels_verified and self._fribbels_check is None and bool(self._fribbels and checked)
                and Path(self._fribbels) == Path(checked) and not self._fribbels_restart_required()
                and {item["name"] for item in self._fribbels_environment.get("items", [])
                     if item["state"] == "ready"} == set(COMPONENTS))

    def _needed_fribbels_installers(self):
        return [item["name"] for item in self._fribbels_environment.get("items", []) if item.get("needsDownload")]

    @Slot()
    def downloadMissingFribbelsInstallers(self):
        if not self.busy and self._fribbels_check is None and self._fribbels_verified:
            self._fribbels_installers.download_many(self._needed_fribbels_installers())

    @Slot()
    def checkFribbelsEnvironment(self):
        if self.busy or self._fribbels_check is not None or self._fribbels_installers.busy:
            return
        self._fribbels_verified = False
        candidate = self._fribbels or managed_fribbels(self._real_root.parent)
        executable = str(candidate) if fribbels_program(candidate) else ""
        self._fribbels_check = FribbelsEnvironmentCheck(executable, self._fribbels_installers.cache_directory, self)
        self._fribbels_check.finished.connect(self._fribbels_environment_ready)
        self.fribbelsEnvironmentChanged.emit()
        self._fribbels_check.start()

    @Slot()
    def cancelFribbelsEnvironmentCheck(self):
        if self._fribbels_check is not None:
            self._fribbels_check.stop_event.set()

    @Slot()
    def _fribbels_environment_ready(self):
        check = self._fribbels_check
        self._fribbels_check = None
        result = check.result
        self._fribbels_verified = bool(result.get("items")) and not result.get("error") and not check.stop_event.is_set()
        program_changed = False
        if self._fribbels_verified:
            self._fribbels_environment = result
            updates = {"fribbels_environment": result}
            program = result.get("checkedExecutable", "")
            program_changed = fribbels_program(program) and Path(program) != Path(self._fribbels)
            if program_changed:
                updates.update(self._set_fribbels_path(program))
            if self._fribbels_restart_boot is not None and not self._fribbels_restart_required():
                self._fribbels_restart_boot = None
                updates["fribbels_restart_boot"] = None
            self._save_config(updates, "Fribbels 检查结果未能保存，请检查程序目录是否可写。")
        elif result.get("error"):
            self._fribbels_environment = result
        if check.cached_installers is not None:
            self._fribbels_installers.apply_cache_check(check.cached_installers)
        check.deleteLater()
        if program_changed:
            self.gearSettingsChanged.emit()
        self.fribbelsEnvironmentChanged.emit()

    @Slot(str, str, bool)
    def _fribbels_installation_finished(self, name, executable, restart_required):
        self._fribbels_verified = False
        if executable and fribbels_program(executable):
            self._select_fribbels(executable)
        if restart_required:
            self._fribbels_restart_boot = windows_boot_time()
            self._save_config({"fribbels_restart_boot": self._fribbels_restart_boot}, "未能保存 Fribbels 重启状态。")
        status = "已安装，等待 Windows 重启" if restart_required else "已安装"
        self._console.append("装备配置", f"{name} {status}")
        self._fribbels_recheck_pending = True
        self.fribbelsEnvironmentChanged.emit()
        self._recheck_after_install()

    @Slot()
    def _recheck_after_install(self):
        if (self._fribbels_recheck_pending and not self.busy and self._fribbels_check is None
                and not self._fribbels_installers.busy):
            self._fribbels_recheck_pending = False
            self.checkFribbelsEnvironment()

    @Slot()
    def useDetectedFribbels(self):
        if not self._fribbels:
            executable = self._fribbels_environment.get("checkedExecutable", "")
            if executable:
                self.chooseFribbels(QUrl.fromLocalFile(executable))

    @Slot(result=bool)
    def findManagedFribbels(self):
        if self.busy or self._fribbels_check is not None or self._fribbels_installers.busy:
            return False
        program = managed_fribbels(self._real_root.parent)
        try:
            if not complete_fribbels(program):
                return False
        except OSError:
            return False
        self._select_fribbels(str(program))
        self.checkFribbelsEnvironment()
        return True

    @Property("QVariantMap", notify=runChanged)
    def gearScan(self):
        return {**self._gear_state, "resumeWithScore": self._score_after_export,
                "canResume": not self.busy and self._pending_gear_export is not None}

    def log_task_window(self, message):
        source = "装备小窗" if self._run_mode == "equipment" else "刷取小窗"
        self._console.append(source, message)

    @Slot(QObject, result=QRect)
    def windowWorkArea(self, window):
        screen = window.screen() if window is not None else None
        return screen.availableGeometry() if screen is not None else QRect()

    @Slot(QUrl)
    def chooseFribbels(self, url):
        if self.busy or self._fribbels_check is not None or self._fribbels_installers.busy:
            return
        file = url.toLocalFile() if url.isLocalFile() else ""
        if not fribbels_program(file):
            self._gear_settings_error = "请选择已安装的 FribbelsE7Optimizer.exe。"
        else:
            self._select_fribbels(file)
            self.checkFribbelsEnvironment()
            return
        self.gearSettingsChanged.emit()

    def _select_fribbels(self, file):
        checked = self._fribbels_environment.get("checkedExecutable", "")
        if Path(file) not in (Path(self._fribbels), Path(checked)):
            self._fribbels_environment = {}
            self._fribbels_verified = False
        updates = self._set_fribbels_path(file)
        updates["fribbels_environment"] = self._fribbels_environment
        self._save_config(updates, "Fribbels 路径未能保存，请检查程序目录。")
        self.gearSettingsChanged.emit()
        self.fribbelsEnvironmentChanged.emit()

    def _set_fribbels_path(self, file):
        self._fribbels = file
        self._gear_settings_error = ""
        return {"fribbels_exe": file, "fribbels_managed": Path(file) == managed_fribbels(self._real_root.parent)}

    @Slot(result=bool)
    def startGearScan(self):
        return self._start_gear_scan(False)

    @Slot(result=bool)
    def startGearScanAndScore(self):
        return self._gear_scoring_allowed and self._start_gear_scan(True)

    def _start_gear_scan(self, score_after_export):
        if (self.busy or not self.mumuLocationReady or self._device_index < 0 or not self._device_path
                or self._fribbels_installers.busy or not self._fribbels_ready()):
            return False
        if not fribbels_program(self._fribbels):
            self._gear_settings_error = "Fribbels 程序已无法访问，请重新选择。"
            self._console.append("装备获取", self._gear_settings_error, "warning")
            self._fribbels = ""
            self._fribbels_environment = {}
            self._fribbels_verified = False
            self.gearSettingsChanged.emit()
            self.fribbelsEnvironmentChanged.emit()
            return False
        config = {"mumu_index": self._device_index, "mumu_dir": self._device_path}
        self._pending_gear_export = None
        self._score_after_export = score_after_export
        return self._run_gear_worker(GearScanWorker(
            config, self._fribbels, self._real_root.parent, self, score_after_export=score_after_export,
        ))

    @Slot(result=bool)
    def dismissGearExport(self):
        if self.busy or self._pending_gear_export is None:
            return False
        self._pending_gear_export = None
        self._score_after_export = False
        self._console.append("装备获取", "已退出本次导出，保留 Fribbels 窗口和已有文件。")
        self._clear_gear_notice()
        return True

    @Slot(result=bool)
    def dismissGearFailure(self):
        if (self.busy or self._pending_gear_export is not None
                or self._gear_state.get("outcome") != "failed" or self._gear_state.get("path")):
            return False
        self._clear_gear_notice()
        return True

    def _clear_gear_notice(self):
        self._gear_state = {"status": "", "detail": "", "step": 0, "steps": len(STEPS),
                            "outcome": "", "logPath": ""}
        if self._run_mode == "equipment":
            self._phase = "idle"
        self.runChanged.emit()

    @Slot(result=bool)
    def resumeGearExport(self):
        if self.busy or self._pending_gear_export is None:
            return False
        return self._run_gear_worker(GearScanWorker(
            {}, "", self._real_root.parent, self, pending_export=self._pending_gear_export,
            score_after_export=self._score_after_export,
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
            "steps": len(STEPS) + int(self._score_after_export),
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
        stopping = self._phase == "stopping"
        score_after_export = self._score_after_export and not stopping
        if self._pending_gear_export is None:
            self._score_after_export = False
        if result.get("outcome") == "saved":
            export = QUrl.fromLocalFile(result["path"])
            self.gearExportReady.emit(export)
            if score_after_export:
                self._gear_state.update(step=len(STEPS) + 1, status="正在打开百里评分", detail="", outcome="")
                self.runChanged.emit()
                self.gearScoreRequested.emit(export)
                return
            self._close_export_window()
        self._phase = "finished"
        self.runChanged.emit()
        outcome = result.get("outcome")
        if outcome == "stopped" or (outcome == "pending" and stopping):
            self.gearReviewRequested.emit()
        elif outcome in ("pending", "failed"):
            self.taskAttentionReady.emit("equipment", result.get("status") or "未能获取装备",
                                         result.get("detail") or "请查看装备页或本次运行日志。")
        elif self._notify_on_completion and outcome == "saved":
            self.completionReady.emit("equipment", "装备获取已完成", f"已保存 {result['count']:,} 件装备。")

    def update_gear_scoring(self, state):
        if self._run_mode != "equipment" or not self.busy or self._gear_state["step"] != len(STEPS) + 1:
            return
        phase, detail = state["phase"], state["detail"]
        if phase in ("opening", "scoring"):
            self._gear_state.update(status=detail)
        elif phase in ("saved", "failed", "cancelled"):
            self._phase = "finished"
            status = {"saved": "装备评分已完成", "failed": "未能完成装备评分", "cancelled": "装备评分已取消"}[phase]
            outcome = "stopped" if phase == "cancelled" else phase
            self._gear_state.update(status=status, detail=detail, outcome=outcome)
        else:
            return
        self.runChanged.emit()
        if not self.busy:
            self._close_export_window()

    def report_scoring_failure(self, detail):
        self.taskAttentionReady.emit("score", "装备评分未完成", detail)

    def _close_export_window(self):
        window = self._gear_state.get("fribbelsWindow")
        pid = self._gear_state.get("fribbelsPid")
        if window and pid:
            self.gearWindowCloseRequested.emit(window, pid)

    @Slot(int, bool, result=bool)
    def startBookmarks(self, target, fast):
        if (self.busy or not self.mumuLocationReady or self._device_index < 0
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
        reason = result.get("reason")
        if reason or self._status not in ("已完成", "已停止"):
            title = {"已停止": "刷取已停止", "待核实": "刷取结果待核实", "记录异常": "刷取记录异常"}.get(
                self._status, self._status)
            self.taskAttentionReady.emit("real", title, reason or "请在运行日志中查看详情。")
        elif self._notify_on_completion and self._status == "已完成":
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
        self._tick_timer.start(DEMO_INTERVAL_MS)
        self.runChanged.emit()
        return True

    @Slot(result=bool)
    def skipSimulation(self):
        if self._run_mode != "simulation" or self._phase != "running" or self._refreshes >= self._target:
            return False
        self._simulation.advance(self._target)
        self._refreshes = self._target
        self._status = "模拟结算中"
        # Publish one combined gain and let it settle before hiding the panel.
        self._tick_timer.start(DEMO_SETTLE_MS)
        self.runChanged.emit()
        return True

    @Slot(result=bool)
    def stop(self):
        if self._phase != "running":
            return False
        if self._run_mode == "simulation" and self._refreshes == self._target:
            return False
        self._phase = "stopping"
        self._status = "正在停止"
        if self._run_mode == "equipment":
            if self._gear_state["step"] == len(STEPS) + 1:
                self.gearScoreCancelRequested.emit()
                return True
            self._gear_state = {**self._gear_state, "status": "正在停止装备获取", "detail": "正在结束当前操作"}
        if self._worker is not None:
            self._worker.stop_event.set()
        else:
            self._tick_timer.stop()
            self._stop_timer.start()
        self.runChanged.emit()
        return True

    def _tick(self):
        if self._phase != "running" or self._run_mode != "simulation":
            return
        if self._refreshes == self._target:
            self._finish("completed")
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
