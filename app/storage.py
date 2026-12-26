"""Plan and execute cleanup inside the toolbox's local data directory."""

from collections import defaultdict
from contextlib import ExitStack, contextmanager, suppress
from dataclasses import dataclass
import os
from pathlib import Path
import re
from shutil import copyfileobj
import stat
from tempfile import SpooledTemporaryFile
from uuid import uuid4

from bot.records import DataStore, process_alive

from .equipment import shortcut_target
from .score_archive import GALLERY_IMAGE, LEGACY_IMAGES, ScoreArchive, read_record


CLEANUP_TYPES = {
    "toolbox": "工具箱运行日志",
    "bookmarks": "刷取日志",
    "diagnostics": "刷取诊断文件",
    "equipment": "装备获取日志",
    "exports": "装备导出（gear.txt）",
    "history": "刷取记录（含模拟和异常）",
    "scores": "百里评分数据",
}
IMPORTANT_CLEANUP_TYPES = frozenset(("exports", "history", "scores"))
TASK_ID = re.compile(r"\d{8}-\d{6}-[0-9a-f]{8}")
PENDING_SCORE_FILE = re.compile(r"\.(.+)\.[0-9a-f]{32}\.deleting")
SCORE_RECORD_FILES = LEGACY_IMAGES | {"score.json"}


def format_size(size):
    value = float(size)
    for unit in ("B", "KB", "MB", "GB"):
        if value < 1024 or unit == "GB":
            return f"{size} B" if unit == "B" else f"{value:.1f} {unit}"
        value /= 1024


@dataclass(frozen=True)
class CleanupPlan:
    types: tuple
    files: dict
    records: tuple
    run_ids: tuple = ()
    score_ids: tuple = ()
    score_groups: tuple = ()

    def summary(self):
        return {
            "types": [CLEANUP_TYPES[key] for key in self.types],
            "fileCount": len(self.files),
            "recordCount": len(self.records),
            "scoreCount": len(self.score_ids),
            "size": format_size(sum(info[0] for info in self.files.values())),
            "exports": "exports" in self.types,
            "history": "history" in self.types,
            "scores": "scores" in self.types,
            "important": any(key in IMPORTANT_CLEANUP_TYPES for key in self.types),
        }


class LocalStorage:
    def __init__(self, root, current_log):
        self.root = root.resolve()
        self.current_log = current_log

    @property
    def score_archive(self):
        return ScoreArchive(self.root / "scores")

    def _safe_path(self, relative):
        relative = Path(relative)
        if relative.anchor or not relative.parts or ".." in relative.parts:
            raise ValueError("清理路径不在工具箱数据目录内。")
        path = self.root
        for part in relative.parts:
            path /= part
            try:
                info = path.lstat()
            except FileNotFoundError:
                continue
            if stat.S_ISLNK(info.st_mode) or getattr(info, "st_file_attributes", 0) & 0x400:
                raise ValueError("已跳过链接或目录联接。")
        return path

    def _files_below(self, relative):
        try:
            folder = self._safe_path(relative)
        except ValueError:
            return
        for parent, directories, files in os.walk(folder):
            for name in directories + files:
                child = Path(parent, name).relative_to(self.root)
                try:
                    path = self._safe_path(child)
                except ValueError:
                    if name in directories:
                        directories.remove(name)
                    continue
                if name in files and path.is_file():
                    yield child

    @contextmanager
    def history(self, *, writable=False):
        store = DataStore(self._safe_path("bookmarks"))
        try:
            demo = self._safe_path("demo-history.sqlite")
            if demo.is_file():
                store.include_simulation_history(demo, writable=writable)
            yield store
        finally:
            store.close()

    def _other_toolbox_log_is_active(self, relative):
        match = re.fullmatch(r"toolbox-\d{8}-\d{6}-p(\d+)-[0-9a-f]{8}\.log", relative.name)
        return bool(match and process_alive(int(match[1])))

    def _equipment_files(self, selected, pending):
        for file in self._files_below("equipment"):
            if len(file.parts) != 3 or not TASK_ID.fullmatch(file.parts[1]):
                continue
            if pending and self.root / file.parent == pending:
                continue
            if (file.name == "scan.log" and "equipment" in selected
                    or file.name == "gear.txt" and "exports" in selected):
                yield file

    def _score_cleanup(self, score_ids):
        archive = self.score_archive
        groups = defaultdict(set)
        leftovers = set()
        directories = [Path("scores", key) for key in score_ids] if score_ids else [Path("scores")]
        for folder in directories:
            for file in self._files_below(folder):
                if len(file.parts) != 3 or not TASK_ID.fullmatch(file.parts[1]):
                    continue
                if file.name in SCORE_RECORD_FILES:
                    groups[file.parts[1]].add(file)
                elif not score_ids and (match := PENDING_SCORE_FILE.fullmatch(file.name)) and match[1] in SCORE_RECORD_FILES:
                    leftovers.add(file)

        entries = ((key, read_record(archive.root, key)) for key in score_ids) if score_ids else archive.records()
        for key, entry in entries:
            if entry is not None and entry[1].parent == archive.gallery:
                groups[key].add(entry[1].relative_to(self.root))
        if not score_ids:
            gallery = archive.gallery.relative_to(self.root)
            for file in self._files_below(gallery):
                if file.parent == gallery and (match := PENDING_SCORE_FILE.fullmatch(file.name)) and GALLERY_IMAGE.fullmatch(match[1]):
                    leftovers.add(file)

        batches = []
        for key in score_ids or sorted(groups):
            files = groups.get(key)
            if not files:
                raise ValueError("有评分记录已不存在，请重新选择。")
            # The image is removed before its metadata. Restore images first on error as well.
            batches.append(tuple(sorted(files, key=lambda file: (file.name == "score.json", file))))
        return batches, leftovers

    def plan(self, selected, pending=None, run_id="", *, score_id="", run_ids=(), score_ids=()):
        run_ids = tuple(sorted(set(run_ids) | ({run_id} if run_id else set())))
        score_ids = tuple(sorted(set(score_ids) | ({score_id} if score_id else set())))
        if any(key not in CLEANUP_TYPES for key in selected) or (run_ids and set(selected) != {"history"}):
            raise ValueError("请选择有效的清理类型。")
        if score_ids and (set(selected) != {"scores"} or not all(TASK_ID.fullmatch(key) for key in score_ids)):
            raise ValueError("找不到所选装备评分记录。")
        paths, record_ids = set(), []
        score_groups = []
        if "toolbox" in selected:
            paths.update(file for file in self._files_below("logs")
                         if file.suffix.lower() == ".log" and file.name != self.current_log
                         and not self._other_toolbox_log_is_active(file))
        if "bookmarks" in selected:
            paths.update(file for file in self._files_below(Path("bookmarks", "logs"))
                         if file.suffix.lower() == ".log" or file.name.endswith(".performance.json"))
        if "diagnostics" in selected:
            paths.update(self._files_below(Path("bookmarks", "diagnostics")))
        if "equipment" in selected or "exports" in selected:
            paths.update(self._equipment_files(selected, pending))
        if "scores" in selected:
            score_groups, leftovers = self._score_cleanup(score_ids)
            paths.update(leftovers)
            for group in score_groups:
                paths.update(group)
        if "exports" in selected and os.name == "nt":
            exports = {self.root / file for file in paths if file.name == "gear.txt"}
            for file in self._files_below("gears"):
                if len(file.parts) == 2 and file.name.startswith("gear-") and file.suffix.lower() == ".lnk":
                    if shortcut_target(self.root / file) in exports:
                        paths.add(file)
        if "history" in selected:
            with self.history() as store:
                target_ids = set(run_ids)
                for record in store.managed_history(run_ids[0] if len(run_ids) == 1 else None):
                    if target_ids and record["id"] not in target_ids:
                        continue
                    record_ids.append(record["id"])
                    if not record["id"].startswith("demo-"):
                        files, _ = store.history_artifacts(record)
                        paths.update(file.relative_to(self.root) for file in files)
                if target_ids and set(record_ids) != target_ids:
                    raise ValueError("有刷取记录已不存在，请重新选择。")
        files = {}
        for relative in sorted(paths):
            try:
                info = self._safe_path(relative).stat()
            except FileNotFoundError:
                continue
            if stat.S_ISREG(info.st_mode):
                files[relative] = (info.st_size, info.st_mtime_ns, info.st_ino)
        return CleanupPlan(tuple(key for key in CLEANUP_TYPES if key in selected), files,
                           tuple(sorted(record_ids)), run_ids, score_ids, tuple(score_groups))

    def execute(self, plan):
        removed, failures = 0, 0
        grouped_files = set()
        for group in plan.score_groups:
            count, errors = self._remove_score_group(group)
            removed += count
            failures += errors
            grouped_files.update(group)
        for file in plan.files:
            if file in grouped_files:
                continue
            try:
                self._safe_path(file).unlink()
                removed += 1
            except (OSError, ValueError):
                failures += 1
        if plan.records and not failures:
            with self.history(writable=True) as store:
                store.remove_history_records(plan.records)
        return removed, failures

    def _remove_score_group(self, files):
        staged = []
        deleted = {}
        with ExitStack() as backups:
            try:
                for file in files:
                    original = self._safe_path(file)
                    pending = original.with_name(f".{original.name}.{uuid4().hex}.deleting")
                    original.rename(pending)
                    staged.append((original, pending))
                for original, pending in staged:
                    backup = backups.enter_context(SpooledTemporaryFile(max_size=1024 * 1024))
                    info = pending.stat()
                    with pending.open("rb") as source:
                        copyfileobj(source, backup)
                    pending.unlink()
                    deleted[original] = backup, info
            except (OSError, ValueError):
                failures = 1
                for original, pending in staged:
                    try:
                        if original in deleted:
                            backup, info = deleted[original]
                            backup.seek(0)
                            with pending.open("xb") as output:
                                copyfileobj(backup, output)
                            with suppress(OSError):
                                os.utime(pending, ns=(info.st_atime_ns, info.st_mtime_ns))
                        if original.exists():
                            raise FileExistsError(original)
                        pending.rename(original)
                    except OSError:
                        failures += 1
                return 0, failures
        return len(staged), 0
