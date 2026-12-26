"""Manage the original score images separately from their history records."""

from collections import defaultdict
from contextlib import contextmanager, suppress
from calendar import monthrange
from datetime import date, datetime
import hashlib
from io import BytesIO
from itertools import count
import json
import os
from pathlib import Path
import re
import stat
from uuid import uuid4

from PIL import Image
from PySide6.QtCore import QIODevice, QLockFile, QSaveFile


RECORD_ID = re.compile(r"[0-9]{8}-[0-9]{6}-[0-9a-f]{8}")
LEGACY_IMAGES = {"score.jpg", "score.png", "score.webp"}
IMAGE_EXTENSIONS = {".jpg", ".jpeg", ".png", ".webp"}
GALLERY_IMAGE = re.compile(r"(\d{4}-\d{2}(?:-\d{2})?)_(\d{2,})\.(jpg|png|webp)")
DATE_INPUT = re.compile(r"([0-9]{4})-([0-9]{1,2})(?:-([0-9]{1,2}))?")
GEAR_TIME_INPUT = re.compile(r"([0-9]{4}-[0-9]{1,2}-[0-9]{1,2})[ T]([0-9]{1,2}):([0-9]{2})")
SCORE_PREFIX_LIMIT = 32
IMPORT_NAME = re.compile(
    rf"(?:(.{{1,{SCORE_PREFIX_LIMIT}}})_)?(?:score-)?([0-9]{{4}}-[0-9]{{1,2}}(?:-[0-9]{{1,2}})?)(?:_([0-9]{{1,2}}))?",
    re.I,
)
GALLERY_DIR = "score-images"


def redirected(path):
    info = path.lstat()
    return stat.S_ISLNK(info.st_mode) or bool(getattr(info, "st_file_attributes", 0) & 0x400)


def write_file(path, content):
    target = QSaveFile(str(path))
    if not target.open(QIODevice.OpenModeFlag.WriteOnly):
        return False
    if target.write(content) != len(content):
        target.cancelWriting()
        return False
    return target.commit()


def write_record(path, metadata):
    content = (json.dumps(metadata, ensure_ascii=False, indent=2) + "\n").encode("utf-8")
    return write_file(path, content)


def read_record(root, key):
    if not RECORD_ID.fullmatch(key):
        return None
    folder = root / key
    try:
        record_path = folder / "score.json"
        if redirected(root) or redirected(folder) or redirected(record_path):
            return None
        metadata = json.loads(record_path.read_text(encoding="utf-8"))
        name = metadata.get("image") if isinstance(metadata, dict) else None
        if isinstance(name, str) and name in LEGACY_IMAGES:
            image = folder / name
        elif isinstance(name, str) and GALLERY_IMAGE.fullmatch(name):
            gallery = root.parent / GALLERY_DIR
            if redirected(gallery):
                return None
            image = gallery / name
        else:
            return None
        return (metadata, image) if image.is_file() and not redirected(image) else None
    except (OSError, ValueError, TypeError):
        return None


def parse_date(text):
    match = DATE_INPUT.fullmatch(text)
    if match:
        try:
            return date(int(match[1]), int(match[2]), int(match[3] or 1))
        except ValueError:
            pass
    return None


def normalized_date(text):
    parsed = parse_date(text)
    if parsed is None:
        return ""
    formatted = parsed.isoformat()
    return formatted[:7] if text.count("-") == 1 else formatted


def date_from_name(path):
    match = IMPORT_NAME.fullmatch(path.stem)
    if match and (day := normalized_date(match[2])):
        order = str(int(match[3])).zfill(2) if match[3] and int(match[3]) else ""
        return day, order, (match[1] or "").strip()
    return "", "", ""


def local_score_date(metadata):
    day = metadata.get("scoreDate")
    return normalized_date(day) if isinstance(day, str) else ""


def score_prefix(metadata):
    prefix = metadata.get("scorePrefix")
    return prefix.strip() if isinstance(prefix, str) else ""


def score_group(day, prefix):
    return f"{day}/{prefix.casefold()}"


def local_score_order(metadata):
    number = metadata.get("sequence")
    if type(number) is int and number > 0 and metadata.get("displayTime") == f"{metadata.get('scoreDate')} · {number:02}":
        return number
    return None


def score_orders(records):
    """Count existing local records and reserve only their saved order numbers."""
    groups = defaultdict(lambda: {"size": 0, "numbers": []})
    for _, (metadata, _) in records:
        if day := local_score_date(metadata):
            group = groups[score_group(day, score_prefix(metadata))]
            group["size"] += 1
            if number := local_score_order(metadata):
                group["numbers"].append(number)
    return dict(groups)


def read_timestamp(value):
    try:
        return datetime.fromisoformat(value)
    except (ValueError, TypeError):
        return None


def recorded_datetime(metadata):
    return read_timestamp(metadata.get("createdAt"))


def score_timestamp(metadata):
    return read_timestamp(metadata.get("gearDataAt")) or recorded_datetime(metadata)


def parse_gear_time(text):
    match = GEAR_TIME_INPUT.fullmatch(text)
    if match and (day := parse_date(match[1])):
        try:
            return datetime(day.year, day.month, day.day, int(match[2]), int(match[3])).astimezone()
        except (ValueError, OSError, OverflowError):
            return None
    return None


def file_timestamps(path):
    try:
        stats = path.stat()
    except OSError:
        return {}
    birth = getattr(stats, "st_birthtime", stats.st_ctime if os.name == "nt" else None)
    times = {}
    for key, stamp in (("modified", stats.st_mtime), ("created", birth)):
        if stamp is not None:
            with suppress(ValueError, OSError, OverflowError):
                times[key] = datetime.fromtimestamp(stamp).astimezone().isoformat(timespec="seconds")
    return times


def score_period(metadata):
    text = metadata.get("scoreDate", "")
    if isinstance(text, str) and (parsed := parse_date(text)):
        return parsed, "month" if text.count("-") == 1 else "day"
    timestamp = score_timestamp(metadata)
    return (timestamp.date(), "time") if timestamp else (None, "")


def score_sort_key(metadata, key):
    day, precision = score_period(metadata)
    if day is None:
        return (0, 0, 0, key)
    if precision == "time":
        when = score_timestamp(metadata)
        try:
            position = when.timestamp()
        except (OverflowError, OSError, ValueError):
            position = 0
    else:
        position = local_score_order(metadata) or 0
    return day.toordinal(), {"month": 0, "day": 1, "time": 2}[precision], position, key


def score_plot_time(metadata, precision, day):
    try:
        if precision == "time":
            return score_timestamp(metadata).timestamp()
        stamp = datetime.combine(day, datetime.min.time()).timestamp()
        return stamp + monthrange(day.year, day.month)[1] * 43200 if precision == "month" else stamp
    except (OverflowError, OSError, ValueError):
        return None


def image_info(data):
    with Image.open(BytesIO(data)) as image:
        suffix = {"JPEG": "jpg", "PNG": "png", "WEBP": "webp"}.get(image.format)
        if suffix is None:
            raise ValueError("不支持这种图片格式。")
        width, height = image.size
        image.verify()
    return suffix, width, height


def digest_file(path):
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for piece in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(piece)
    return digest.hexdigest()


class ScoreArchive:
    def __init__(self, root):
        self.root = Path(root)
        self.gallery = self.root.parent / GALLERY_DIR

    @contextmanager
    def locked(self):
        self.root.mkdir(parents=True, exist_ok=True)
        if redirected(self.root):
            raise OSError("评分记录目录指向了其他位置。")
        lock = QLockFile(str(self.root / ".archive.lock"))
        if not lock.tryLock(3000):
            raise OSError("评分图库正在使用，请稍后再试。")
        try:
            yield
        finally:
            lock.unlock()

    def ensure_gallery(self):
        self.gallery.mkdir(parents=True, exist_ok=True)
        if redirected(self.gallery):
            raise OSError("评分图库指向了其他位置。")

    def records(self):
        for folder in self.root.glob("*"):
            entry = read_record(self.root, folder.name)
            if entry is not None:
                yield folder.name, entry

    def image_hashes(self):
        hashes = set()
        for _, (metadata, image) in self.records():
            digest = metadata.get("sha256")
            if isinstance(digest, str):
                hashes.add(digest)
            else:
                with suppress(OSError):
                    hashes.add(digest_file(image))
        return hashes

    def _store_image(self, content, day, suffix, preferred=None):
        self.ensure_gallery()
        occupied = {int(match[2]) for path in self.gallery.glob(f"{day}_*")
                    if (match := GALLERY_IMAGE.fullmatch(path.name))}
        for sequence in count(preferred or 1):
            if sequence in occupied:
                continue
            image = self.gallery / f"{day}_{sequence:02}.{suffix}"
            try:
                stream = image.open("xb")
            except FileExistsError:
                continue
            try:
                with stream:
                    stream.write(content)
            except OSError:
                with suppress(OSError):
                    image.unlink()
                raise
            return image, sequence

    def save(self, content, metadata, *, preferred=None):
        suffix, width, height = image_info(content)
        day = metadata.get("scoreDate") or score_timestamp(metadata).date().isoformat()
        with self.locked():
            return self.save_locked(content, metadata, day, suffix, width, height, preferred)

    def save_locked(self, content, metadata, day, suffix, width, height, preferred):
        now = datetime.now().astimezone()
        record = self.root / f"{now:%Y%m%d-%H%M%S}-{uuid4().hex[:8]}"
        record.mkdir()
        image = None
        try:
            image, sequence = self._store_image(content, day, suffix, preferred)
            metadata = {**metadata, "image": image.name, "width": width, "height": height,
                        "sha256": hashlib.sha256(content).hexdigest()}
            if "scoreDate" in metadata:
                metadata.setdefault("sequence", sequence)
                metadata.setdefault("displayTime", f"{day} · {sequence:02}" if preferred else day)
            if not write_record(record / "score.json", metadata):
                raise OSError("未能保存评分记录。")
        except OSError:
            if image is not None:
                with suppress(OSError):
                    image.unlink()
            with suppress(OSError):
                record.rmdir()
            raise
        return record.name, metadata, image

    def migrate_legacy(self):
        legacy = [(key, entry) for key, entry in self.records() if entry[0]["image"] in LEGACY_IMAGES]
        if not legacy:
            return
        with self.locked():
            for key, _ in sorted(legacy, key=lambda row: score_sort_key(row[1][0], row[0])):
                entry = read_record(self.root, key)
                if entry is None or entry[0]["image"] not in LEGACY_IMAGES:
                    continue
                metadata, original = entry
                day, _ = score_period(metadata)
                if day is None:
                    continue
                content = original.read_bytes()
                image, _ = self._store_image(content, day.isoformat(), original.suffix[1:])
                changed = {**metadata, "image": image.name, "sha256": hashlib.sha256(content).hexdigest()}
                if not write_record(self.root / key / "score.json", changed):
                    image.unlink(missing_ok=True)
                    raise OSError("未能迁移评分记录。")
                with suppress(OSError):
                    original.unlink()
