"""Preview and copy score images and validated Fribbels exports."""

from collections import Counter, defaultdict
from contextlib import suppress
from datetime import datetime
import hashlib
import json
import logging
import os
from pathlib import Path
import re
from uuid import uuid4

from PIL import Image
from PySide6.QtCore import QObject, Property, QRunnable, QThreadPool, Qt, QUrl, Signal, Slot

from bot.gear_scan import GearScanError, validate_gear_export
from .score_archive import (IMAGE_EXTENSIONS, RECORD_ID, SCORE_PREFIX_LIMIT, ScoreArchive, date_from_name,
                            digest_file, file_timestamps, image_info, normalized_date, read_timestamp,
                            redirected, score_group, score_orders, write_file)


_GEAR_EXTENSIONS = {".txt", ".json"}
_INPUT_EXTENSIONS = IMAGE_EXTENSIONS | _GEAR_EXTENSIONS
_READ_ERRORS = (OSError, ValueError, SyntaxError, RecursionError, GearScanError, Image.DecompressionBombError)


def _sources(path, folder):
    if not folder:
        yield path
        return
    if not path.is_dir():
        raise OSError("找不到所选文件夹。")
    for directory, children, files in os.walk(path):
        parent = Path(directory)
        children[:] = sorted(name for name in children if not redirected(parent / name))
        for name in sorted(files, key=str.casefold):
            yield parent / name


def _gear_hashes(root):
    entries = {}
    folder = root / "equipment"
    if folder.exists() and redirected(folder):
        return entries
    for path in folder.glob("*/gear.txt"):
        try:
            if RECORD_ID.fullmatch(path.parent.name) and not redirected(path.parent) and not redirected(path):
                entries[digest_file(path)] = path
        except OSError:
            continue
    return entries


def _inspect(path):
    content = path.read_bytes()
    digest = hashlib.sha256(content).hexdigest()
    if path.suffix.casefold() in IMAGE_EXTENSIONS:
        image_info(content)
        return "image", digest, 0
    count = validate_gear_export(json.loads(content.decode("utf-8-sig")))
    return "gear", digest, count


def _preview(root, path, folder):
    archive = ScoreArchive(root / "scores")
    images = archive.image_hashes()
    gears = _gear_hashes(root)
    new = set()
    rows, skipped = [], 0
    for source in _sources(path, folder):
        if source.suffix.casefold() not in _INPUT_EXTENSIONS:
            if not folder:
                skipped += 1
            continue
        try:
            if redirected(source):
                continue
            kind, digest, count = _inspect(source)
        except _READ_ERRORS:
            skipped += 1
            continue
        if (kind, digest) in new or kind == "image" and digest in images:
            skipped += 1
            continue
        new.add((kind, digest))
        day, position, prefix = date_from_name(source) if kind == "image" else ("", "", "")
        times = file_timestamps(source)
        rows.append({"path": source, "kind": kind, "digest": digest, "name": source.name,
                     "date": day, "order": position, "prefix": prefix, "count": count,
                     "modifiedAt": times.get("modified", ""), "createdAt": times.get("created", ""),
                     "local": kind == "gear" and digest in gears})
    return {"rows": rows, "skipped": skipped, "groups": score_orders(archive.records())}


def _planned_orders(rows, existing):
    groups = defaultdict(list)
    placements = [{} for _ in rows]
    for index, row in enumerate(rows):
        if row.get("kind") != "image" or not row.get("selected", True):
            continue
        day = normalized_date(row.get("date", "").strip())
        if not day:
            continue
        order = str(row.get("order") or "").strip()
        number = int(order) if re.fullmatch(r"[0-9]{1,2}", order) else 0
        groups[score_group(day, row.get("prefix", "").strip())].append((index, number))

    for group, entries in groups.items():
        history = existing.get(group, {})
        occupied = set(history.get("numbers", ()))
        requested = Counter(number for _, number in entries if number)
        multiple = history.get("size", 0) + len(entries) > 1
        prompt = multiple and any(not number or number in occupied or requested[number] > 1
                                  for _, number in entries)
        for index, number in entries:
            conflict = bool(number and (number in occupied or requested[number] > 1))
            placements[index] = {"group": group, "multiple": multiple, "prompt": prompt,
                                 "missing": multiple and not number, "conflict": conflict}
    return placements


def _order_issue(rows, placements):
    for index, (row, placement) in enumerate(zip(rows, placements)):
        if placement.get("missing") or placement.get("conflict"):
            detail = "顺序编号已被占用，请换一个。" if placement.get("conflict") else "请填写同组记录的先后顺序。"
            return {"message": f"「{row['name']}」{detail}", "index": row.get("draftIndex", index), "field": "order"}
    return {}


def _copy_gear(root, content, modified_at):
    now = datetime.now().astimezone()
    parent = root / "equipment"
    parent.mkdir(parents=True, exist_ok=True)
    if redirected(parent):
        raise OSError("装备目录指向了其他位置。")
    location = parent / f"{now:%Y%m%d-%H%M%S}-{uuid4().hex[:8]}"
    location.mkdir()
    file = location / "gear.txt"
    if not write_file(file, content):
        location.rmdir()
        raise OSError("无法保存装备文件。")
    if modified := read_timestamp(modified_at):
        with suppress(OSError, ValueError, OverflowError):
            os.utime(file, (file.stat().st_atime, modified.timestamp()))
    return file


def _save_batch(root, rows):
    archive = ScoreArchive(root / "scores")
    result = {"images": 0, "gears": 0, "duplicates": 0, "failures": [], "gearUrls": [], "gearTimes": []}
    with archive.locked():
        image_hashes = archive.image_hashes()
        groups = score_orders(archive.records())
        placements = _planned_orders([row if row["digest"] not in image_hashes else {} for row in rows], groups)
        if issue := _order_issue(rows, placements):
            return {"error": issue["message"], "issue": issue, "groups": groups}
        gear_hashes = _gear_hashes(root)
        for row, placement in zip(rows, placements):
            try:
                source = row["path"]
                if redirected(source):
                    raise OSError("文件指向了其他位置。")
                content = source.read_bytes()
                digest = hashlib.sha256(content).hexdigest()
                if digest != row["digest"]:
                    raise ValueError("文件在预览后已有变化。")
                if row["kind"] == "image":
                    if digest in image_hashes:
                        result["duplicates"] += 1
                        continue
                    now = datetime.now().astimezone()
                    suffix, width, height = image_info(content)
                    day = row["date"]
                    number = int(row["order"] or 1)
                    display = f"{day} · {number:02}" if row["order"] or placement["multiple"] else day
                    archive.save_locked(content, {"provider": "百里", "scoreDate": day,
                                                  "scorePrefix": row.get("prefix", ""), "sequence": number,
                                                  "displayTime": display,
                                                  "createdAt": now.isoformat(timespec="seconds"),
                                                  "fileName": row["name"]},
                                        day, suffix, width, height, number)
                    image_hashes.add(digest)
                    result["images"] += 1
                else:
                    gear_time = row.get("modifiedAt") or row.get("createdAt", "")
                    file = gear_hashes.get(digest)
                    if file is None:
                        file = _copy_gear(root, content, gear_time)
                        gear_hashes[digest] = file
                        result["gears"] += 1
                    else:
                        result["duplicates"] += 1
                    result["gearUrls"].append(QUrl.fromLocalFile(str(file)))
                    result["gearTimes"].append(gear_time)
            except _READ_ERRORS:
                logging.warning("Could not import a score or gear file", exc_info=True)
                result["failures"].append(row["name"])
    return result


class _ImportSignals(QObject):
    finished = Signal(dict)


class _ImportWork(QRunnable):
    def __init__(self, operation, *args):
        super().__init__()
        self.operation = operation
        self.args = args
        self.signals = _ImportSignals()

    def run(self):
        try:
            result = self.operation(*self.args)
        except _READ_ERRORS:
            logging.warning("Score import failed", exc_info=True)
            result = {"error": "无法读取或保存所选文件，请检查目录权限后重试。"}
        self.signals.finished.emit(result)


class ScoreImporter(QObject):
    changed = Signal()
    imported = Signal()

    def __init__(self, data_root, parent=None):
        super().__init__(parent)
        self.data_root = data_root
        self._rows = []
        self._groups = {}
        self._state = {"phase": "idle"}

    @Property("QVariantMap", notify=changed)
    def state(self):
        return self._state

    @Slot("QVariantList", result="QVariantList")
    def orderPreview(self, edits):
        return _planned_orders(edits, self._groups)

    def _set(self, **changes):
        self._state = {**self._state, **changes}
        self.changed.emit()

    def _run(self, callback, operation, *args):
        task = _ImportWork(operation, self.data_root, *args)
        task.signals.finished.connect(callback, Qt.ConnectionType.QueuedConnection)
        QThreadPool.globalInstance().start(task)

    @Slot(QUrl, bool)
    def preview(self, url, folder):
        if self._state["phase"] in ("scanning", "importing") or not url.isLocalFile():
            return
        self._rows = []
        self._set(phase="scanning", rows=[], error="", issue={}, result={}, skipped=0)
        self._run(self._preview_ready, _preview, Path(url.toLocalFile()), folder)

    @Slot(dict)
    def _preview_ready(self, result):
        self._rows = result.get("rows", [])
        self._groups = result.get("groups", {})
        rows = [{**{key: entry[key] for key in ("kind", "name", "date", "order", "prefix", "count", "local",
                                               "modifiedAt", "createdAt")},
                 "thumbnail": QUrl.fromLocalFile(str(entry["path"])) if entry["kind"] == "image" else QUrl()}
                for entry in self._rows]
        error = result.get("error", "")
        if not rows and not error:
            error = "没有找到可导入的评分图或 Gear。"
        self._set(phase="preview" if rows else "idle", rows=rows, skipped=result.get("skipped", 0), error=error)

    @Slot("QVariantList", bool, result="QVariantMap")
    def commit(self, edits, auto_score):
        if self._state["phase"] != "preview" or len(edits) != len(self._rows):
            return {"message": "请重新选择要导入的内容。"}
        selected = []
        for index, (row, edit) in enumerate(zip(self._rows, edits)):
            if not edit.get("selected"):
                continue
            day = normalized_date(str(edit.get("date", "")).strip()) if row["kind"] == "image" else ""
            order = str(edit.get("order", "")).strip() if day else ""
            prefix = str(edit.get("prefix", "")).strip() if day else ""
            if row["kind"] == "image" and not day:
                return {"message": f"请为「{row['name']}」填写有效的日期，或取消勾选。", "index": index, "field": "date"}
            if order and (not re.fullmatch(r"[0-9]{1,2}", order) or int(order) == 0):
                return {"message": f"「{row['name']}」的顺序编号须为 1–99。", "index": index, "field": "order"}
            if len(prefix) > SCORE_PREFIX_LIMIT:
                return {"message": f"「{row['name']}」的记录前缀最多 {SCORE_PREFIX_LIMIT} 个字符。",
                        "index": index, "field": "prefix"}
            selected.append({**row, "date": day, "order": int(order) if order else None, "prefix": prefix,
                             "draftIndex": index})
        if not selected:
            return {"message": "请至少勾选一个文件。"}
        if auto_score and not any(row["kind"] == "gear" for row in selected):
            return {"message": "请勾选需要评分的 Gear。"}
        if issue := _order_issue(selected, _planned_orders(selected, self._groups)):
            return issue
        self._set(phase="importing", error="", issue={}, autoScore=auto_score)
        self._run(self._import_ready, _save_batch, selected)
        return {}

    @Slot(dict)
    def _import_ready(self, result):
        if result.get("error"):
            self._groups = result.get("groups", self._groups)
            self._set(phase="preview", error=result["error"], issue=result.get("issue", {}))
            return
        self._set(phase="done", result=result, error="")
        self.imported.emit()

    @Slot()
    def reset(self):
        if self._state["phase"] not in ("scanning", "importing"):
            self._rows = []
            self._groups = {}
            self._state = {"phase": "idle"}
            self.changed.emit()
