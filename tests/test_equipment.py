import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from PySide6.QtCore import QUrl

from app.equipment import EquipmentController, SCORE_URL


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

    def test_removed_file_disables_external_actions(self):
        self.write_export()
        self.path.unlink()
        with patch("app.equipment.QDesktopServices.openUrl") as open_url:
            self.controller.openScore()
            open_url.assert_not_called()
        self.assertEqual(self.controller.selection["path"], "")
        self.assertIn("已无法访问", self.controller.selection["error"])
