$ErrorActionPreference = 'Stop'

$interpreter = Join-Path $PSScriptRoot '.venv\Scripts\pythonw.exe'
if (!(Test-Path -LiteralPath $interpreter -PathType Leaf)) {
    throw 'The Python environment is missing. See README.md for setup instructions.'
}

$shell = New-Object -ComObject WScript.Shell
$shortcutPath = Join-Path $PSScriptRoot 'start-toolbox.lnk'
$shortcut = $shell.CreateShortcut($shortcutPath)
$shortcut.TargetPath = $interpreter
$shortcut.Arguments = '-B -m app'
$shortcut.WorkingDirectory = $PSScriptRoot
$shortcut.IconLocation = (Join-Path $PSScriptRoot 'app\assets\merurin.ico') + ',0'
$shortcut.Description = 'e7 Huifeng Tools'
$shortcut.Save()
