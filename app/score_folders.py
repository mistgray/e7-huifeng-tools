"""Maintain virtual folders for score history in one atomic index."""

import json
import re
from uuid import uuid4

from .score_archive import RECORD_ID, redirected, score_prefix, write_record


FOLDER_ID = re.compile(r"[0-9a-f]{12}")


class ScoreFolders:
    def __init__(self, path):
        self.path = path
        self.folders = []
        self.assignments = {}

    @classmethod
    def load(cls, path):
        index = cls(path)
        try:
            if redirected(path.parent) or redirected(path):
                raise OSError("文件夹索引指向了其他位置。")
            data = json.loads(path.read_text(encoding="utf-8"))
        except FileNotFoundError:
            return index
        if not isinstance(data, dict) or not isinstance(data.get("folders"), list) or not isinstance(data.get("assignments"), dict):
            raise ValueError("文件夹索引格式有误。")
        known = set()
        for folder in data["folders"]:
            if (not isinstance(folder, dict) or not isinstance(folder.get("id"), str)
                    or not FOLDER_ID.fullmatch(folder["id"]) or folder["id"] in known
                    or not isinstance(folder.get("name"), str) or not folder["name"].strip()):
                raise ValueError("文件夹索引格式有误。")
            known.add(folder["id"])
            index.folders.append({"id": folder["id"], "name": folder["name"]})
        index.assignments = {key: target for key, target in data["assignments"].items()
                             if RECORD_ID.fullmatch(key) and isinstance(target, str) and target in known}
        return index

    def save(self, records):
        self.assignments = {key: target for key, target in self.assignments.items() if key in records}
        if not write_record(self.path, {"folders": self.folders, "assignments": self.assignments}):
            raise OSError("无法保存评分文件夹，请检查数据目录。")

    def _folder(self, key):
        folder = next((folder for folder in self.folders if folder["id"] == key), None)
        if folder is None:
            raise ValueError("这个文件夹已不存在。")
        return folder

    def _name(self, name, key=""):
        name = name.strip()
        if not name or len(name) > 32 or any(ord(char) < 32 for char in name):
            raise ValueError("请输入 1–32 个字符的文件夹名称。")
        if any(folder["id"] != key and folder["name"].casefold() == name.casefold() for folder in self.folders):
            raise ValueError("已存在同名文件夹。")
        return name

    def create(self, name):
        folder = {"id": uuid4().hex[:12], "name": self._name(name)}
        self.folders.append(folder)
        return folder["id"]

    def rename(self, key, name):
        self._folder(key)["name"] = self._name(name, key)

    def move_record(self, record, target, records):
        if record not in records:
            raise ValueError("这条评分记录已不存在。")
        if target:
            self._folder(target)
            self.assignments[record] = target
        else:
            self.assignments.pop(record, None)

    def reorder(self, key, target, after):
        if key != target:
            folder = self._folder(key)
            anchor = self._folder(target)
            self.folders.remove(folder)
            self.folders.insert(self.folders.index(anchor) + int(after), folder)

    def remove(self, key):
        self.folders.remove(self._folder(key))
        self.assignments = {record: target for record, target in self.assignments.items() if target != key}

    def prefix_plan(self, records):
        folders = {item["name"].casefold(): item for item in self.folders}
        grouped = {}
        for key, (metadata, _) in sorted(records.items()):
            prefix = score_prefix(metadata)
            if not prefix or key in self.assignments:
                continue
            folded = prefix.casefold()
            if folded not in grouped:
                known = folders.get(folded)
                grouped[folded] = {"name": known["name"] if known else self._name(prefix),
                                   "target": known["id"] if known else "", "records": []}
            grouped[folded]["records"].append(key)
        return [grouped[key] for key in sorted(grouped)]

    def organize(self, plan, records):
        current = self.prefix_plan(records)
        if plan != current:
            raise ValueError("可整理的记录已变化，请重新预览。")
        for group in current:
            target = group["target"] or self.create(group["name"])
            for key in group["records"]:
                self.assignments[key] = target
