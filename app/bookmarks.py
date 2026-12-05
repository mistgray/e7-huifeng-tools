from dataclasses import dataclass
from datetime import datetime
import logging
from threading import Event

from PySide6.QtCore import QLockFile, QThread, Signal

from bot import paths
from bot.bot import BookmarkBot, BotStopped, NETWORK_PAGES, PAGE_LABELS
from bot.device import Device
from bot.history import evaluate, record_evaluation
from bot.luck import fmt_pct
from bot.mumu import MuMuError, installation_files, list_instances
from bot.records import DataStore


END_LABELS = {
    "completed": "已完成", "stopped": "已停止", "failed": "刷取失败", "interrupted": "异常中断",
}
SLOW_RESPONSE_PREFIX = "[!] 游戏响应较慢，继续等待"
NETWORK_PAGE_LABELS = {PAGE_LABELS[page] for page in NETWORK_PAGES}


def acquire_device_task_lock(bookmark_root):
    bookmark_root.mkdir(parents=True, exist_ok=True)
    lock = QLockFile(str(bookmark_root / "active.lock"))
    lock.setStaleLockTime(0)
    if not lock.tryLock(0):
        raise MuMuError("此工具箱的另一窗口已有任务在使用 MuMu，或任务锁无法写入。", "设备被占用")
    return lock


def snapshot(stats):
    found = stats.get("found", {})
    return {
        "refreshes": stats.get("refreshes", 0),
        "bookmarks": found.get("mul_誓约书签", 0),
        "medals": found.get("mul_神秘奖牌", 0),
        "skystones": stats.get("spent_diamond", 0),
        "gold": stats.get("spent_gold", 0),
    }


def display_evaluation(evaluation):
    return {key: _display_rating(evaluation[key]) for key in ("total", "bookmarks", "medals")}


def _display_rating(value):
    return {"rated": value["rated"], "tier": value["tier"], "color": value["color"], "pct": value["pct"],
            "percentile": fmt_pct(value["pct"]) if value["rated"] else "",
            "gate": value["gate"] if isinstance(value.get("gate"), str) else ""}


def bookmark_evaluation(amounts):
    return display_evaluation(evaluate(amounts["refreshes"], amounts["bookmarks"], amounts["medals"]))


def time_label(moment):
    moment = moment.astimezone()
    format_text = "%m月%d日 %H:%M" if moment.year == datetime.now().year else "%Y年%m月%d日 %H:%M"
    return moment.strftime(format_text)


def result_label(status, reason):
    if status == "stopped" and reason:
        return "待核实"
    if status == "completed" and reason:
        return "记录异常"
    return END_LABELS.get(status, status)


class DeviceQuery(QThread):
    """Read the installation and MuMu instance list in the background."""

    def __init__(self, directory, parent=None):
        super().__init__(parent)
        self.directory = directory
        self.result = {}

    def run(self):
        try:
            manager, _ = installation_files(self.directory or None)
            directory = str(manager.parent)
            choices = list_instances(directory)
            self.result = {
                "directory": directory,
                "choices": [
                    {"index": index, "label": f"{index} · {name}" if name else f"实例 {index}"}
                    for index, name in choices
                ],
            }
        except MuMuError as error:
            self.result = {"error": str(error), "locationMissing": error.status == "未找到 MuMu"}
        except Exception:
            logging.exception("Could not read MuMu devices")
            self.result = {"error": "读取 MuMu 设备失败，请检查安装目录后重试。"}


@dataclass(frozen=True)
class BookmarkRequest:
    directory: str
    index: int
    target: int
    fast: bool


class ProgressSession:
    """Publish the same confirmed snapshots already recorded by the core."""

    def __init__(self, session, report):
        self._session = session
        self._report = report

    def __getattr__(self, key):
        return getattr(self._session, key)

    def snapshot(self, stats, purchase=None):
        self._session.snapshot(stats, purchase)
        self._report(snapshot(stats))


class BookmarkWorker(QThread):
    updated = Signal(dict)
    logLine = Signal(str, str)

    def __init__(self, request, data_root, parent=None):
        super().__init__(parent)
        self.request = request
        self.data_root = data_root
        self.stop_event = Event()
        self.result = {}
        self._evaluation_input = None
        self._using_ordinary_fallback = False
        self._entered_shop = False

    def _check_stop(self):
        if self.stop_event.is_set():
            raise BotStopped()

    def _stage(self, text):
        self.updated.emit({"status": text})

    def _shop_ready(self):
        self._entered_shop = True
        self.updated.emit({"shopReady": True, "status": self._running_status()})

    def _running_status(self):
        if self._using_ordinary_fallback:
            return "正在刷取秘密商店 · 普通模式"
        return "正在刷取秘密商店"

    def _opening_shop_status(self):
        return "正在恢复商店" if self._entered_shop else "正在打开秘密商店"

    def _on_log(self, line):
        self.logLine.emit("刷取", line)
        # ResponseWait reports this only when it extends past the brief wait.
        if line.startswith(SLOW_RESPONSE_PREFIX):
            self._stage("响应较慢 · 等待" + line[len(SLOW_RESPONSE_PREFIX):])
        elif line.startswith(("[boot] 游戏未在前台", "[boot] 游戏仍在启动")):
            self._stage("正在启动第七史诗")
        elif line.startswith("[boot] 游戏启动引导已完成"):
            self._stage(self._opening_shop_status())
        elif line.startswith("[boot] 恢复失败, 正在重启游戏"):
            self._stage("正在重启第七史诗")
        elif line.startswith("[network] 尚未识别到可点击重试提示"):
            self._stage("等待游戏网络重连")
        elif line.startswith(("[network] 已点击网络重试", "[network] 服务器连接已中断")):
            self._stage("正在重连游戏")
        elif line.startswith("[device] 正在重新连接模拟器"):
            self._stage("正在重连 MuMu ADB")
        elif line.startswith("[device] 正在重试启动 MuMu"):
            self._stage("正在重试启动 MuMu · 1/1")
        elif line.startswith("[nav] 恢复商店："):
            if line.removeprefix("[nav] 恢复商店：") not in NETWORK_PAGE_LABELS:
                self._stage(self._opening_shop_status())
        elif line.startswith("[nav] 进入秘密商店 ("):
            self._stage(self._opening_shop_status())
        elif line.startswith("[fast] "):
            self._stage(line.removeprefix("[fast] "))
        elif line.startswith("[ok] 商店与天空石数量已核对"):
            self._stage("正在刷取秘密商店")
        elif line.startswith("[!] 快速刷取") and "本局使用普通模式" in line:
            self._using_ordinary_fallback = True
            self._stage("快刷未就绪 · 改用普通模式")

    def _confirmed(self, amounts):
        progress = {**amounts, "status": self._running_status()}
        evaluation_input = (amounts["refreshes"], amounts["bookmarks"], amounts["medals"])
        if evaluation_input != self._evaluation_input:
            progress["evaluation"] = bookmark_evaluation(amounts)
            self._evaluation_input = evaluation_input
        self.updated.emit(progress)

    def run(self):
        request = self.request
        started = datetime.now().astimezone()
        lock = store = session = device = bot = None
        status, reason, stats = "failed", "", {}
        try:
            self._check_stop()
            lock = acquire_device_task_lock(self.data_root)

            device = Device(index=request.index, mumu_dir=request.directory, log=self._on_log)
            device.stop_event = self.stop_event
            self._check_stop()
            store = DataStore(self.data_root)
            session = store.start_run("real", request.target, "toolbox", sink=self._on_log)
            device.log = session.log
            if not device.is_running():
                self._check_stop()
                self._stage("正在启动 MuMu")
                if not device.launch():
                    self._check_stop()
                    raise MuMuError("MuMu 启动失败，请检查所选实例。", "启动失败")
            self._check_stop()
            self.updated.emit({"status": "正在连接 MuMu", "deviceReady": True})
            if not device.wait_for_adb():
                self._check_stop()
                raise MuMuError("MuMu 已启动，但 ADB 在等待时间内仍未就绪。请查看本次日志。", "连接失败")
            self._check_stop()
            self._stage(self._opening_shop_status())
            bot = BookmarkBot(
                device, str(paths.points_file()),
                cfg={
                    "max_refresh": request.target,
                    "fast_mode": request.fast,
                    "session": ProgressSession(session, self._confirmed),
                },
                log=session.log,
            )
            bot.on_run_ready = self._shop_ready
            bot.run()
            status, reason = bot.end_status, bot.end_reason
            stats = bot.stats.as_dict()
        except BotStopped:
            status = "stopped"
        except MuMuError as error:
            if self.stop_event.is_set():
                status = "stopped"
            else:
                reason = str(error)
                if session is None:
                    self._on_log("[X] " + reason)
        except Exception:
            logging.exception("Bookmark run failed")
            reason = "刷取遇到异常，请在日志中查看详情。"
            if session is not None:
                session.log("[!] " + reason)
        finally:
            if bot is not None:
                stats = bot.stats.as_dict()
            if device is not None:
                try:
                    device.close()
                except Exception:
                    logging.exception("Could not release MuMu capture")
                    reason = reason or "无法正常释放截图接口。"
            if session is not None:
                if bot is not None:
                    try:
                        bot.finish_diagnostics(status, reason)
                    except Exception:
                        logging.exception("Could not finish bookmark diagnostics")
                try:
                    session.finish(stats, status, reason)
                    if not session.finished:
                        reason = reason or "本局已结束，但结算写入失败。"
                    reason = reason or session.recording_error
                except Exception:
                    logging.exception("Could not finish bookmark history")
                    reason = reason or "本局已结束，但结算写入失败。"
            if store is not None:
                try:
                    store.close()
                except Exception:
                    logging.exception("Could not close bookmark history")
            if lock is not None and lock.isLocked():
                lock.unlock()

        visible_reason = reason
        if not visible_reason and stats.get("stop_cause") == "insufficient_skystones":
            visible_reason = "天空石不足，已停止。"
        amounts = snapshot(stats)
        self.result = {
            **amounts, "target": request.target, "mode": "real", "sample": False,
            "time": time_label(started), "status": result_label(status, reason),
            "reason": visible_reason, "label": "秘密商店",
            "evaluation": bookmark_evaluation(amounts),
        }


def _history_row(row):
    evaluation, saved = record_evaluation(row)
    simulated = row["mode"] == "simulation"
    return {
        "label": "模拟刷取" if simulated else "秘密商店", "mode": row["mode"], "sample": False,
        "time": time_label(datetime.fromisoformat(row["started_at"])),
        "sort_at": datetime.fromisoformat(row["ended_at"] or row["started_at"]).timestamp(),
        "status": result_label(row["status"], row["error"]), "reason": row["error"],
        "refreshes": row["refreshes"], "bookmarks": row["bookmarks"], "medals": row["medals"],
        "skystones": row["diamonds"], "gold": row["gold"],
        "evaluation": display_evaluation(evaluation),
        "evaluationRecalculated": not simulated and not saved and row["refreshes"] > 0,
    }


def read_bookmark_history(data_root, page, page_size, *, simulations=None, recent=None,
                          include_abnormal=False, latest_real=False):
    empty = {
        "rows": [], "pages": 1, "page": 0, "count": 0, "latestReal": {},
        "overview": {"recent": {"target": recent or 500, "refreshes": 0}, "trend": []},
        "summary": dict.fromkeys(("runs", "refreshes", "bookmarks", "medals", "skystones", "gold"), 0),
    }
    if not (data_root / "history.sqlite").is_file() and not (simulations and simulations.is_file()):
        return empty
    store = DataStore(data_root)
    try:
        if simulations and simulations.is_file():
            store.include_simulation_history(simulations)
        with store.history_snapshot():
            filters = {"include_abnormal": include_abnormal, "include_simulation": simulations is not None}
            view = store.history_page(limit=page_size, offset=page * page_size, **filters)
            pages = max(1, (view["count"] + page_size - 1) // page_size)
            if page >= pages:
                page = pages - 1
                view = store.history_page(limit=page_size, offset=page * page_size, **filters)
            overview = empty["overview"]
            if recent is not None:
                measured = store.history_overview(recent=recent, **filters)
                recent_data = measured["recent"]
                overview = {
                    "recent": {**recent_data, "evaluation": display_evaluation(recent_data["evaluation"])},
                    "trend": [{"time": time_label(datetime.fromisoformat(point["started_at"])), "mode": point["mode"],
                               "status": result_label(point["status"], point["error"]),
                               "refreshes": point["refreshes"], "recentRefreshes": point["recent_sample"]["refreshes"],
                               "single": _display_rating(point["single"]), "recent": _display_rating(point["recent"])}
                              for point in measured["trend"]],
                }
            latest = store.latest_real_run() if latest_real else None
    finally:
        store.close()
    total = view["summary"]
    summary = {field: total[field] for field in ("runs", "refreshes", "bookmarks", "medals", "gold")}
    summary["skystones"] = total["diamonds"]
    summary["evaluation"] = display_evaluation(total["evaluation"])
    return {"rows": [_history_row(row) for row in view["rows"]], "summary": summary, "page": page,
            "pages": pages, "count": view["count"], "overview": overview,
            "latestReal": _history_row(latest) if latest else {}}
