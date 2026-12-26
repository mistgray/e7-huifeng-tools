"""Build a fresh Windows x64 bundle and check the ZIP before publishing it."""
import hashlib
import os
from pathlib import Path
import platform
import subprocess
import sys
from tempfile import mkdtemp
from zipfile import ZipFile, ZIP_DEFLATED

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from app import __version__

NAME = "e7灰风工具箱"
OUTPUT = ROOT / "builds"


def main():
    if sys.platform != "win32" or platform.machine().lower() != "amd64" or sys.maxsize <= 2**32:
        raise SystemExit("Requires Windows x64 and 64-bit Python")
    OUTPUT.mkdir(exist_ok=True)
    target = OUTPUT / f"e7-huifeng-tools-{__version__}-windows-x64.zip"
    if target.exists():
        raise SystemExit(f"Already exists: {target}")
    work = Path(mkdtemp(prefix="candidate-", dir=OUTPUT))
    version = work / "version.txt"
    numbers = tuple(map(int, __version__.split(".")))
    numbers += (0,) * (4 - len(numbers))
    version.write_text(f"""VSVersionInfo(
        ffi=FixedFileInfo(filevers={numbers}, prodvers={numbers}, mask=63, flags=0,
                          OS=262148, fileType=1, subtype=0, date=(0,0)),
        kids=[StringFileInfo([StringTable('080404B0', [
          StringStruct('FileDescription','{NAME}'), StringStruct('ProductName','{NAME}'),
          StringStruct('FileVersion','{__version__}'), StringStruct('ProductVersion','{__version__}')
        ])]), VarFileInfo([VarStruct('Translation',[2052,1200])])])""", encoding="utf-8")
    args = [sys.executable, "-m", "PyInstaller", "--windowed", "--onedir", "--noupx",
            "--name", NAME, "--paths", str(ROOT), "--icon", str(ROOT / "app/assets/merurin.ico"),
            "--version-file", str(version), "--specpath", str(work),
            "--workpath", str(work / "work"), "--distpath", str(work / "dist")]
    for item in ("app/qml", "app/assets", "bot/templates", "bot/fribbels_accessibility.cs",
                 "bot/fribbels_uia.ps1", "bot/LICENSE", "bot/NOTICE.md", "point_2026.lua"):
        path = ROOT / item
        dest = path if path.is_dir() else path.parent
        args.extend(["--add-data", f"{path};{dest.relative_to(ROOT)}"])
    subprocess.run([*args, str(ROOT / "tools/portable_entry.py")], cwd=ROOT, check=True)
    pack_and_check(work / "dist" / NAME, work, target)


def pack_and_check(folder, work, target):
    archive = work / target.name
    with ZipFile(archive, "x", ZIP_DEFLATED, compresslevel=5) as bundle:
        bundle.write(ROOT / "tools/portable-notes.txt", f"{NAME}/运行说明.txt")
        for path in sorted(folder.rglob("*")):
            if path.is_symlink():
                raise ValueError(f"Unexpected symlink: {path}")
            if path.is_file():
                relative = path.relative_to(folder)
                if relative.parts[0] != "_internal" and relative.as_posix() != f"{NAME}.exe":
                    raise ValueError(f"Unexpected file: {relative}")
                bundle.write(path, path.relative_to(folder.parent))
    with ZipFile(archive) as bundle:
        bundle.extractall(work / "check")
    extracted = work / "check" / NAME
    internal = extracted / "_internal"
    for resource in ("point_2026.lua", "bot/fribbels_accessibility.cs", "bot/fribbels_uia.ps1",
                     "bot/templates/maintenance_title.png", "bot/templates/fast/sky_digits.npz",
                     "app/assets/score-ocr/LICENSE", "app/assets/score-ocr/MODEL_LICENSES.md",
                     "PySide6/QtWebEngineProcess.exe"):
        if not (internal / resource).is_file():
            raise FileNotFoundError(resource)
    subprocess.run([str(extracted / f"{NAME}.exe"), "--check-bundle"], cwd=extracted,
                   env=dict(os.environ, QT_QPA_PLATFORM="offscreen", QSG_RHI_BACKEND="software"),
                   timeout=60, check=True)
    archive.rename(target)
    print(target, hashlib.sha256(target.read_bytes()).hexdigest())


if __name__ == "__main__":
    main()
