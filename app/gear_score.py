"""Submit one selected Fribbels export through the public 百里评分 page."""

import base64
from collections import deque
from contextlib import suppress
from dataclasses import dataclass
from datetime import datetime
import json
from pathlib import Path
import re

from PIL import Image
from PySide6.QtCore import QObject, Property, QTimer, QUrl, Signal, Slot
from PySide6.QtGui import QDesktopServices, QGuiApplication

from bot.gear_scan import GearScanError, validate_gear_export

from .equipment import SCORE_URL
from .score_archive import file_timestamps, read_record, read_timestamp, score_sort_key
from .score_history import ScoreHistory
from .score_import import ScoreImporter

try:
    from PySide6.QtWebEngineCore import QWebEnginePage, QWebEngineProfile, QWebEngineScript
    from PySide6.QtWebEngineQuick import QtWebEngineQuick
except ImportError:
    QtWebEngineQuick = None


SCORE_CODE = re.compile(r"gs-[a-fA-F0-9]{32}\b")


@dataclass
class _ScoreBatch:
    pending: deque
    total: int
    saved: int = 0
    failed: int = 0


def initialize_score_engine():
    if QtWebEngineQuick is None:
        return False
    QtWebEngineQuick.initialize()
    return True


if QtWebEngineQuick is not None:
    class _ScoringPage(QWebEnginePage):
        def __init__(self, profile, address):
            super().__init__(profile, profile)
            self.address = address
            self.permissionRequested.connect(lambda permission: permission.deny())

        def acceptNavigationRequest(self, url, navigation_type, is_main_frame):
            # Only the scorer's own main page can be given the selected gear file.
            return is_main_frame and url == self.address


class GearScorer(QObject):
    changed = Signal()
    completed = Signal()
    attentionRequested = Signal(str)

    def __init__(self, data_root, console, parent=None, *, available=False, service_url=SCORE_URL):
        super().__init__(parent)
        self.data_root = Path(data_root).resolve()
        self.root = self.data_root / "scores"
        self._history = ScoreHistory(self.root, self)
        self._importer = ScoreImporter(self.data_root, self)
        self.console = console
        self.address = QUrl(service_url)
        self._available = available and QtWebEngineQuick is not None
        self._phase = "idle"
        self._batch_summary = ""
        self._detail = ""
        self._source = None
        self._gear_time = ""
        self._count = 0
        self._payload = ""
        self._result = self._latest_result()
        self._batch = None
        self._history.archivePrepared.connect(self._update_latest_result)
        self._history.recordDetailsChanged.connect(self._update_latest_result)
        self._importer.imported.connect(self.refreshResult)
        self._profile = None
        self._page = None
        self._job = 0
        self._poll = QTimer(self, interval=250, singleShot=True)
        self._poll.timeout.connect(self._run_probe)
        self._timeout = QTimer(self, interval=60000, singleShot=True)
        self._timeout.timeout.connect(self._timed_out)

    @Property(bool, constant=True)
    def available(self):
        return self._available

    @Property(QObject, constant=True)
    def history(self):
        return self._history

    @Property(QObject, constant=True)
    def importer(self):
        return self._importer

    @Property(bool, notify=changed)
    def busy(self):
        return self._batch is not None or self._phase in ("opening", "scoring")

    @Property("QVariantMap", notify=changed)
    def state(self):
        detail = self._detail
        if self._batch is not None:
            batch = self._batch
            detail = f"批量评分 {batch.total - len(batch.pending)}/{batch.total} · {detail}"
        return {
            "phase": self._phase,
            "batchSummary": self._batch_summary if self._phase == "saved" else "",
            "detail": detail,
            "batchStopped": bool(self._batch_summary) and self._phase in ("failed", "cancelled"),
            "batchActive": self._batch is not None and self._batch.total > 1,
            "retry": self._batch is None and self._source is not None and self._phase in ("failed", "cancelled"),
            "result": self._result,
        }

    def _latest_result(self):
        latest = max(self._history.archive.records(),
                     key=lambda entry: score_sort_key(entry[1][0], entry[0]), default=None)
        if latest is None:
            return {}
        key, (metadata, image) = latest
        return {**metadata, "id": key, "imageUrl": QUrl.fromLocalFile(str(image))}

    @Slot(QUrl, result=bool)
    def start(self, url):
        if not self._available or self.busy or not url.isLocalFile():
            return False
        return self._start(url)

    @Slot("QVariantList", result=bool)
    @Slot("QVariantList", "QVariantList", result=bool)
    def startBatch(self, urls, gear_times=None):
        paths = [QUrl(url) for url in urls]
        if not self._available or self.busy or not paths or any(not url.isLocalFile() for url in paths):
            return False
        if gear_times is not None and len(paths) != len(gear_times):
            return False
        jobs = ((path,) for path in paths) if gear_times is None else zip(paths, gear_times)
        self._batch = _ScoreBatch(deque(jobs), len(paths))
        self._advance_batch()
        return True

    def _advance_batch(self):
        batch = self._batch
        if batch is None or self._phase in ("opening", "scoring"):
            return
        if batch.pending:
            self._start(*batch.pending.popleft())
            return
        self._batch = None
        if batch.total > 1:
            self._source = None
        self._phase = "saved" if batch.saved else "failed"
        self._detail = f"批量评分结束，成功 {batch.saved} 份，未完成 {batch.failed} 份。"
        self._batch_summary = self._detail
        self.console.append("装备评分", self._detail)
        self.changed.emit()
        if batch.failed:
            self.attentionRequested.emit(self._detail)
        if batch.saved:
            self.completed.emit()

    def _start(self, url, gear_time=""):
        self._batch_summary = ""
        self._source = Path(url.toLocalFile())
        times = file_timestamps(self._source) if not read_timestamp(gear_time) else {}
        self._gear_time = times.get("modified") or times.get("created") or gear_time
        try:
            content = self._source.read_text(encoding="utf-8-sig")
            self._count = validate_gear_export(json.loads(content))
            self._payload = base64.b64encode(content.encode("utf-8")).decode("ascii")
        except (OSError, ValueError, RecursionError, GearScanError):
            self._finish("failed", "无法读取所选装备文件，请重新选择 Fribbels 导出。")
            return False

        self._job += 1
        job = self._job
        self._phase, self._detail = "opening", "正在打开百里评分"
        self.changed.emit()
        self.console.append("装备评分", f"准备提交 {self._count:,} 件装备到百里评分")
        if self._profile is None:
            self._profile = QWebEngineProfile(self)
        self._page = _ScoringPage(self._profile, self.address)
        self._page.loadFinished.connect(lambda ok: self._page_loaded(job, ok))
        self._page.renderProcessTerminated.connect(lambda *_: self._page_failed(job, "内置网页已退出，请重试评分。"))
        self._timeout.start()
        self._page.load(self.address)
        return True

    @Slot(result=bool)
    def retry(self):
        return self._source is not None and self._available and not self.busy and self._start(
            QUrl.fromLocalFile(str(self._source)), self._gear_time)

    @Slot()
    def dismissRetry(self):
        if not self.busy and self._phase in ("failed", "cancelled"):
            self._batch_summary = ""
            self._source = None
            self._phase, self._detail = "idle", ""
            self.changed.emit()

    @Slot()
    def cancel(self):
        if self.busy:
            self._finish("cancelled", "已取消等待评分。")

    def _page_loaded(self, job, ok):
        if job != self._job or not self.busy:
            return
        if ok:
            self._run_probe()
        else:
            self._finish("failed", "无法打开百里评分，请检查网络后重试。")

    def _page_failed(self, job, detail):
        if job == self._job and self.busy:
            self._finish("failed", detail)

    def _timed_out(self):
        detail = ("等待百里评分结果超时，可以用原装备文件重试。"
                  if self._phase == "scoring" else "连接百里评分或准备上传超时，请检查网络后重试。")
        self._finish("failed", detail)

    def _run_probe(self):
        if not self.busy or self._page is None:
            return
        job = self._job
        args = json.dumps({
            "address": self.address.toString().rstrip("/"),
            "file": self._payload if self._phase == "opening" else "",
        })
        script = f"JSON.stringify(({WEB_PROBE})({args}))"
        self._page.runJavaScript(script, QWebEngineScript.ScriptWorldId.ApplicationWorld.value,
                                 lambda result: self._on_probe(job, result))

    def _on_probe(self, job, result):
        if job != self._job or not self.busy:
            return
        if isinstance(result, str) and result:
            try:
                result = json.loads(result)
            except ValueError:
                result = None
        if not isinstance(result, dict):
            self._poll.start()
            return
        if result.get("error"):
            self._finish("failed", result["error"])
            return
        if result.get("submitted") and self._phase == "opening":
            self._phase, self._detail = "scoring", "正在等待百里生成评分"
            self._payload = ""
            self._timeout.start()
            self.changed.emit()
        if result.get("image"):
            try:
                self._result = self._save_result(result)
            except (OSError, ValueError, SyntaxError, Image.DecompressionBombError):
                self._finish("failed", "已收到评分，保存图片失败。请检查程序目录后重试。")
            else:
                self._finish("saved", "已保存评分原图和本次记录。")
                self._history.register(self._result["id"])
                if self._batch is None:
                    self.completed.emit()
            return
        self._poll.start()

    def _save_result(self, result):
        content = base64.b64decode(result["image"], validate=True)
        created = datetime.now().astimezone()
        metadata = {
            "provider": "百里",
            "createdAt": created.isoformat(timespec="seconds"),
            "displayTime": created.strftime("%Y-%m-%d %H:%M"),
            "itemCount": self._count,
            "fileName": self._source.name,
        }
        if data_time := read_timestamp(self._gear_time):
            metadata["gearDataAt"] = self._gear_time
            metadata["displayTime"] = data_time.strftime("%Y-%m-%d %H:%M")
        with suppress(OSError, ValueError):
            metadata["gearFile"] = self._source.resolve().relative_to(self.data_root).as_posix()
        code = result.get("code", "")
        if isinstance(code, str) and SCORE_CODE.fullmatch(code):
            metadata["code"] = code
        key, metadata, image = self._history.archive.save(content, metadata)
        return {**metadata, "id": key, "imageUrl": QUrl.fromLocalFile(str(image))}

    @Slot()
    def openImage(self):
        if self._result and not QDesktopServices.openUrl(self._result["imageUrl"]):
            self._detail = "未能打开评分图，请检查系统图片查看器。"
            self.changed.emit()

    @Slot()
    def refreshResult(self):
        self._history.refresh()
        self._result = self._latest_result()
        if self._phase == "saved":
            self._phase, self._detail = "idle", ""
        self.changed.emit()

    def _update_latest_result(self):
        # Opening history must not replace this task's output with a newer archive entry.
        if self._phase == "saved" and self._result:
            key = self._result["id"]
            entry = read_record(self.root, key)
            if entry:
                metadata, image = entry
                latest = {**metadata, "id": key, "imageUrl": QUrl.fromLocalFile(str(image))}
            else:
                self.refreshResult()
                return
        else:
            latest = self._latest_result()
        if latest != self._result:
            self._result = latest
            self.changed.emit()

    @Slot()
    def copyCode(self):
        if self._result.get("code"):
            QGuiApplication.clipboard().setText(self._result["code"])

    def _finish(self, phase, detail):
        self._poll.stop()
        self._timeout.stop()
        self._job += 1
        self._phase, self._detail = phase, detail
        self._payload = ""
        page, self._page = self._page, None
        if page is not None:
            page.triggerAction(QWebEnginePage.WebAction.Stop)
            page.deleteLater()
        if self._batch is not None:
            if phase == "cancelled":
                batch, self._batch = self._batch, None
                if batch.total > 1:
                    self._source = None
                    detail = (f"已停止批量评分。已保存 {batch.saved} 份，"
                              f"未完成 {batch.total - batch.saved} 份。已导入的 Gear 文件仍可单独评分。")
                    self._batch_summary = self._detail = detail
            else:
                self._batch.saved += int(phase == "saved")
                self._batch.failed += int(phase == "failed")
                QTimer.singleShot(0, self, self._advance_batch)
        self.console.append("装备评分", detail, "warning" if phase == "failed" else "")
        self.changed.emit()
        if phase == "failed" and self._batch is None:
            self.attentionRequested.emit(detail)


WEB_PROBE = r"""
({address, file}) => {
    if (location.origin + location.pathname.replace(/\/$/, "") !== address)
        return {error: "百里评分地址发生变化，本次评分已停止。"}

    const resultImage = () => document.querySelector(".image-preview img")
    let state = window.huifengBailiScore
    if (!state) {
        const input = document.querySelector('input[type="file"][accept*=".txt"]')
        const placeholder = resultImage()
        if (!file || !input || !placeholder || input.disabled)
            return {}
        const content = Uint8Array.from(atob(file), char => char.charCodeAt(0))
        const selection = new DataTransfer()
        selection.items.add(new File([content], "gear.txt", {type: "text/plain"}))
        state = window.huifengBailiScore = {initialImage: placeholder.currentSrc || placeholder.src}
        input.files = selection.files
        input.dispatchEvent(new Event("change", {bubbles: true}))
        return {submitted: true}
    }
    if (state.error)
        return {error: state.error}
    const errorNotice = document.querySelector(".el-message--error")
    if (errorNotice?.innerText.trim())
        return {error: "百里评分失败。" + errorNotice.innerText.trim().slice(0, 160)}

    const image = resultImage()
    if (!image?.complete || !image.naturalWidth || image.currentSrc === state.initialImage
            || !image.currentSrc.startsWith("blob:" + location.origin + "/"))
        return {submitted: true}

    if (!state.reading) {
        state.reading = true
        fetch(image.currentSrc)
            .then(response => response.blob())
            .then(blob => {
                const reader = new FileReader()
                reader.onload = () => { state.image = String(reader.result).split(",", 2)[1] }
                reader.onerror = () => { state.error = "无法读取百里返回的评分图片。" }
                reader.readAsDataURL(blob)
            })
            .catch(() => { state.error = "无法读取百里返回的评分图片。" })
    }
    return {submitted: true, image: state.image || "",
            code: (document.body.innerText.match(/\bgs-[a-fA-F0-9]{32}\b/) || [""])[0]}
}
"""
