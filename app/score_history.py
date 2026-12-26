"""Local 百里 result history, including offline recognition and manual corrections."""

from collections import Counter
import json
import logging
from pathlib import Path
import re

from PySide6.QtCore import (QAbstractListModel, QModelIndex, QObject, Property, QRunnable,
                           QStandardPaths, QThreadPool, QTimer, Qt, QUrl, Signal, Slot)
from PySide6.QtGui import QDesktopServices, QGuiApplication

from .score_archive import (RECORD_ID, SCORE_PREFIX_LIMIT, ScoreArchive, local_score_date, local_score_order, normalized_date,
                            parse_gear_time, read_record, read_timestamp, recorded_datetime, score_group,
                            score_orders, score_period, score_plot_time, score_prefix, score_sort_key,
                            write_file, write_record)
from .score_recognition import RECOGNITION_VERSION, SCORE_FIELDS, SCORE_NUMBER, ScoreRecognizer
from .score_folders import ScoreFolders


_RECOGNITION_HINTS = {
    "layout": "未能确认评分图的版式。可导入百里原图，或手动补填分数。",
    "chart_scale": "雷达图刻度未能确认，部分六维分数需要核对。",
    "partial": "部分分数未能确认，可以对照原图核对。",
    "unreadable": "已识别评分图版式，未读到可用的分数。可以对照原图手动填写。",
}


def _valid_scores(fields):
    if not isinstance(fields, dict):
        return {}
    return {key: fields[key] for key, _ in SCORE_FIELDS
            if type(fields.get(key)) is int and 0 <= fields[key] <= 999_999_999}


def _score_data(metadata):
    data = metadata.get("scores")
    data = data if isinstance(data, dict) else {}
    values = _valid_scores(data.get("values"))
    edited = data.get("edited")
    edited = [key for key, _ in SCORE_FIELDS if isinstance(edited, list) and key in edited]
    candidates = {key: value for key, value in _valid_scores(data.get("candidates")).items()
                  if key not in values and key not in edited}
    version = data.get("recognitionVersion", 0)
    issue = data.get("recognitionIssue")
    return {"values": values, "edited": edited, "recognized": data.get("recognized") is True,
            "candidates": candidates, "recognitionVersion": version if type(version) is int else 0,
            "recognitionIssue": issue if isinstance(issue, str) and issue in _RECOGNITION_HINTS else ""}


def _initial_scores(metadata):
    snapshot = metadata.get("initialScores")
    if not isinstance(snapshot, dict):
        return None
    data = _score_data({"scores": snapshot})
    return data if data["recognized"] and not data["edited"] else None


def _score_fields(data):
    values, candidates = data["values"], data["candidates"]
    return [
        {"key": field, "label": label, "text": str(values[field]) if field in values else "",
         "candidate": str(candidates[field]) if field in candidates else "",
         "value": values.get(field, 0), "known": field in values,
         "manual": field in data["edited"]}
        for field, label in SCORE_FIELDS
    ]


def _needs_read(data):
    filled = data["values"].keys() | set(data["edited"])
    return len(filled) < len(SCORE_FIELDS) and (
        not data["recognized"] or data["recognitionVersion"] < RECOGNITION_VERSION
    )


def _is_gear_score(metadata):
    return "itemCount" in metadata and not local_score_date(metadata)


def _elapsed_text(earlier, later):
    start, first_precision = score_period(earlier)
    end, last_precision = score_period(later)
    if start is None or end is None:
        return "日期待核对"
    if "month" in (first_precision, last_precision):
        months = (end.year - start.year) * 12 + end.month - start.month
        return f"约 {months} 个月" if months else "同月"
    if "day" in (first_precision, last_precision):
        days = (end - start).days
        return f"{days} 天" if days else "同日"
    start_time = score_plot_time(earlier, first_precision, start)
    end_time = score_plot_time(later, last_precision, end)
    if start_time is None or end_time is None:
        return "日期待核对"
    minutes = int((end_time - start_time) / 60)
    if minutes >= 1440:
        return f"{minutes // 1440} 天"
    if minutes >= 60:
        return f"{minutes // 60} 小时"
    return f"{minutes} 分钟" if minutes > 0 else "不足 1 分钟"


def _compare_scores(baseline, latest):
    comparison = {"baseline": baseline, "latest": latest, "waiting": baseline["id"] == latest["id"]}
    if comparison["waiting"]:
        return comparison
    baseline_values = {field["key"]: field["value"] for field in baseline["fields"] if field["known"]}
    changes = {field["key"]: field["value"] - baseline_values[field["key"]]
               for field in latest["fields"] if field["known"] and field["key"] in baseline_values}
    axis_changes = [(field["label"], changes[field["key"]]) for field in latest["fields"][1:]
                    if field["key"] in changes]
    maximum = max((change for _, change in axis_changes), default=0)
    comparison.update(
        elapsed=_elapsed_text(baseline, latest),
        totalChange=changes.get("total"),
        openerChange=changes.get("opener"),
        canCompareAxes=bool(axis_changes),
        bestChange=maximum if maximum > 0 else None,
        bestLabels="、".join(label for label, change in axis_changes if change == maximum and maximum > 0),
    )
    return comparison


class _ScoreReadSignals(QObject):
    finished = Signal(str, dict, bool)


class _ReadScore(QRunnable):
    def __init__(self, key, path):
        super().__init__()
        self.key = key
        self.path = path
        self.signals = _ScoreReadSignals()

    def run(self):
        try:
            result = ScoreRecognizer().read_score(self.path)
        except Exception:
            logging.exception("Could not read the 百里 score image")
            self.signals.finished.emit(self.key, {}, True)
        else:
            self.signals.finished.emit(self.key, result, False)


class _ScoreRecordList(QAbstractListModel):
    _RECORD_ROLE = Qt.ItemDataRole.UserRole + 1

    def __init__(self, parent):
        super().__init__(parent)
        self._rows = []

    def roleNames(self):
        return {self._RECORD_ROLE: b"entry"}

    def rowCount(self, parent=QModelIndex()):
        return 0 if parent.isValid() else len(self._rows)

    def data(self, index, role=Qt.ItemDataRole.DisplayRole):
        if role == self._RECORD_ROLE and index.isValid():
            return self._rows[index.row()]
        return None

    def replace(self, rows):
        before = self._rows
        if [row["id"] for row in rows] != [row["id"] for row in before]:
            self.beginResetModel()
            self._rows = rows
            self.endResetModel()
        else:
            self._rows = rows
            for number, (old, new) in enumerate(zip(before, rows)):
                if old != new:
                    index = self.index(number, 0)
                    self.dataChanged.emit(index, index, [self._RECORD_ROLE])


class ScoreHistory(QObject):
    changed = Signal()
    pointsChanged = Signal()
    archivePrepared = Signal()
    recordDetailsChanged = Signal()

    def __init__(self, root, parent=None):
        super().__init__(parent)
        self.root = root
        self.archive = ScoreArchive(root)
        self._prepared = False
        self._raw = {}
        self._ordered_keys = []
        self._baseline_key = ""
        self._folders = ScoreFolders(self.root / "folders.json")
        self._active_folder = ""
        self._state = {"records": [], "points": [], "baselineId": "", "comparison": {},
                       "folders": [], "activeFolder": "", "unfiledCount": 0}
        self._record_list = _ScoreRecordList(self)
        self._visible_records = {}
        self._pending = {}
        self._failed = set()
        self._active = ""
        self._dispatch = QTimer(self, interval=0, singleShot=True)
        self._dispatch.timeout.connect(self._start_next)
        self._publish_timer = QTimer(self, interval=180, singleShot=True)
        self._publish_timer.timeout.connect(self._publish)

    @Property("QVariantMap", notify=changed)
    def state(self):
        return self._state

    @Property("QVariantMap", notify=changed)
    def overview(self):
        # Keep the complete archive out of QML bindings. Rows use the list model.
        return {**{k: v for k, v in self._state.items() if k not in ("records", "points")},
                "count": len(self._visible_records)}

    @Property("QVariantList", notify=pointsChanged)
    def trendPoints(self):
        return self._state["points"]

    @Slot(str, result="QVariantMap")
    def visibleRecord(self, key):
        if key:
            return self._visible_records.get(key, {})
        return next(iter(self._visible_records.values()), {})

    @Property(QObject, constant=True)
    def recordList(self):
        return self._record_list

    @Slot()
    def prepare(self):
        if not self._prepared:
            self.refresh()

    @Slot()
    def refresh(self):
        prepare_archive = not self._prepared
        if prepare_archive:
            try:
                self.archive.migrate_legacy()
            except OSError:
                logging.warning("Could not move old scores into the image gallery", exc_info=True)
        self._prepared = True
        self._raw = {}
        self._ordered_keys = []
        self._pending.clear()
        for key, entry in self.archive.records():
            self._update_entry(key, entry)
        try:
            self._folders = ScoreFolders.load(self._folders.path)
        except (OSError, ValueError):
            logging.warning("Could not load score folders", exc_info=True)
        self._check_active_folder()
        try:
            baseline = json.loads(self._baseline_path.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            baseline = ""
        self._baseline_key = baseline if isinstance(baseline, str) and baseline in self._raw else ""
        if not self._baseline_key and isinstance(baseline, str) and RECORD_ID.fullmatch(baseline):
            if not self._save_baseline(""):
                logging.warning("Could not clear the missing 百里 score baseline")
        self._publish()
        if prepare_archive:
            self.archivePrepared.emit()

    @property
    def _baseline_path(self):
        return self.root / "baseline.json"

    def _save_baseline(self, key):
        return write_file(self._baseline_path, (json.dumps(key) + "\n").encode("utf-8"))

    @Slot(str, result=str)
    def setBaseline(self, key):
        self.prepare()
        if key:
            entry = read_record(self.root, key)
            if entry is None:
                return "这条评分记录已不存在。"
        if key == self._baseline_key:
            return ""
        if not self._save_baseline(key):
            return "无法保存对比基准，请检查数据目录。"
        self._baseline_key = key
        if key:
            self._update_entry(key, entry)
        self._publish()
        return ""

    def register(self, key):
        entry = read_record(self.root, key)
        if entry is not None:
            self._update_entry(key, entry)
            self._publish()

    def _check_active_folder(self):
        if (not self._folders.folders or self._active_folder and self._active_folder != "unfiled"
                and not any(folder["id"] == self._active_folder for folder in self._folders.folders)):
            self._active_folder = ""

    @Slot(str, result=str)
    def showFolder(self, key):
        self.prepare()
        if key not in ("", "unfiled") and not any(folder["id"] == key for folder in self._folders.folders):
            return "这个文件夹已不存在。"
        if self._active_folder != key:
            self._active_folder = key
            self._check_active_folder()
            self._publish()
        return ""

    def _edit_folders(self, action):
        self.prepare()
        try:
            with self.archive.locked():
                folders = ScoreFolders.load(self._folders.path)
                records = dict(self.archive.records())
                action(folders, records)
                folders.save(records)
        except (OSError, ValueError) as error:
            return str(error)
        self._folders = folders
        self._check_active_folder()
        self._publish()
        return ""

    @Slot(str, str, result=str)
    def createScoreFolder(self, name, record):
        def create(folders, records):
            target = folders.create(name)
            if record:
                folders.move_record(record, target, records)
        return self._edit_folders(create)

    @Slot(str, str, result=str)
    def renameScoreFolder(self, key, name):
        return self._edit_folders(lambda folders, _: folders.rename(key, name))

    @Slot(str, str, result=str)
    def moveScoreToFolder(self, record, target):
        return self._edit_folders(lambda folders, records: folders.move_record(record, target, records))

    @Slot(str, str, bool, result=str)
    def reorderScoreFolder(self, key, target, after):
        return self._edit_folders(lambda folders, _: folders.reorder(key, target, after))

    @Slot(str, result=str)
    def removeScoreFolder(self, key):
        return self._edit_folders(lambda folders, _: folders.remove(key))

    @Slot(result="QVariantMap")
    def previewPrefixFolders(self):
        self.prepare()
        try:
            return {"groups": self._folders.prefix_plan(self._raw)}
        except ValueError as error:
            return {"error": str(error)}

    @Slot("QVariantList", result=str)
    def organizeScoreFolders(self, plan):
        if not plan:
            return "没有可按前缀整理的记录。"
        return self._edit_folders(lambda folders, records: folders.organize(plan, records))

    def _update_entry(self, key, entry):
        self._raw[key] = entry
        data = _score_data(entry[0])
        if key != self._active and key not in self._failed and _needs_read(data):
            self._pending[key] = entry[1]
            if not self._active:
                self._dispatch.start()

    def _record(self, key):
        metadata, image = self._raw[key]
        folder = self._folders.assignments.get(key, "")
        data = _score_data(metadata)
        values = data["values"]
        fields = _score_fields(data)
        initial = _initial_scores(metadata)
        local_date = local_score_date(metadata)
        data_time = read_timestamp(metadata.get("gearDataAt"))
        generated = recorded_datetime(metadata)
        prefix = score_prefix(metadata)
        display = metadata.get("displayTime", "")
        if prefix and display:
            display = f"{prefix} · {display}"
        record = {**metadata, "id": key, "imageUrl": QUrl.fromLocalFile(str(image)),
                  "displayTime": display,
                  "folderId": folder,
                  "initialFields": _score_fields(initial) if initial else [],
                  "fields": fields, "scoreText": fields[0]["text"],
                  "unknownCount": len(SCORE_FIELDS) - len(values),
                  "recognitionHint": _RECOGNITION_HINTS.get(data["recognitionIssue"], ""),
                  "isLocal": bool(local_date), "localDate": local_date, "localPrefix": prefix,
                  "localOrder": str(local_score_order(metadata) or "") if local_date else "",
                  "isGearScore": _is_gear_score(metadata),
                  "gearTime": data_time.strftime("%Y-%m-%d %H:%M") if data_time else "",
                  "generatedTime": generated.strftime("%Y-%m-%d %H:%M") if generated else "",
                  "isBaseline": key == self._baseline_key,
                  "reading": key == self._active or key in self._pending}
        return record

    @Slot(str, result="QVariantMap")
    def scoreSummary(self, key):
        """The acquisition page is independent of the history sidebar filter."""
        if not key:
            return self._record(self._ordered_keys[0]) if self._ordered_keys else {}
        if key not in self._raw:
            return {}
        current = self._record(key)
        for older in self._ordered_keys[self._ordered_keys.index(key) + 1:]:
            if (self._folders.assignments.get(older, "") == current["folderId"]
                    and score_prefix(self._raw[older][0]) == current["localPrefix"]):
                comparison = _compare_scores(self._record(older), current)
                return {**current, "comparison": comparison}
        return current

    def _publish(self):
        self._publish_timer.stop()
        records = []
        points = []
        baseline = None
        assignments = self._folders.assignments
        counts = Counter(assignments.get(key, "") for key in self._raw)
        # Prefer the stored timestamp for time zones and ties between records.
        ordered = sorted(self._raw.items(), key=lambda row: score_sort_key(row[1][0], row[0]), reverse=True)
        self._ordered_keys = [key for key, _ in ordered]
        for key, (metadata, _) in ordered:
            folder = assignments.get(key, "")
            if self._active_folder and (folder or "unfiled") != self._active_folder:
                continue
            record = self._record(key)
            total = record["fields"][0]
            display = record["displayTime"]
            records.append(record)
            if record["isBaseline"]:
                baseline = record
            day, precision = score_period(metadata)
            if day is not None and total["known"]:
                when = score_plot_time(metadata, precision, day)
                if when is not None:
                    points.append({"id": key, "when": when, "value": total["value"],
                                   "label": display, "monthOnly": precision == "month"})
        points.reverse()
        points.sort(key=lambda point: point["when"])
        points_changed = points != self._state["points"]
        self._visible_records = {record["id"]: record for record in records}
        self._state = {"records": records, "points": points,
                       "baselineId": baseline["id"] if baseline else "",
                       "comparison": _compare_scores(baseline, records[0]) if baseline else {},
                       "folders": [{**folder, "count": counts[folder["id"]]} for folder in self._folders.folders],
                       "activeFolder": self._active_folder, "unfiledCount": counts[""]}
        self._record_list.replace(records)
        if points_changed:
            self.pointsChanged.emit()
        self.changed.emit()

    def _start_next(self):
        if self._active or not self._pending:
            return
        self._active = max(self._pending)
        image = self._pending.pop(self._active)
        task = _ReadScore(self._active, image)
        task.signals.finished.connect(self._apply_reading, Qt.ConnectionType.QueuedConnection)
        QThreadPool.globalInstance().start(task)

    @Slot(str, dict, bool)
    def _apply_reading(self, key, result, failed):
        self._active = ""
        entry = read_record(self.root, key)
        if entry is not None:
            metadata, _ = entry
            data = _score_data(metadata)
            if not failed and _needs_read(data):
                if "initialScores" not in metadata and not data["recognized"]:
                    metadata["initialScores"] = {
                        "values": _valid_scores(result["values"]), "candidates": _valid_scores(result["candidates"]),
                        "recognized": True, "recognitionVersion": RECOGNITION_VERSION,
                        "recognitionIssue": result.get("issue", ""),
                    }
                filled = data["values"].keys() | set(data["edited"])
                data["values"].update({field: number for field, number in result["values"].items()
                                       if field not in filled})
                data["candidates"] = {field: number for field, number in result["candidates"].items()
                                      if field not in filled and field not in data["values"]}
                data["recognized"] = True
                data["recognitionVersion"] = RECOGNITION_VERSION
                data["recognitionIssue"] = result.get("issue", "")
                failed = not self._save_scores(key, metadata, data)
            if failed:
                self._failed.add(key)
            self._raw[key] = entry
        else:
            self._raw.pop(key, None)
        if self._pending:
            # Keep saving each result immediately, but combine closely spaced repaints.
            if not self._publish_timer.isActive():
                self._publish_timer.start()
            self._dispatch.start()
        else:
            self._publish()

    def _save_scores(self, key, metadata, scores):
        updated = {**metadata, "scores": scores}
        if not write_record(self.root / key / "score.json", updated):
            return False
        metadata["scores"] = scores
        return True

    @Slot(str, "QVariantMap", result=str)
    @Slot(str, "QVariantMap", bool, result=str)
    def updateScores(self, key, edits, restore=False):
        return self._update_record(key, edits, restore=restore)

    @Slot(str, str, str, result=bool)
    def hasLocalPeers(self, key, day, prefix):
        date = normalized_date(day.strip())
        group = score_group(date, prefix.strip())
        return bool(date) and any(other != key and score_group(local_score_date(metadata), score_prefix(metadata)) == group
                                  for other, (metadata, _) in self._raw.items())

    @Slot(str, "QVariantMap", str, str, str, result=str)
    @Slot(str, "QVariantMap", str, str, str, bool, result=str)
    def updateLocalRecord(self, key, edits, day, order, prefix=None, restore=False):
        try:
            with self.archive.locked():
                return self._update_record(key, edits, (day, order, prefix), restore=restore)
        except OSError:
            return "评分图库正在使用，或当前无法写入。请稍后重试。"

    @Slot(str, "QVariantMap", str, result=str)
    @Slot(str, "QVariantMap", str, bool, result=str)
    def updateGearRecord(self, key, edits, timestamp, restore=False):
        return self._update_record(key, edits, gear_time=timestamp.strip(), restore=restore)

    def _update_record(self, key, edits, local_fields=None, gear_time=None, restore=False):
        entry = read_record(self.root, key)
        if entry is None:
            return "这条评分记录已不存在。"
        metadata, image = entry
        details_changed = False
        if local_fields is not None:
            before_day = local_score_date(metadata)
            if not before_day:
                return "本地导入的评分记录才可以编辑日期和编号。"
            day = normalized_date(local_fields[0].strip())
            if not day:
                return "请输入有效的日期，例如 2026-4 或 2026-4-4。"
            order = local_fields[1].strip()
            before_order = local_score_order(metadata)
            if order and order != str(before_order) and (not re.fullmatch(r"[0-9]{1,2}", order) or int(order) == 0):
                return "顺序编号须为 1–99 的整数，也可以留空。"
            number = int(order) if order else None
            before_prefix = score_prefix(metadata)
            prefix = before_prefix if local_fields[2] is None else local_fields[2].strip()
            if len(prefix) > SCORE_PREFIX_LIMIT:
                return f"记录前缀最多 {SCORE_PREFIX_LIMIT} 个字符。"
            group = score_group(day, prefix)
            order_changed = group != score_group(before_day, before_prefix) or number != before_order
            details_changed = order_changed or prefix != before_prefix
            if order_changed:
                records = (row for row in self.archive.records() if row[0] != key)
                existing = score_orders(records).get(group, {})
                if number in existing.get("numbers", ()):
                    return "同组已有这个顺序编号，请换一个编号。"
                if existing.get("size") and not number:
                    return "同一天或同一月已有记录，请填写顺序编号。"
                sequence = number or 1
                display = f"{day} · {sequence:02}" if number else day
                metadata.update(scoreDate=day, sequence=sequence, displayTime=display)
            if details_changed:
                metadata["scorePrefix"] = prefix
        if gear_time is not None:
            if not _is_gear_score(metadata):
                return "只有使用 Gear 生成的评分可以编辑装备数据时间。"
            current = read_timestamp(metadata.get("gearDataAt"))
            updated = parse_gear_time(gear_time) if gear_time else None
            if gear_time and updated is None:
                return "请输入有效的装备数据时间，例如 2026-4-4 18:25。"
            fmt = "%Y-%m-%d %H:%M"
            details_changed = (current.strftime(fmt) if current else "") != (updated.strftime(fmt) if updated else "")
            if details_changed:
                if updated is None:
                    metadata.pop("gearDataAt", None)
                else:
                    metadata["gearDataAt"] = updated.isoformat(timespec="minutes")
                display_time = updated or recorded_datetime(metadata)
                metadata["displayTime"] = display_time.strftime(fmt) if display_time else ""

        data = _score_data(metadata)
        if restore:
            data = _initial_scores(metadata)
            if data is None:
                return "这条记录没有可还原的识别结果。"
            # Keep the restored candidate/unknown fields stable until a future recognizer upgrade.
            data["recognitionVersion"] = RECOGNITION_VERSION
        elif edits and "initialScores" not in metadata and data["recognized"] and not data["edited"]:
            # Older records can only promise the last unedited result.
            metadata["initialScores"] = _score_data(metadata)
            metadata["beforeEditOnly"] = True
        for field, label in SCORE_FIELDS:
            if field not in edits:
                continue
            text = str(edits[field]).strip()
            if text and not SCORE_NUMBER.fullmatch(text):
                return f"「{label}」请输入 0 到 999,999,999 之间的整数。"
            if not text:
                data["values"].pop(field, None)
            else:
                data["values"][field] = int(text)
            data["candidates"].pop(field, None)
            if field not in data["edited"]:
                data["edited"].append(field)
        if (edits or details_changed or restore) and not self._save_scores(key, metadata, data):
            return "无法保存评分记录，请检查数据目录。"
        self._raw[key] = (metadata, image)
        self._publish()
        if details_changed:
            self.recordDetailsChanged.emit()
        return ""

    @Slot(str, result=bool)
    def copyCode(self, key):
        entry = read_record(self.root, key)
        code = entry[0].get("code") if entry is not None else None
        if not isinstance(code, str) or not code:
            return False
        QGuiApplication.clipboard().setText(code)
        return True

    @Slot(str, result=str)
    def openImage(self, key):
        entry = read_record(self.root, key)
        if entry is None or not QDesktopServices.openUrl(QUrl.fromLocalFile(str(entry[1]))):
            return "无法打开评分原图。"
        return ""

    @Slot(result=str)
    def openGallery(self):
        try:
            self.archive.ensure_gallery()
        except OSError:
            return "无法打开评分图库，请检查数据目录。"
        if not QDesktopServices.openUrl(QUrl.fromLocalFile(str(self.archive.gallery))):
            return "无法打开评分图库，请检查系统文件管理器。"
        return ""

    @Slot(str, result=QUrl)
    def suggestedFile(self, key):
        entry = read_record(self.root, key)
        if entry is None:
            return QUrl()
        folder = QStandardPaths.writableLocation(QStandardPaths.StandardLocation.PicturesLocation)
        return QUrl.fromLocalFile(str(Path(folder) / f"百里评分-{key}{entry[1].suffix}"))

    @Slot(str, QUrl, result=str)
    def saveImage(self, key, url):
        entry = read_record(self.root, key)
        if entry is None or not url.isLocalFile():
            return "找不到评分原图或保存位置。"
        try:
            target = Path(url.toLocalFile())
            if target.resolve() != entry[1].resolve() and not write_file(target, entry[1].read_bytes()):
                return "无法保存原图，请检查目标位置。"
        except OSError:
            return "无法保存原图，请检查目标位置。"
        return ""
