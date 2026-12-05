import hashlib
from base64 import b64decode
from pathlib import Path
from tempfile import TemporaryDirectory
from threading import Event
import unittest
from unittest.mock import Mock, patch
from zipfile import ZipFile

from app.fribbels_setup import FribbelsInstallers, InstallerWorker
from bot import fribbels_installers as installers
from bot.fribbels_deploy import deploy_fribbels, install_interactively, install_runtime, managed_fribbels
from bot.process import ProcessCancelled


class InstallerDownloadTests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.directory = Path(directory.name)
        self.cache = self.directory / "cache"
        self.payload = b"verified installer"
        self.package = installers.Installer(
            "installer.exe", len(self.payload), hashlib.sha256(self.payload).hexdigest(),
            (("mirror", "https://example.com/mirror"), ("official", "https://example.com/official")), "",
        )
        self.stop = Event()
        self.progress = []

    def prepare(self, **kwargs):
        return installers.prepare_installer(
            self.package, self.cache, self.stop, lambda *update: self.progress.append(update), **kwargs,
        )

    def test_rejects_same_size_wrong_hash_and_falls_back_to_official(self):
        def transfer(curl, url, partial, package, stop, report):
            partial.write_bytes(b"x" * package.size if url.endswith("mirror") else self.payload)
            report(package.size)

        with patch.object(installers.shutil, "which", return_value="curl.exe"), patch.object(
            installers, "_download", side_effect=transfer,
        ) as download:
            downloaded = self.prepare()
            cached = self.prepare()
            self.assertEqual(cached.path, downloaded.path)
        path = downloaded.path
        self.assertTrue(downloaded.downloaded)
        self.assertFalse(cached.downloaded)
        self.assertEqual(path.read_bytes(), self.payload)
        self.assertEqual([call.args[1] for call in download.call_args_list],
                         [url for _, url in self.package.sources])
        self.assertEqual(list(self.cache.iterdir()), [path])

    def test_local_package_has_to_match_even_with_a_valid_cached_copy(self):
        local = self.directory / "offline.exe"
        local.write_bytes(self.payload)
        with patch.object(installers, "_download") as download:
            imported = self.prepare(local_file=local)
            local.write_bytes(b"x" * self.package.size)
            with self.assertRaisesRegex(installers.InstallerError, "SHA-256"):
                self.prepare(local_file=local)
        download.assert_not_called()
        self.assertFalse(imported.downloaded)
        self.assertEqual(imported.path.read_bytes(), self.payload)

    def test_cache_scan_accepts_only_matching_content(self):
        self.cache.mkdir()
        cached = self.cache / self.package.filename
        with patch.object(installers, "INSTALLERS", {"Npcap": self.package}):
            cached.write_bytes(self.payload)
            self.assertEqual(installers.inspect_cached_installers(self.cache, self.stop), {"Npcap": self.package.filename})
            cached.write_bytes(b"x" * self.package.size)
            self.assertEqual(installers.inspect_cached_installers(self.cache, self.stop), {})

    def test_cancelled_partial_is_removed_without_fallback(self):
        def transfer(curl, url, partial, package, stop, report):
            partial.write_bytes(b"partial")
            stop.set()
            raise ProcessCancelled

        with patch.object(installers.shutil, "which", return_value="curl.exe"), patch.object(
            installers, "_download", side_effect=transfer,
        ) as download, self.assertRaises(ProcessCancelled):
            self.prepare()
        download.assert_called_once()
        self.assertEqual(list(self.cache.iterdir()), [])

    def test_successful_runtime_install_removes_only_the_cached_copy(self):
        local = self.directory / self.package.filename
        local.write_bytes(self.payload)
        worker = InstallerWorker("Python", self.cache, package=self.package, local_file=local, install_after=True)
        with patch("app.fribbels_setup.install_runtime", return_value=False):
            worker.run()
        self.assertTrue(worker.cache_cleaned)
        self.assertFalse(worker.path.exists())
        self.assertEqual(local.read_bytes(), self.payload)

    def test_manual_npcap_install_keeps_cache_until_success_and_reports_restart(self):
        self.cache.mkdir()
        path = self.cache / self.package.filename
        path.write_bytes(self.payload)
        worker = InstallerWorker("Npcap", self.cache, package=self.package, open_after=True)

        def run_installer(name, installer):
            self.assertEqual(name, "Npcap")
            self.assertEqual(installer.read_bytes(), self.payload)
            return True

        queue = FribbelsInstallers(self.cache)
        events = []
        queue.installed.connect(lambda *args: events.append(args))
        with patch("app.fribbels_setup.install_interactively", side_effect=run_installer):
            worker.run()
        queue._worker = worker
        queue._finish()
        queue.apply_cache_check({})
        self.assertFalse(path.exists())
        self.assertEqual(events, [("Npcap", "", True)])
        self.assertEqual(queue.state["components"]["Npcap"]["phase"], "installed")
        self.assertIn("重启", queue.state["components"]["Npcap"]["status"])

    def test_cancelled_or_failed_install_keeps_a_valid_installer_for_retry(self):
        self.cache.mkdir()
        path = self.cache / self.package.filename
        path.write_bytes(self.payload)
        for error in (ProcessCancelled(), installers.InstallerError("安装未完成")):
            with self.subTest(error=error):
                worker = InstallerWorker("Npcap", self.cache, package=self.package, open_after=True)
                with patch("app.fribbels_setup.install_interactively", side_effect=error):
                    worker.run()
                self.assertFalse(worker.cache_cleaned)
                self.assertEqual(path.read_bytes(), self.payload)


class InstallerBatchTests(unittest.TestCase):
    def test_cached_component_is_openable_and_skipped_by_batch(self):
        queue = FribbelsInstallers(Path("installers"))
        queue.apply_cache_check({"Npcap": installers.INSTALLERS["Npcap"].filename})
        self.assertEqual(queue.state["components"]["Npcap"]["status"], "本地已有可用安装包")
        with patch("app.fribbels_setup.InstallerWorker") as worker:
            queue.download_many(["Npcap"])
            worker.assert_not_called()
            queue.openInstaller("Npcap")
            self.assertEqual(worker.call_args.args[0], "Npcap")
            self.assertTrue(worker.call_args.kwargs["open_after"])

    def test_failure_continues_to_next_component_and_finishes_with_counts(self):
        queue = FribbelsInstallers(Path("installers"))
        failed = Mock(name="javaWorker", stop_event=Event(), error="下载失败", path=None,
                      install_after=True, package=installers.INSTALLERS["Java"])
        failed.name = "Java"
        ready = Mock(name="npcapWorker", stop_event=Event(), error="", path=Path("npcap.exe"), open_after=False,
                     install_after=False, package=installers.INSTALLERS["Npcap"], downloaded=True)
        ready.name = "Npcap"
        with patch("app.fribbels_setup.InstallerWorker", side_effect=[failed, ready]) as worker:
            queue.download_many(["Java", "Java", "Npcap"])
            queue._finish()
            self.assertEqual(queue.state["active"], "Npcap")
            queue._finish()
        self.assertEqual([call.args[0] for call in worker.call_args_list], ["Java", "Npcap"])
        self.assertEqual([call.kwargs["install_after"] for call in worker.call_args_list], [True, False])
        self.assertEqual(queue.state["batch"], {"phase": "done", "total": 2, "ready": 1, "failed": 1})
        queue.apply_cache_check({"Npcap": installers.INSTALLERS["Npcap"].filename})
        self.assertEqual(queue.state["components"]["Npcap"]["status"], "安装包下载完成")

    def test_cancel_keeps_prepared_items_and_does_not_start_remaining_queue(self):
        queue = FribbelsInstallers(Path("installers"))
        ready = Mock(stop_event=Event(), error="", path=Path("java.msi"), open_after=False, install_after=False,
                     package=installers.INSTALLERS["Java"], downloaded=False)
        ready.name = "Java"
        stop = Event()
        active = Mock(stop_event=stop, error="", path=None, executable=None)
        active.name = "Python"
        def stop_active():
            stop.set()
            return True
        active.request_stop.side_effect = stop_active
        with patch("app.fribbels_setup.InstallerWorker", side_effect=[ready, active]) as worker:
            queue.download_many(["Java", "Python", "Npcap"])
            queue._finish()
            queue.cancel()
            queue._finish()
        self.assertEqual(worker.call_count, 2)
        self.assertEqual(queue.state["components"]["Java"]["phase"], "ready")
        self.assertEqual(queue.state["batch"], {"phase": "cancelled", "total": 3, "ready": 1, "failed": 0})

    def test_cached_runtime_is_installed_and_reported_before_next_item(self):
        queue = FribbelsInstallers(Path("installers"))
        queue.apply_cache_check({"Java": installers.INSTALLERS["Java"].filename})
        java = Mock(stop_event=Event(), error="", path=Path("java.msi"), open_after=False, install_after=True,
                    executable=None, restart_required=True, package=installers.INSTALLERS["Java"], downloaded=False)
        java.name = "Java"
        npcap = Mock()
        npcap.name = "Npcap"
        events = []
        queue.installed.connect(lambda *args: events.append((args, queue.busy)))
        with patch("app.fribbels_setup.InstallerWorker", side_effect=[java, npcap]) as worker:
            queue.download_many(["Java", "Npcap"])
            queue._finish()
        self.assertEqual(events, [(('Java', '', True), True)])
        self.assertEqual([call.args[0] for call in worker.call_args_list], ["Java", "Npcap"])

    def test_cancel_during_system_install_drops_remaining_items(self):
        queue = FribbelsInstallers(Path("installers"))
        java = Mock(stop_event=Event(), error="", path=Path("java.msi"), open_after=False, install_after=True,
                    executable=None, restart_required=True, package=installers.INSTALLERS["Java"], downloaded=True)
        java.name = "Java"
        java.request_stop.return_value = False
        with patch("app.fribbels_setup.InstallerWorker", return_value=java) as worker:
            queue.download_many(["Java", "Python"])
            queue.cancel()
            queue._finish()
        worker.assert_called_once()
        self.assertEqual(queue.state["batch"], {"phase": "cancelled", "total": 2, "ready": 1, "failed": 0})


class InstallerDeploymentTests(unittest.TestCase):
    def test_download_prepares_and_deploys_fribbels_in_one_worker(self):
        with TemporaryDirectory() as directory:
            data = Path(directory) / "data"
            cache = data / "installers" / "fribbels"
            cache.mkdir(parents=True)
            worker = InstallerWorker("Fribbels", cache, install_after=True)
            archive = cache / installers.INSTALLERS["Fribbels"].filename
            archive.touch()
            program = managed_fribbels(data)
            with patch("app.fribbels_setup.prepare_installer", return_value=installers.PreparedInstaller(archive, True)) as prepare, patch(
                "app.fribbels_setup.deploy_fribbels", return_value=program,
            ) as deploy:
                worker.run()
            prepare.assert_called_once()
            deploy.assert_called_once_with(archive, program, worker.stop_event)
            self.assertEqual(worker.executable, program)
            self.assertTrue(worker.cache_cleaned)
            self.assertFalse(archive.exists())

    def test_deploys_verified_archive_into_managed_location_and_reuses_it(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            archive = root / "fribbels.zip"
            program = managed_fribbels(root)
            with ZipFile(archive, "w") as target:
                for name in (program.name, "resources/app.asar", "data/jar/backend.jar", "data/py/scanner.py"):
                    target.writestr(name, b"fixture")
            self.assertEqual(deploy_fribbels(archive, program, Event()), program)
            self.assertEqual(program.read_bytes(), b"fixture")
            self.assertEqual(deploy_fribbels(archive, program, Event()), program)

    def test_rejects_archive_path_outside_managed_directory(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            archive = root / "fribbels.zip"
            with ZipFile(archive, "w") as target:
                target.writestr("../unexpected.exe", b"fixture")
            with self.assertRaisesRegex(installers.InstallerError, "安全解压"):
                deploy_fribbels(archive, managed_fribbels(root), Event())
            self.assertFalse(managed_fribbels(root).parent.exists())

    def test_runtime_installer_reports_windows_restart_without_restarting(self):
        with patch("bot.fribbels_deploy.subprocess.Popen") as process:
            process.return_value.wait.return_value = 3010
            self.assertTrue(install_runtime("Java", Path("java.msi")))
            self.assertIn("/norestart", process.call_args.args[0])
            process.return_value.wait.return_value = 0
            self.assertFalse(install_runtime("Python", Path("python.exe")))
            self.assertIn("InstallAllUsers=0", process.call_args.args[0])

    def test_npcap_interactive_install_uses_wait_and_distinguishes_cancel_from_restart(self):
        path = Path("E:/项目/工具箱 缓存/npcap.exe")
        with patch("bot.fribbels_deploy.subprocess.Popen") as process:
            process.return_value.wait.return_value = 3010
            self.assertTrue(install_interactively("Npcap", path))
            script = b64decode(process.call_args.args[0][-1]).decode("utf-16-le")
            self.assertIn("-WindowStyle Normal -PassThru -Wait", script)
            self.assertEqual(process.call_args.kwargs["env"]["E7_FRIBBELS_INSTALLER"], str(path))
            process.return_value.wait.return_value = 1
            with self.assertRaisesRegex(installers.InstallerError, "退出码 1"):
                install_interactively("Npcap", path)


if __name__ == "__main__":
    unittest.main()
