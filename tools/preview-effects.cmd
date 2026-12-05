@echo off
setlocal
if not exist "%~dp0..\.venv\Scripts\pythonw.exe" (
    echo The toolbox Python environment is missing. Set it up before opening the preview.
    pause
    exit /b 1
)
start "" "%~dp0..\.venv\Scripts\pythonw.exe" -B "%~dp0effects_preview.py" %*
