"""Acquire pinned Windows installers for the optional Fribbels setup."""

from dataclasses import dataclass
import hashlib
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory

from .process import ProcessCancelled, run_captured


@dataclass(frozen=True)
class Installer:
    filename: str
    size: int
    sha256: str
    sources: tuple
    hint: str


@dataclass(frozen=True)
class PreparedInstaller:
    path: Path
    downloaded: bool


_FRIBBELS_RELEASE = "https://github.com/fribbels/Fribbels-Epic-7-Optimizer/releases/download/v1.10.0"
_FRIBBELS_FILE = "FribbelsE7Optimizer-Setup-1.10.0.zip"
_FRIBBELS_URL = f"{_FRIBBELS_RELEASE}/{_FRIBBELS_FILE}"
_JAVA_FILE = "OpenJDK11U-jre_x64_windows_hotspot_11.0.32.1_1.msi"
_JAVA_TAG = "jdk-11.0.32.1%2B1"
_PYTHON_FILE = "python-3.12.10-amd64.exe"
_PYTHON_PATH = f"3.12.10/{_PYTHON_FILE}"

INSTALLERS = {
    "Fribbels": Installer(
        _FRIBBELS_FILE, 217533462, "406f6d9255ae384896fbde776a4ff04f65ba26206fdb3b63c54bb7801c3df137",
        (("GHFast 加速", f"https://ghfast.top/{_FRIBBELS_URL}"), ("GitHub 官方", _FRIBBELS_URL)),
        "自动部署到工具箱的 data/programs/Fribbels 文件夹，完成后会自动填入程序位置。",
    ),
    "Java": Installer(
        _JAVA_FILE, 31543296, "2ee24ab2946b0454463bb38f5d9b2d7e4d2620af7f4fb46df6f313f32635ccdd",
        (("阿里云镜像", f"https://mirrors.aliyun.com/eclipse/temurin-compliance/temurin/11/{_JAVA_TAG}/{_JAVA_FILE}"),
         ("Adoptium 官方", f"https://github.com/adoptium/temurin11-binaries/releases/download/{_JAVA_TAG}/{_JAVA_FILE}")),
        "保留安装器默认的 PATH 选项。首次安装完成后，重启 Windows 再检查。",
    ),
    "Python": Installer(
        _PYTHON_FILE, 26964224, "67b5635e80ea51072b87941312d00ec8927c4db9ba18938f7ad2d27b328b95fb",
        (("华为云镜像", f"https://repo.huaweicloud.com/python/{_PYTHON_PATH}"),
         ("Python 官网", f"https://www.python.org/ftp/python/{_PYTHON_PATH}")),
        "安装时勾选 Add python.exe to PATH。首次安装完成后，重启 Windows 再检查。",
    ),
    "Npcap": Installer(
        "npcap-1.90.exe", 1325256, "682b57e1c05ef375931975c9d6ded40888f4bfdf9f4b11571e654f962f1199b6",
        (("Npcap 官网", "https://npcap.com/dist/npcap-1.90.exe"),),
        "按 Fribbels 的安装说明勾选 Support raw 802.11 traffic 选项。首次安装完成后，重启 Windows 再检查。",
    ),
}

MANUAL_FRIBBELS = Installer(
    "FribbelsE7Optimizer-Setup-1.10.0.exe", 180671830,
    "f5cb1d889c6e9d9eacb593153134141bd9264bff8e0db89c5dd0df9127fa0015", (),
    "请记住安装位置。完成安装后重新检查环境，必要时从该位置手动选择 FribbelsE7Optimizer.exe。",
)


class InstallerError(RuntimeError):
    pass


def _check_cancelled(stop_event):
    if stop_event.is_set():
        raise ProcessCancelled


def installer_matches(path, package, stop_event):
    _check_cancelled(stop_event)
    if not path.is_file() or path.stat().st_size != package.size:
        return False
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            _check_cancelled(stop_event)
            digest.update(block)
    return digest.hexdigest() == package.sha256


def inspect_cached_installers(cache, stop_event):
    available = {}
    for name, package in INSTALLERS.items():
        candidates = (package, MANUAL_FRIBBELS) if name == "Fribbels" else (package,)
        for candidate in candidates:
            try:
                if installer_matches(cache / candidate.filename, candidate, stop_event):
                    available[name] = candidate.filename
                    break
            except OSError:
                continue
    return available


def _download(curl, url, path, package, stop_event, progress):
    command = [
        curl, "--disable", "--noproxy", "*", "--location", "--max-redirs", "8",
        "--proto", "=https", "--proto-redir", "=https", "--fail", "--silent", "--show-error",
        "--connect-timeout", "15", "--max-time", "360", "--max-filesize", str(package.size),
    ]
    if len(package.sources) > 1:
        command.extend(("--speed-limit", "16384", "--speed-time", "30"))
    command.extend(("--output", str(path), "--write-out", "%{http_code}", "--url", url))

    def update():
        try:
            size = path.stat().st_size
        except FileNotFoundError:
            return
        if size > package.size:
            raise InstallerError("文件大小不符")
        progress(size)

    result = run_captured(command, timeout=365, stop_event=stop_event, on_poll=update,
                          creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0), stderr=subprocess.DEVNULL)
    if result.returncode:
        http = result.stdout.decode("ascii", errors="replace").strip()
        reason = {22: f"HTTP {http}", 28: "连接超时或下载持续过慢", 63: "文件大小不符"}.get(result.returncode)
        raise InstallerError(reason or f"下载连接失败（curl {result.returncode}）")


def prepare_installer(package, cache, stop_event, progress, *, local_file=None):
    """Publish only a complete, verified file in the persistent installer cache."""
    _check_cancelled(stop_event)
    cache.mkdir(parents=True, exist_ok=True)
    final = cache / package.filename
    if local_file is None and final.is_file():
        progress("正在校验缓存", 0)
        if installer_matches(final, package, stop_event):
            return PreparedInstaller(final, downloaded=False)

    with TemporaryDirectory(prefix="download-", dir=cache) as directory:
        partial = Path(directory) / "installer.part"
        if local_file is not None:
            progress("正在校验本地安装包", 0)
            if not local_file.is_file():
                raise InstallerError("所选安装包已无法访问，请重新选择。")
            if local_file.stat().st_size != package.size:
                raise InstallerError(f"本地安装包大小不符，请选择 {package.filename}。")
            with local_file.open("rb") as source, partial.open("wb") as target:
                for block in iter(lambda: source.read(1024 * 1024), b""):
                    _check_cancelled(stop_event)
                    target.write(block)
            if not installer_matches(partial, package, stop_event):
                raise InstallerError("本地安装包 SHA-256 校验失败。")
            _check_cancelled(stop_event)
            return PreparedInstaller(partial.replace(final), downloaded=False)

        curl = shutil.which("curl.exe")
        if not curl:
            raise InstallerError("系统找不到 curl.exe，可以选择同版本的本地安装包。")
        errors = []
        for source, url in package.sources:
            _check_cancelled(stop_event)
            prefix = f"{errors[-1]}，切换到" if errors else "正在从"
            status = f"{prefix} {source} 下载"
            progress(status, 0)
            try:
                _download(curl, url, partial, package, stop_event, lambda size: progress(status, size))
                progress("正在校验下载文件", package.size)
                if not installer_matches(partial, package, stop_event):
                    raise InstallerError("文件大小或 SHA-256 校验失败")
            except (InstallerError, subprocess.TimeoutExpired) as error:
                reason = str(error) if isinstance(error, InstallerError) else "下载超时"
                errors.append(f"{source}：{reason}")
                partial.unlink(missing_ok=True)
                continue
            _check_cancelled(stop_event)
            return PreparedInstaller(partial.replace(final), downloaded=True)
        raise InstallerError("；".join(errors) + "。可重试或选择同版本的本地安装包。")
