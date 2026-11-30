@echo off
setlocal
cd /d "%~dp0" || exit /b 1
if not exist ".venv\Scripts\pythonw.exe" (
    echo The Python environment is missing. See README.md for setup instructions.
    pause
    exit /b 1
)
start "" ".venv\Scripts\pythonw.exe" -B -m app
if errorlevel 1 pause
