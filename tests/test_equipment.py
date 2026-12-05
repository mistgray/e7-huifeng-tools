import json
import os
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from PySide6.QtCore import QUrl

from app.equipment import EquipmentController, SCORE_URL, shortcut_target


class EquipmentControllerTests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.folder = Path(directory.name) / "示例 装备"
        self.folder.mkdir()
        self.path = self.folder / "装备 02.txt"
        self.controller = EquipmentController()

    def write_export(self):
        item = {"gear": "Weapon", "main": {}, "substats": []}
        self.path.write_text(json.dumps({"items": [item, item]}), encoding="utf-8-sig")
        self.controller.chooseFile(QUrl.fromLocalFile(str(self.path)))

    def test_select_export_and_offer_separate_browser_and_folder_actions(self):
        with patch("app.equipment.QDesktopServices.openUrl", return_value=True) as open_url:
            self.write_export()
            self.assertEqual(self.controller.selection["count"], 2)
            self.assertEqual(self.controller.selection["name"], self.path.name)
            open_url.assert_not_called()
            self.controller.openScore()
            self.controller.openFolder()
        self.assertEqual(
            [call.args[0] for call in open_url.call_args_list],
            [QUrl(SCORE_URL), QUrl.fromLocalFile(str(self.folder))],
        )

    def test_invalid_selection_clears_previous_file(self):
        self.write_export()
        invalid = self.folder / "not-gear.txt"
        invalid.write_text('{"items": [{"gear": "Weapon"}]}', encoding="utf-8")
        self.controller.chooseFile(QUrl.fromLocalFile(str(invalid)))
        self.assertEqual(self.controller.selection["path"], "")
        self.assertEqual(self.controller.selection["count"], 0)
        self.assertIn("缺少属性", self.controller.selection["error"])

    def test_success_feedback_is_emitted_for_each_valid_selection_only(self):
        selected = []
        self.controller.selectionSucceeded.connect(lambda: selected.append(self.controller.selection["name"]))
        self.write_export()
        self.write_export()
        self.controller.chooseFile(QUrl.fromLocalFile(str(self.folder / "missing.txt")))
        self.assertEqual(selected, [self.path.name, self.path.name])

    def test_removed_file_disables_external_actions(self):
        self.write_export()
        self.path.unlink()
        with patch("app.equipment.QDesktopServices.openUrl") as open_url:
            self.controller.openScore()
            open_url.assert_not_called()
        self.assertEqual(self.controller.selection["path"], "")
        self.assertIn("已无法访问", self.controller.selection["error"])


@unittest.skipUnless(os.name == "nt", "Windows shortcuts require Windows")
class EquipmentShortcutTests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.data = self.root / "data"
        self.documents = self.root / "Documents"
        self.controller = EquipmentController(data_root=self.data)

    def export(self, task):
        path = self.data / "equipment" / task / "gear.txt"
        path.parent.mkdir(parents=True)
        item = {"gear": "Weapon", "main": {}, "substats": []}
        path.write_text(json.dumps({"items": [item]}), encoding="utf-8")
        os.utime(path, (1760000000, 1760000000))
        return path

    def test_existing_and_new_exports_with_the_same_time_keep_distinct_shortcuts(self):
        first = self.export("task-a")
        with patch("app.equipment.documents_folder", return_value=self.documents):
            folder = Path(self.controller.prepareGearFolder().toLocalFile())
            existing = next(folder.glob("gear-*.lnk"))
            second = self.export("task-b")
            self.controller.acceptExport(QUrl.fromLocalFile(str(second)))
            self.assertEqual(Path(self.controller.prepareGearFolder().toLocalFile()), folder)
        links = list(folder.glob("gear-*.lnk"))
        self.assertEqual(len(links), 2)
        self.assertEqual({shortcut_target(link) for link in links}, {first, second})
        self.assertEqual(shortcut_target(existing), first)
        self.controller.chooseFile(QUrl.fromLocalFile(str(existing)))
        self.assertEqual(Path(self.controller.selection["path"]), first)
        self.assertEqual(self.controller.selection["count"], 1)

    def test_default_save_folder_shortcut_is_optional_and_follows_fribbels_settings(self):
        with patch("app.equipment.documents_folder", return_value=self.documents):
            folder = Path(self.controller.prepareGearFolder().toLocalFile())
            self.assertEqual(list(folder.iterdir()), [])
            default = self.documents / "FribbelsOptimizerSaves"
            default.mkdir(parents=True)
            self.controller.prepareGearFolder()
            link = next(folder.glob("*.lnk"))
            self.assertEqual(shortcut_target(link), default)

            custom = self.root / "装备 文件夹"
            custom.mkdir()
            (default / "settings.ini").write_text(json.dumps({"settingDefaultPath": str(custom)}), encoding="utf-8")
            self.controller.prepareGearFolder()
            self.assertEqual(list(folder.glob("*.lnk")), [link])
            result = self.controller.chooseFile(QUrl.fromLocalFile(str(link)))
            self.assertEqual(Path(result.toLocalFile()), custom)
