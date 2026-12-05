"""Deploy verified Fribbels files or invoke the approved Windows installers."""

from base64 import b64encode
import ctypes
import os
from pathlib import Path, PurePosixPath, PureWindowsPath
import stat
import subprocess
from tempfile import TemporaryDirectory
from time import time
from zipfile import ZipFile

from .fribbels_environment import PROGRAM_NAME
from .fribbels_installers import InstallerError
from .process import ProcessCancelled


def managed_fribbels(data_root):
    return data_root / "programs" / "Fribbels" / PROGRAM_NAME


def complete_fribbels(executable):
    root = executable.parent
    return all(path.is_file() for path in (executable, root / "resources/app.asar",
                                          root / "data/jar/backend.jar", root / "data/py/scanner.py"))


def windows_boot_time():
    """Approximate startup time from Windows' boot-relative clock."""
    if os.name != "nt":
        return 0
    uptime = ctypes.windll.kernel32.GetTickCount64
    uptime.restype = ctypes.c_uint64
    return int(time() - uptime() / 1000)


def deploy_fribbels(archive, program, stop_event):
    destination = program.parent
    if destination.exists():
        if complete_fribbels(program):
            return program
        raise InstallerError(f"{destination} 内已有文件。请先移开该文件夹，再重新部署 Fribbels。")

    destination.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(prefix="fribbels-", dir=destination.parent) as scratch, ZipFile(archive) as source:
        staging = Path(scratch) / "program"
        staging.mkdir()
        for member in source.infolist():
            if stop_event.is_set():
                raise ProcessCancelled
            relative = PurePosixPath(member.filename)
            if (not relative.parts or relative.is_absolute() or stat.S_ISLNK(member.external_attr >> 16)
                    or any(part == ".." or "\\" in part or ":" in part or part.endswith((".", " "))
                           or PureWindowsPath(part).is_reserved() for part in relative.parts)):
                raise InstallerError("Fribbels ZIP 包含无法安全解压的路径。")
            target = staging.joinpath(*relative.parts)
            if member.is_dir():
                target.mkdir(parents=True, exist_ok=True)
                continue
            target.parent.mkdir(parents=True, exist_ok=True)
            with source.open(member) as compressed, target.open("xb") as unpacked:
                for block in iter(lambda: compressed.read(1024 * 1024), b""):
                    if stop_event.is_set():
                        raise ProcessCancelled
                    unpacked.write(block)
        if not complete_fribbels(staging / program.name):
            raise InstallerError("Fribbels ZIP 缺少程序、配装后端或扫描脚本。")
        if stop_event.is_set():
            raise ProcessCancelled
        staging.rename(destination)
    return program


def _windows_system_directory():
    return Path(os.environ.get("SystemRoot", r"C:\Windows")) / "System32"


def install_runtime(name, installer):
    if name == "Java":
        msiexec = _windows_system_directory() / "msiexec.exe"
        folder = Path(os.environ.get("ProgramFiles", r"C:\Program Files")) / "Eclipse Adoptium" / "jre-11.0.32.1-hotspot"
        command = [str(msiexec), "/i", str(installer), "/passive", "/norestart",
                   "ADDLOCAL=FeatureMain,FeatureEnvironment", f"INSTALLDIR={folder}"]
    elif name == "Python":
        command = [str(installer), "/passive", "/norestart", "InstallAllUsers=0", "InstallLauncherAllUsers=0",
                   "PrependPath=1", "Include_test=0"]
    else:
        raise ValueError(name)
    return _wait_for_installer(name, command)


def install_interactively(name, installer):
    if installer.suffix.casefold() == ".msi":
        command = [str(_windows_system_directory() / "msiexec.exe"), "/i", str(installer), "/norestart"]
        return _wait_for_installer(name, command)

    # Use ShellExecute through Start-Process so installer elevation works. Npcap's
    # GUI is backgrounded and its docs require waiting via Start-Process -Wait.
    script = '$ErrorActionPreference = "Stop"\n'
    script += '$installer = Start-Process -FilePath $env:E7_FRIBBELS_INSTALLER -WindowStyle Normal -PassThru'
    script += ' -Wait\n' if name == "Npcap" else '\n$installer.WaitForExit()\n'
    script += '$code = $installer.ExitCode\nif ($null -eq $code) { exit 1603 }\nexit $code'
    powershell = _windows_system_directory() / "WindowsPowerShell/v1.0/powershell.exe"
    command = [str(powershell), "-NoProfile", "-NonInteractive", "-EncodedCommand",
               b64encode(script.encode("utf-16-le")).decode("ascii")]
    return _wait_for_installer(name, command, env={**os.environ, "E7_FRIBBELS_INSTALLER": str(installer)},
                               creationflags=subprocess.CREATE_NO_WINDOW)


def _wait_for_installer(name, command, **options):
    # Terminating an active system installer could leave an incomplete installation.
    try:
        process = subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                   stderr=subprocess.DEVNULL, **options)
        code = process.wait(timeout=900)
    except OSError as error:
        raise InstallerError(f"无法启动 {name} 安装器，请保留安装包并重试。") from error
    except subprocess.TimeoutExpired as error:
        raise InstallerError(f"{name} 安装器仍在运行。请在安装完成后重新检查环境。") from error
    if code in (0, 1641, 3010):
        return code in (1641, 3010)
    raise InstallerError(f"{name} 安装未完成（退出码 {code}）。已保留安装包，可重新打开。")
