from pathlib import Path
from tempfile import TemporaryDirectory
from threading import Event
import unittest
from unittest.mock import patch

from bot import fribbels_environment as environment


class FribbelsEnvironmentTests(unittest.TestCase):
    def test_detects_complete_installation_and_reports_incomplete_selection(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            program = root / environment.PROGRAM_NAME
            program.touch()
            item, checked = environment._check_fribbels(str(program))
            self.assertEqual((item["status"], checked), ("文件不完整", ""))

            for relative in ("data/jar/backend.jar", "data/py/scanner.py"):
                file = root / relative
                file.parent.mkdir(parents=True, exist_ok=True)
                file.touch()
            partial = root / "incomplete" / environment.PROGRAM_NAME
            partial.parent.mkdir()
            partial.touch()
            with patch.object(environment, "_registered_programs", return_value=iter([partial, program])):
                item, checked = environment._check_fribbels("")
            self.assertEqual((item["state"], checked), ("ready", str(program)))

    def test_missing_dependencies_and_wrong_java_bitness_are_distinct(self):
        stop = Event()
        with patch.object(environment.shutil, "which", return_value=None):
            self.assertEqual(environment._check_java(stop)["status"], "未找到")
            self.assertEqual(environment._check_python(stop)["status"], "未找到")

        with patch.object(environment.shutil, "which", return_value="java.exe"), patch.object(
            environment, "_version_output", return_value=(0, "java.version = 1.8.0_402\nsun.arch.data.model = 32\n"),
        ):
            self.assertEqual(environment._check_java(stop)["status"], "版本不符合")

    def test_python_uses_the_first_usable_launcher_and_skips_store_alias(self):
        alias = str(Path("WindowsApps") / "python.exe")
        with patch.object(environment.shutil, "which", side_effect=["py.exe", alias, "python3.exe"]), patch.object(
            environment, "_version_output", side_effect=[(1, "launcher error"), (0, "FRIBBELS_PY 3 9 2 64\n")],
        ) as probe:
            item = environment._check_python(Event())
        self.assertEqual([call.args[0] for call in probe.call_args_list], ["py.exe", "python3.exe"])
        self.assertEqual(item["detail"], "python3 → Python 3.9.2 · 64 位")

    def test_npcap_library_with_stopped_driver_does_not_pass(self):
        with patch.object(environment, "_npcap_version", return_value="Npcap version 1.90"), patch.object(
            environment, "_npcap_driver_state", side_effect=[1, 4],
        ):
            self.assertEqual(environment._check_npcap()["status"], "驱动未运行")
            self.assertEqual(environment._check_npcap()["state"], "ready")


if __name__ == "__main__":
    unittest.main()
