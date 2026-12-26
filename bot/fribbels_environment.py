"""Read local Fribbels prerequisites without starting a scan."""

import ctypes
from ctypes import wintypes
from itertools import chain
import os
from pathlib import Path
import re
import shutil
import subprocess

from .process import ProcessCancelled, run_captured


COMPONENTS = ("Fribbels", "Java", "Python", "Npcap")
PROGRAM_NAME = "FribbelsE7Optimizer.exe"


def fribbels_program(path):
    try:
        file = Path(path)
        name = "".join(part for part in file.stem.casefold() if part.isalnum())
        return file.is_absolute() and file.suffix.casefold() == ".exe" and name == "fribbelse7optimizer" and file.is_file()
    except (OSError, TypeError, ValueError):
        return False


def _registered_programs():
    import winreg

    uninstall = r"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall"
    for hive in (winreg.HKEY_CURRENT_USER, winreg.HKEY_LOCAL_MACHINE):
        for view in (winreg.KEY_WOW64_64KEY, winreg.KEY_WOW64_32KEY):
            try:
                with winreg.OpenKey(hive, uninstall, 0, winreg.KEY_READ | view) as parent:
                    for index in range(winreg.QueryInfoKey(parent)[0]):
                        try:
                            with winreg.OpenKey(parent, winreg.EnumKey(parent, index)) as entry:
                                name = str(winreg.QueryValueEx(entry, "DisplayName")[0])
                                if re.sub(r"[^a-z0-9]", "", name.casefold()).startswith("fribbelse7optimizer"):
                                    for field in ("InstallLocation", "DisplayIcon", "UninstallString"):
                                        try:
                                            value = os.path.expandvars(str(winreg.QueryValueEx(entry, field)[0])).strip()
                                        except OSError:
                                            continue
                                        if field == "InstallLocation" and value:
                                            yield Path(value.strip('"')) / PROGRAM_NAME
                                        elif field != "InstallLocation":
                                            match = re.match(r'^"?([A-Za-z]:[\\/][^"\r\n]+?\.exe)(?=[",\s]|$)', value, re.I)
                                            if match:
                                                yield Path(match[1]).parent / PROGRAM_NAME
                        except OSError:
                            continue
            except OSError:
                continue


def _common_programs():
    if os.environ.get("LOCALAPPDATA"):
        yield Path(os.environ["LOCALAPPDATA"]) / "Programs" / "FribbelsE7Optimizer" / PROGRAM_NAME
    for variable in ("ProgramFiles", "ProgramFiles(x86)"):
        if os.environ.get(variable):
            yield Path(os.environ[variable]) / "FribbelsE7Optimizer" / PROGRAM_NAME


def _item(name, state, status, detail, *, needs_download=False):
    return {"name": name, "state": state, "status": status, "detail": detail, "needsDownload": needs_download}


def _check_fribbels(executable):
    if not executable:
        incomplete = None
        for file in chain(_registered_programs(), _common_programs()):
            if fribbels_program(file):
                item, checked = _check_fribbels(str(file))
                if checked:
                    return item, checked
                incomplete = item
        if incomplete:
            return incomplete, ""
    checked = executable
    if not fribbels_program(checked):
        return _item("Fribbels", "warning", "未找到", "请选择已安装的 FribbelsE7Optimizer.exe。",
                     needs_download=True), ""
    data = Path(checked).parent / "data"
    if not all(part.is_file() for part in (data / "jar" / "backend.jar", data / "py" / "scanner.py")):
        return _item("Fribbels", "warning", "文件不完整", "缺少配装后端或自动扫描脚本，请检查安装目录。",
                     needs_download=True), ""
    return _item("Fribbels", "ready", "已找到", "已找到程序、配装后端和自动扫描脚本。"), checked


def _version_output(executable, arguments, stop_event):
    result = run_captured(
        [executable, *arguments], timeout=4, stop_event=stop_event, stdin=subprocess.DEVNULL,
        stderr=subprocess.STDOUT, creationflags=subprocess.CREATE_NO_WINDOW,
    )
    return result.returncode, result.stdout.decode("utf-8", errors="replace")


def _check_java(stop_event):
    executable = shutil.which("java.exe")
    if not executable:
        return _item("Java", "warning", "未找到", "安装 64 位 Java 8 或以上版本，并确保 Windows 能找到 java。",
                     needs_download=True)
    try:
        code, output = _version_output(executable, ("-XshowSettings:properties", "-version"), stop_event)
    except (OSError, subprocess.TimeoutExpired):
        return _item("Java", "warning", "未能运行", "Java 未能在检查时限内返回，请核对安装和路径。")
    version = re.search(r"(?m)^\s*java\.version\s*=\s*(\S+)", output)
    major = re.match(r"(?:1\.)?(\d+)", version[1]) if version else None
    if code != 0 or not major:
        return _item("Java", "warning", "无法确认", "java 未返回可识别的版本，请检查 Java 安装。")
    if int(major[1]) < 8 or not re.search(r"(?m)^\s*sun\.arch\.data\.model\s*=\s*64\s*$", output):
        return _item("Java", "warning", "版本不符合", f"检测到 Java {version[1]}，需要 64 位 Java 8 或以上版本。",
                     needs_download=True)
    return _item("Java", "ready", "可调用", f"Java {version[1]} · 64 位")


def _check_python(stop_event):
    probe = "import struct, sys; print('FRIBBELS_PY', *(tuple(sys.version_info[:3]) + (struct.calcsize('P') * 8,)))"
    found = False
    # Fribbels checks these commands in this order on Windows.
    for name in ("py", "python", "python3"):
        executable = shutil.which(f"{name}.exe")
        if not executable or Path(executable).parent.name.casefold() == "windowsapps":
            continue
        found = True
        try:
            code, output = _version_output(executable, ("-I", "-S", "-c", probe), stop_event)
        except subprocess.TimeoutExpired:
            return _item("Python", "warning", "检查超时", f"{name} 未及时响应，请检查 Python 启动器。")
        except OSError:
            continue
        match = re.search(r"(?m)^FRIBBELS_PY (\d+) (\d+) (\d+) (\d+)\s*$", output)
        if code != 0 or not match:
            continue
        major, minor, patch, bits = map(int, match.groups())
        release = f"{major}.{minor}.{patch}"
        if major != 3 or minor < 4 or bits != 64:
            return _item("Python", "warning", "版本不符合", f"{name} 指向 Python {release}（{bits} 位），需要 64 位 Python 3.4 或以上版本。",
                         needs_download=True)
        return _item("Python", "ready", "可调用", f"{name} → Python {release} · 64 位")
    return _item("Python", "warning", "无法调用" if found else "未找到",
                 "请安装 64 位 Python 3，并启用 Windows 命令行调用。", needs_download=not found)


def _npcap_driver_state():
    # Service status numbers are independent of Windows display language.
    api = ctypes.WinDLL("advapi32", use_last_error=True)
    api.OpenSCManagerW.argtypes = (wintypes.LPCWSTR, wintypes.LPCWSTR, wintypes.DWORD)
    api.OpenSCManagerW.restype = wintypes.HANDLE
    api.OpenServiceW.argtypes = (wintypes.HANDLE, wintypes.LPCWSTR, wintypes.DWORD)
    api.OpenServiceW.restype = wintypes.HANDLE
    api.CloseServiceHandle.argtypes = (wintypes.HANDLE,)
    api.QueryServiceStatus.argtypes = (wintypes.HANDLE, ctypes.POINTER(wintypes.DWORD))
    manager = api.OpenSCManagerW(None, None, 0x0001)  # SC_MANAGER_CONNECT
    if not manager:
        return None
    try:
        driver = api.OpenServiceW(manager, "npcap", 0x0004)  # SERVICE_QUERY_STATUS
        if not driver:
            return 0 if ctypes.get_last_error() == 1060 else None  # ERROR_SERVICE_DOES_NOT_EXIST
        try:
            status = (wintypes.DWORD * 7)()
            return status[1] if api.QueryServiceStatus(driver, status) else None
        finally:
            api.CloseServiceHandle(driver)
    finally:
        api.CloseServiceHandle(manager)


def _npcap_version(dll):
    from _ctypes import FreeLibrary

    library = ctypes.CDLL(str(dll))
    try:
        library.pcap_lib_version.restype = ctypes.c_char_p
        return library.pcap_lib_version().decode("ascii", errors="replace").split(",", 1)[0]
    finally:
        # Release the DLL before the user can install or update Npcap.
        FreeLibrary(library._handle)


def _check_npcap():
    dll = Path(os.environ.get("SystemRoot", r"C:\Windows")) / "System32" / "Npcap" / "wpcap.dll"
    state = _npcap_driver_state()
    if state == 0 and not dll.is_file():
        return _item("Npcap", "warning", "未安装", "自动获取装备需要 Npcap。首次安装后请重启 Windows。",
                     needs_download=True)
    try:
        version = _npcap_version(dll)
    except (AttributeError, OSError):
        return _item("Npcap", "warning", "无法载入", "Npcap 组件无法载入。如果刚安装，请重启 Windows 再检查。")
    if state == 4:  # SERVICE_RUNNING
        return _item("Npcap", "ready", "驱动运行中", version)
    if state is None:
        return _item("Npcap", "warning", "驱动状态未知", f"已载入 {version}，当前无法读取驱动状态。")
    return _item("Npcap", "warning", "驱动未运行", f"已载入 {version}。如果刚安装，请重启 Windows 再检查。")


def inspect_environment(executable, stop_event):
    if os.name != "nt":
        return {"items": [_item(name, "warning", "需要 Windows", "请在 Windows 上运行环境检查。") for name in COMPONENTS]}
    if stop_event.is_set():
        raise ProcessCancelled
    fribbels, checked = _check_fribbels(executable)
    java = _check_java(stop_event)
    python = _check_python(stop_event)
    if stop_event.is_set():
        raise ProcessCancelled
    return {"items": [fribbels, java, python, _check_npcap()], "checkedExecutable": checked}
