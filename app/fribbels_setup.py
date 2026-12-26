"""Settings-page lifecycle for optional Fribbels installer downloads."""

from collections import deque
import logging
from os.path import samestat
from pathlib import Path
from threading import Event, Lock
from time import sleep

from PySide6.QtCore import QObject, Property, QThread, QUrl, Signal, Slot
from PySide6.QtGui import QDesktopServices

from bot.fribbels_deploy import deploy_fribbels, install_interactively, install_runtime, managed_fribbels
from bot.fribbels_installers import INSTALLERS, MANUAL_FRIBBELS, InstallerError, installer_matches, prepare_installer
from bot.process import ProcessCancelled


LOCAL_INSTALLER_READY = "本地已有可用安装包"


class InstallerWorker(QThread):
    progress = Signal(str, int)
    systemInstallStarted = Signal()

    def __init__(self, name, cache, *, package=None, local_file=None, open_after=False, install_after=False, parent=None):
        super().__init__(parent)
        self.name = name
        self.cache = cache
        self.package = package or INSTALLERS[name]
        self.local_file = local_file
        self.open_after = open_after
        self.install_after = install_after
        self.stop_event = Event()
        self._lock = Lock()
        self._installing = False
        self.path = None
        self.executable = None
        self.restart_required = False
        self.downloaded = False
        self.cache_cleaned = False
        self.error = ""

    def request_stop(self):
        with self._lock:
            if self._installing:
                return False
            self.stop_event.set()
            return True

    def _run_system_installer(self):
        with self._lock:
            if self.stop_event.is_set():
                raise ProcessCancelled
            self._installing = True
        self.systemInstallStarted.emit()
        install = install_interactively if self.open_after else install_runtime
        return install(self.name, self.path)

    def _clean_cache(self, cached_stat):
        for attempt in range(3):
            try:
                current = self.path.stat()
                if (not samestat(cached_stat, current) or cached_stat.st_size != current.st_size
                        or cached_stat.st_mtime_ns != current.st_mtime_ns):
                    return False
                self.path.unlink()
                return True
            except FileNotFoundError:
                return True
            except OSError:
                if attempt < 2:
                    sleep(0.2)
        logging.warning("%s 安装完成，但无法删除缓存安装包", self.name)
        return False

    def run(self):
        package = self.package
        try:
            if self.open_after:
                path = self.cache / package.filename
                if not installer_matches(path, package, self.stop_event):
                    raise InstallerError("安装包已被移动或修改，请重新准备。")
                self.path = path
            else:
                prepared = prepare_installer(package, self.cache, self.stop_event, self.progress.emit,
                                             local_file=self.local_file)
                self.path = prepared.path
                self.downloaded = prepared.downloaded
            if not (self.open_after or self.install_after):
                return
            if self.stop_event.is_set():
                raise ProcessCancelled
            cached_stat = self.path.stat()
            if self.install_after and self.name == "Fribbels":
                self.progress.emit("正在部署 Fribbels", package.size)
                self.executable = deploy_fribbels(self.path, managed_fribbels(self.cache.parent.parent), self.stop_event)
            else:
                self.restart_required = self._run_system_installer()
            self.cache_cleaned = self._clean_cache(cached_stat)
        except ProcessCancelled:
            return
        except InstallerError as error:
            self.error = str(error)
        except Exception:
            logging.exception("Fribbels 安装包准备失败")
            self.error = "无法准备安装包，请检查下载目录是否可写，或查看控制台。"


class FribbelsInstallers(QObject):
    changed = Signal()
    installed = Signal(str, str, bool)

    def __init__(self, cache, parent=None):
        super().__init__(parent)
        self._cache = cache
        self._worker = None
        self._results = {}
        self._batch = {}
        self._pending = deque()
        self._folder_error = ""

    @property
    def cache_directory(self):
        return self._cache

    @property
    def busy(self):
        return self._worker is not None or self._batch.get("phase") in ("working", "stopping")

    def apply_cache_check(self, available):
        if self.busy:
            return
        for name in INSTALLERS:
            if name in available:
                current = self._results.get(name, {})
                if (not (current.get("installed") or current.get("installFailed") or current.get("downloaded"))
                        or current.get("file") != available[name]):
                    self._results[name] = {"phase": "ready", "status": LOCAL_INSTALLER_READY, "file": available[name]}
            elif self._results.get(name, {}).get("phase") == "ready":
                del self._results[name]
        self.changed.emit()

    def _package_for(self, name):
        if name == "Fribbels" and self._results.get(name, {}).get("file") == MANUAL_FRIBBELS.filename:
            return MANUAL_FRIBBELS
        return INSTALLERS[name]

    def _component_state(self, name):
        package = self._package_for(name)
        result = self._results.get(name, {})
        return {"file": package.filename, "size": package.size, "downloadSize": INSTALLERS[name].size, "hint": package.hint,
                "sources": " → ".join(source for source, _ in package.sources),
                "canInstall": name in ("Java", "Python") or (name == "Fribbels" and package is not MANUAL_FRIBBELS),
                "prepared": self._prepared(name), **result}

    def _prepared(self, name):
        result = self._results.get(name, {})
        return bool(result.get("installed") or (result.get("phase") == "ready" and name == "Npcap"))

    @Property("QVariantMap", notify=changed)
    def state(self):
        return {
            "active": self._worker.name if self._worker else "",
            "batch": self._batch,
            "folderError": self._folder_error,
            "components": {name: self._component_state(name) for name in INSTALLERS},
        }

    def _start(self, name, *, local_file=None, open_after=False, install_after=False, package=None):
        if self._worker is not None or name not in INSTALLERS:
            return
        if not open_after and self._batch.get("phase") != "working":
            self._batch = {}
        package = package or INSTALLERS[name]
        self._worker = InstallerWorker(name, self._cache, package=package, local_file=local_file,
                                       open_after=open_after, install_after=install_after, parent=self)
        self._worker.progress.connect(self._update)
        self._worker.systemInstallStarted.connect(self._system_install_started)
        self._worker.finished.connect(self._finish)
        self._results[name] = {"phase": "working", "received": 0, "file": package.filename,
                               "status": "正在校验安装包" if open_after else "正在准备安装包"}
        self.changed.emit()
        self._worker.start()

    @Slot(str)
    @Slot(str, bool)
    def download(self, name, automatic=True):
        if not self.busy:
            self._start(name, install_after=automatic and name != "Npcap")

    def download_many(self, names):
        if self.busy:
            return
        self._pending = deque(name for name in dict.fromkeys(names)
                              if name in INSTALLERS and not self._prepared(name))
        if self._pending:
            self._batch = {"phase": "working", "total": len(self._pending), "ready": 0, "failed": 0}
            self._next_download()

    def _next_download(self):
        name = self._pending.popleft()
        self._start(name, install_after=name != "Npcap")

    @Slot()
    def openCacheFolder(self):
        self._folder_error = ""
        try:
            self._cache.mkdir(parents=True, exist_ok=True)
            if not QDesktopServices.openUrl(QUrl.fromLocalFile(str(self._cache))):
                self._folder_error = "无法打开安装包文件夹。"
        except OSError:
            self._folder_error = "无法创建安装包文件夹，请检查程序目录是否可写。"
        self.changed.emit()

    @Slot(str, QUrl)
    def useLocalFile(self, name, url):
        if not self.busy and url.isLocalFile() and url.toLocalFile():
            file = Path(url.toLocalFile())
            manual = name == "Fribbels" and file.suffix.casefold() == ".exe"
            self._start(name, local_file=file, package=MANUAL_FRIBBELS if manual else None)

    @Slot(str)
    def openInstaller(self, name):
        if not self.busy and self._results.get(name, {}).get("phase") == "ready":
            package = self._package_for(name)
            if not package.filename.endswith(".zip"):
                self._start(name, open_after=True, package=package)

    @Slot(str)
    def install(self, name):
        if (not self.busy and self._results.get(name, {}).get("phase") == "ready"
                and self._component_state(name)["canInstall"]):
            self._start(name, install_after=True, package=self._package_for(name))

    @Slot()
    def cancel(self):
        if self._worker is None:
            return
        if self._batch.get("phase") == "working":
            self._pending.clear()
            self._batch["phase"] = "stopping"
        if self._worker.request_stop():
            state = self._results[self._worker.name]
            state.update(phase="stopping", status="正在取消")
        elif self._batch.get("phase") == "stopping":
            self._results[self._worker.name]["status"] = "正在完成当前安装，之后取消剩余任务"
        self.changed.emit()

    @Slot()
    def _system_install_started(self):
        if self._worker is not None:
            self._results[self._worker.name].update(phase="installing", status="正在等待 Windows 安装器完成")
            self.changed.emit()

    @Slot(str, int)
    def _update(self, status, received):
        if self._worker is not None and not self._worker.stop_event.is_set():
            self._results[self._worker.name].update(status=status, received=received)
            self.changed.emit()

    @Slot()
    def _finish(self):
        worker = self._worker
        self._worker = None
        name = worker.name
        if worker.stop_event.is_set() and not worker.executable:
            result = {"phase": "cancelled", "status": "已取消"}
        elif worker.error or not worker.path:
            result = {"phase": "ready" if worker.path else "failed", "file": worker.package.filename,
                      "installFailed": bool(worker.path), "status": worker.error or "未取得可用的安装包。"}
        else:
            status = "安装包下载完成" if worker.downloaded else LOCAL_INSTALLER_READY
            result = {"phase": "ready", "status": status, "file": worker.package.filename,
                      "downloaded": worker.downloaded}
            if worker.open_after or worker.install_after:
                cleanup = "已清理缓存安装包" if worker.cache_cleaned else "未能清理缓存安装包"
                restart = "。请重启 Windows 后复检。" if worker.restart_required else ""
                result.update(phase="installed" if worker.cache_cleaned else "ready", installed=True,
                              status=f"安装完成，{cleanup}{restart}")
        self._results[name] = result
        failed = bool(worker.error) or result["phase"] == "failed"
        if result.get("installed"):
            self.installed.emit(name, str(worker.executable or ""), worker.restart_required)
        worker.deleteLater()
        if self._batch.get("phase") in ("working", "stopping"):
            if result["phase"] != "cancelled":
                self._batch["failed" if failed else "ready"] += 1
            if result["phase"] == "cancelled" or self._batch["phase"] == "stopping":
                self._pending.clear()
                self._batch["phase"] = "cancelled"
            elif self._pending:
                self._next_download()
                return
            else:
                self._batch["phase"] = "done"
        self.changed.emit()
