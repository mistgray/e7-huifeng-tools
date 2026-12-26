from datetime import datetime
import logging
from threading import Event
from uuid import uuid4

from PySide6.QtCore import QThread, Signal

from bot.bot import BotStopped
from bot.fribbels import GearExportPending, GearExportUnavailable, GearScanStage, scan_equipment
from bot.fribbels_environment import inspect_environment
from bot.fribbels_installers import inspect_cached_installers
from bot.gear_scan import GearScanError
from bot.mumu import MuMuError
from bot.progress import Progress
from bot.process import ProcessCancelled
from bot.title import ResourcePatchUnavailable, ServerMaintenance

from .bookmarks import acquire_device_task_lock


STEPS = {
    GearScanStage.PREPARING: "正在检查 MuMu 与 Fribbels",
    GearScanStage.STARTING_SCAN: "正在启动装备扫描",
    GearScanStage.OPENING_GAME: "正在启动第七史诗",
    GearScanStage.OPENING_EQUIPMENT: "正在进入全部装备页",
    GearScanStage.SAVING: "正在等待解析并保存",
}


class FribbelsEnvironmentCheck(QThread):
    def __init__(self, executable, installer_cache, parent=None):
        super().__init__(parent)
        self.executable = executable
        self.installer_cache = installer_cache
        self.stop_event = Event()
        self.result = {}
        self.cached_installers = None

    def run(self):
        try:
            self.result = inspect_environment(self.executable, self.stop_event)
            self.cached_installers = inspect_cached_installers(self.installer_cache, self.stop_event)
        except ProcessCancelled:
            return
        except Exception:
            logging.exception("Fribbels 环境检查失败")
            self.result = {"error": "环境检查未完成，请重试或查看控制台。"}


class GearScanWorker(QThread):
    updated = Signal(dict)
    logLine = Signal(str, str)

    def __init__(self, config, executable, data_root, parent=None, *, pending_export=None, score_after_export=False):
        super().__init__(parent)
        self.config = config
        self.executable = executable
        self.data_root = data_root
        self.stop_event = Event()
        self.result = {}
        self.pending_export = pending_export
        self.score_after_export = score_after_export

    def run(self):
        lock = None
        log_path = None
        current_stage = GearScanStage.PREPARING

        def on_progress(event, detail=""):
            if event == Progress.SCAN_CLEANUP:
                self.updated.emit({"detail": detail, "cleaningUp": True})
            elif event == Progress.PATCH:
                self.updated.emit({"status": detail})
            elif event == Progress.PATCH_DONE:
                self.updated.emit({"status": "正在继续游戏启动"})
            elif event in (Progress.DEVICE_START, Progress.DEVICE_RETRY):
                self.updated.emit({"status": "正在启动 MuMu"})
            elif event == Progress.ADB_WAIT:
                self.updated.emit({"status": "正在等待 MuMu ADB 就绪"})
            elif event == Progress.SCAN_START:
                self.updated.emit({"status": STEPS[GearScanStage.STARTING_SCAN]})

        def log(message):
            self.logLine.emit("装备获取", message)
            if log_path is None:
                return
            try:
                with log_path.open("a", encoding="utf-8") as stream:
                    stamp = datetime.now().astimezone().isoformat(timespec="milliseconds")
                    stream.write(f"[{stamp}] {message}\n")
            except OSError:
                logging.exception("Could not write equipment scan log")

        try:
            if self.stop_event.is_set():
                raise BotStopped("已取消装备获取。")
            lock = acquire_device_task_lock(self.data_root / "bookmarks")
            if self.pending_export is None:
                directory = self.data_root / "equipment" / (
                    datetime.now().strftime("%Y%m%d-%H%M%S") + "-" + uuid4().hex[:8]
                )
                directory.mkdir(parents=True)
            else:
                directory = self.pending_export.directory
            log_path = directory / "scan.log"
            log("任务模式 · " + ("获取并评分" if self.score_after_export else "仅导出装备"))

            def stage_changed(stage):
                nonlocal current_stage
                current_stage = stage
                self.updated.emit({"step": int(stage), "status": STEPS[stage]})

            def fribbels_ready(scanner):
                if type(scanner.window_pid) is int and scanner.window_pid > 0:
                    self.updated.emit({"fribbelsWindow": scanner.window, "fribbelsPid": scanner.window_pid})

            if self.pending_export is None:
                path, count = scan_equipment(
                    self.config, self.executable, self.stop_event, log,
                    progress=stage_changed, on_progress=on_progress, fribbels_ready=fribbels_ready,
                    output_directory=directory,
                )
            else:
                stage_changed(GearScanStage.SAVING)
                fribbels_ready(self.pending_export.scanner)
                log("正在继续导出本次扫描结果")
                path, count = self.pending_export.save(self.stop_event, log, resume=True)
                self.pending_export = None
            self.result = {
                "status": "装备已保存", "detail": f"共 {count:,} 件装备。", "path": str(path),
                "count": count, "step": len(STEPS), "outcome": "saved",
            }
        except GearExportPending as error:
            self.pending_export = error.pending
            status = "装备导出已中止" if self.stop_event.is_set() else "装备导出待继续"
            self.result = {"status": status, "detail": str(error), "outcome": "pending"}
        except GearExportUnavailable as error:
            self.pending_export = None
            self.result = {"status": "无法继续导出", "detail": str(error), "outcome": "failed"}
        except BotStopped as error:
            self.result = {"status": "装备获取已取消", "detail": str(error) or "已结束本次操作。", "outcome": "stopped"}
        except (GearScanError, MuMuError, ResourcePatchUnavailable, ServerMaintenance, OSError) as error:
            label = "装备获取已取消" if self.stop_event.is_set() else "未能获取装备"
            outcome = "stopped" if self.stop_event.is_set() else "failed"
            if self.pending_export is not None and outcome == "failed":
                label, outcome = "装备导出待继续", "pending"
            self.result = {"status": label, "detail": str(error), "outcome": outcome}
        except (Exception, KeyboardInterrupt):
            logging.exception("Equipment acquisition failed")
            self.result = {
                "status": "未能获取装备", "detail": "装备获取中断。请查看本次日志或 Fribbels 导入页。",
                "outcome": "failed",
            }
        finally:
            if self.result:
                if log_path is not None:
                    self.result["logPath"] = str(log_path)
                log(f"第 {int(current_stage)} 步 · {STEPS[current_stage]} · "
                    + self.result["status"] + " · " + self.result["detail"])
            if lock is not None:
                lock.unlock()
