$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)

try {
    Add-Type -AssemblyName Accessibility, System.Drawing, UIAutomationClient, UIAutomationTypes
    Add-Type -Path $env:E7_FRIBBELS_ACCESSIBILITY -ReferencedAssemblies Accessibility,System.Drawing
    $uia = [Windows.Automation.AutomationElement]
    $exe = $env:E7_FRIBBELS_EXE
    $action = $env:E7_FRIBBELS_ACTION
    $previousWindow = $env:E7_FRIBBELS_WINDOW
    $minimizedMessage = 'Fribbels 已最小化。请恢复窗口后重试。'
    $checkingBeforeScan = $action -in @('prepare', 'start')
    $foreground = @{ Attempts = 0; Next = [datetime]::MinValue }

    function Wait-Value([scriptblock]$read, [int]$seconds, $message, [switch]$retryForeground) {
        $timer = [Diagnostics.Stopwatch]::StartNew()
        do {
            $value = & $read
            if ($value) { return $value }
            if ($retryForeground -and $timer.Elapsed.TotalMilliseconds -ge 500 -and
                    $timer.Elapsed.TotalSeconds -lt $seconds) { Show-FribbelsForRecognition }
            Start-Sleep -Milliseconds 280
        } while ($timer.Elapsed.TotalSeconds -lt $seconds)
        if ($message -is [scriptblock]) { $message = & $message }
        throw $message
    }

    function Find-Window {
        $condition = [Windows.Automation.PropertyCondition]::new($uia::NameProperty, 'Fribbels E7 Optimizer')
        $handles = @(
            foreach ($candidate in $uia::RootElement.FindAll([Windows.Automation.TreeScope]::Children, $condition)) {
                $proc = Get-Process -Id $candidate.Current.ProcessId -ErrorAction SilentlyContinue
                if ($proc -and $proc.Path -eq $exe -and $candidate.Current.NativeWindowHandle) {
                    $candidate.Current.NativeWindowHandle
                }
            }
        )
        if ($previousWindow) {
            if ([int]$previousWindow -in $handles) { return [int]$previousWindow }
            return
        }
        if ($handles.Count -eq 1) { return $handles[0] }
        if ($action -eq 'prepare' -and $handles.Count -gt 1) {
            throw '检测到同一安装的多个 Fribbels 窗口，请先处理这些窗口再开始扫描。'
        }
        $visible = @($handles | Where-Object { ![FribbelsControl]::IsIconic([IntPtr]$_) })
        if ($visible.Count -eq 1) { return $visible[0] }
        if ($handles.Count -gt 1) { throw '检测到多个 Fribbels 窗口，请只保留要扫描的窗口。' }
    }

    function Assert-FribbelsVisibleForPreflight {
        if ($checkingBeforeScan -and [FribbelsControl]::IsIconic([IntPtr]$window)) { throw $minimizedMessage }
    }

    function Show-FribbelsForRecognition {
        Assert-FribbelsVisibleForPreflight
        $now = [datetime]::UtcNow
        if ($foreground.Attempts -ge 3 -or $now -lt $foreground.Next -or
                [FribbelsControl]::IsInForeground([IntPtr]$window)) { return }
        $foreground.Attempts += 1
        $foreground.Next = $now.AddMilliseconds(1100)
        [Console]::Out.WriteLine("foreground:$($foreground.Attempts)")
        [FribbelsControl]::BringToForeground([IntPtr]$window, !$checkingBeforeScan)
    }

    function Find-Control([int]$role, [string[]]$names) {
        Assert-FribbelsVisibleForPreflight
        [FribbelsControl]::FindInWindow([IntPtr]$window, $role, $names)
    }

    function Find-ImportControl([int]$role, [string[]]$names) {
        $section = Find-Control 43 $titles
        if ($section) { $section.FindInSection($role, $names) }
    }

    function Find-ScannerProcesses([switch]$refresh) {
        if (!$scannerProbe.Available) { return }
        $now = [datetime]::UtcNow
        if (!$refresh -and $now -lt $scannerProbe.Next) { return $scannerProbe.Matches }
        $scannerProbe.Next = $now.AddMilliseconds(650)
        try {
            $processes = Get-CimInstance Win32_Process -Filter $scannerProcessFilter -OperationTimeoutSec 3 `
                -Property Name,ProcessId,ParentProcessId,ExecutablePath,CommandLine,CreationDate
        } catch {
            $scannerProbe.Available = $false
            return
        }
        $byId = @{}
        foreach ($process in $processes) { $byId[$process.ProcessId] = $process }
        $scannerProbe.Matches = @(
            foreach ($process in $processes) {
                if (!$process.CreationDate -or !$process.CommandLine -or
                    $process.CommandLine.Replace('/', '\') -notmatch $scannerArgument) { continue }
                # Only the launcher directly owned by this Fribbels instance counts.
                # A py.exe -> python.exe pair therefore contributes one process.
                $child = $process
                for ($depth = 0; $depth -lt 8; $depth++) {
                    if (!$child.ParentProcessId) { break }
                    $parent = $byId[$child.ParentProcessId]
                    if (!$parent -or $parent.ExecutablePath -ne $exe -or !$parent.CreationDate -or
                        $parent.CreationDate -gt $child.CreationDate) { break }
                    if ($parent.ProcessId -eq $windowOwner) {
                        $created = $process.CreationDate.ToUniversalTime().Ticks
                        @{ Identity = "$($process.ProcessId):$created"; Created = $created }
                        break
                    }
                    $child = $parent
                }
            }
        )
        return $scannerProbe.Matches
    }

    function Find-OwnScanner {
        if (!$scanRequestedAfter) { return }
        $matches = @(Find-ScannerProcesses | Where-Object {
            $_.Created -ge $scanRequestedAfter -and (!$scanProcess -or $_.Identity -eq $scanProcess)
        })
        if ($matches.Count -eq 1) { return $matches[0] }
    }

    function Get-ImportTimeoutMessage([int]$seconds, [bool]$selected, [switch]$afterClick) {
        if ([FribbelsControl]::IsIconic([IntPtr]$window)) {
            return $minimizedMessage
        }
        if ($selected) {
            return "已读到 Fribbels 的「导入」处于选中状态，但在 $seconds 秒内未读到「自动导入装备」区。"
        }
        $reason = switch ([FribbelsControl]::InspectRendererAccess([IntPtr]$window)) {
            NoRenderer { '未找到承载页面的渲染窗口。这可能是 Fribbels 被最小化或完全遮住导致的。请恢复窗口，并让它露出一部分后重试' }
            NoAccessibility { '已找到渲染窗口，但 Windows 未提供页面控件' }
            EmptyAccessibility { 'Windows 已返回页面的辅助功能入口，但还读不到子控件' }
            default {
                if (Find-Control 18 @()) { '读到了对话框，未读到导入入口' }
                elseif ($afterClick) { '未确认切到「导入」，也未读到「自动导入装备」区' }
                else { '读到了页面控件结构，未匹配到「导入」标签或「自动导入装备」区' }
            }
        }
        $phase = if ($afterClick) { '已请求打开 Fribbels 的「导入」页' } else { '已找到 Fribbels 窗口' }
        return "$phase，等待 $seconds 秒后$reason。"
    }

    function Await-Ocr($operation, $type) {
        $task = $visibleResultProbe.AsTask.MakeGenericMethod($type).Invoke($null, @($operation))
        $task.GetAwaiter().GetResult()
    }

    function Find-VisibleScanResult {
        if ($visibleResultProbe.Unavailable -or [datetime]::UtcNow -lt $visibleResultProbe.Next) { return }
        $visibleResultProbe.Next = [datetime]::UtcNow.AddMilliseconds(850)
        $image = [FribbelsControl]::CaptureScanResult([IntPtr]$window)
        if (!$image) {
            $visibleResultProbe.Detail = if ([FribbelsControl]::IsScanResultAreaVisible([IntPtr]$window)) {
                '已看到 Fribbels 窗口，未匹配到完成弹窗的画面标记。'
            } else { 'Fribbels 的完成弹窗区域仍被遮住或超出屏幕。' }
            return
        }
        $visibleResultProbe.Detail = '已找到弹窗画面标记，未能核对扫描完成文字。'
        try {
            if (!$visibleResultProbe.Engines) {
                Add-Type -AssemblyName System.Runtime.WindowsRuntime
                $engineType = [Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType=WindowsRuntime]
                $languageType = [Windows.Globalization.Language, Windows.Foundation, ContentType=WindowsRuntime]
                $visibleResultProbe.Decoder = [Windows.Graphics.Imaging.BitmapDecoder, Windows.Foundation, ContentType=WindowsRuntime]
                $visibleResultProbe.Bitmap = [Windows.Graphics.Imaging.SoftwareBitmap, Windows.Foundation, ContentType=WindowsRuntime]
                $visibleResultProbe.Result = [Windows.Media.Ocr.OcrResult, Windows.Foundation, ContentType=WindowsRuntime]
                $visibleResultProbe.AsTask = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
                    $_.Name -eq 'AsTask' -and $_.IsGenericMethod -and $_.GetParameters().Count -eq 1 -and
                    $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
                } | Select-Object -First 1
                $visibleResultProbe.Engines = @('zh-Hans-CN', 'en-US', 'zh-Hant-TW' | ForEach-Object {
                    $language = $languageType::new($_)
                    if ($engineType::IsLanguageSupported($language)) { $engineType::TryCreateFromLanguage($language) }
                })
                if (!$visibleResultProbe.Engines) {
                    $visibleResultProbe.Unavailable = $true
                    $visibleResultProbe.Detail = '当前系统没有可用的 Fribbels 提示文字识别语言。'
                    return
                }
            }
            $memory = [IO.MemoryStream]::new($image.TextImage)
            try {
                $stream = [System.IO.WindowsRuntimeStreamExtensions]::AsRandomAccessStream($memory)
                try {
                    $decoderType = $visibleResultProbe.Decoder
                    $decoder = Await-Ocr ($decoderType::CreateAsync($stream)) $decoderType
                    $bitmap = Await-Ocr ($decoder.GetSoftwareBitmapAsync()) $visibleResultProbe.Bitmap
                    try {
                        foreach ($engine in $visibleResultProbe.Engines) {
                            $result = Await-Ocr ($engine.RecognizeAsync($bitmap)) $visibleResultProbe.Result
                            foreach ($line in $result.Lines) {
                                $text = $line.Text -replace '[\s,，]', ''
                                if ($text -match '^(?:完成(?:装备|裝備)[扫掃](?:描|扌苗)|Finishedscanning)([1-9]\d*)') {
                                    return @{ Status = 'result-ready'; Button = $image.ConfirmButton; Count = $matches[1] }
                                }
                            }
                        }
                    } finally { $bitmap.Dispose() }
                } finally { $stream.Dispose() }
            } finally { $memory.Dispose() }
        } catch {
            $visibleResultProbe.Unavailable = $true
            $visibleResultProbe.Detail = 'Windows 文字识别暂不可用。'
        }
    }

    function Find-ScanResultDialog([switch]$visible) {
        $dialog = Find-Control 18 @()
        if ($dialog -and $dialog.HasTextStartingWith(@('Finished scanning', '完成装备扫描', '完成裝備掃描'))) {
            return @{ Dialog = $dialog; Status = 'result-ready' }
        }
        if ($dialog -and $dialog.HasTextStartingWith(@('The scanner did not find any data', 'No items were found during the scan',
                'Scanner found data, but could not read the gear', 'Unexpected error while scanning items'))) {
            return @{ Dialog = $dialog; Status = 'scan-failed' }
        }
        if ($visible) { Find-VisibleScanResult }
    }

    function Read-Status([switch]$waiting, [switch]$closingScan, [switch]$focus, [hashtable]$probe) {
        if ($closingScan) {
            $result = Find-ScanResultDialog -visible
            if ($result) {
                if ($result.Status -eq 'result-ready' -and $action -ne 'cancel') {
                    if ($result.Dialog) {
                        $ok = $result.Dialog.FindInside(43, @('OK', '确定', '確認', '確定'))
                        if (!$ok -or !$ok.TryInvoke()) {
                            if ($waiting) { return }
                            throw 'Fribbels 已完成扫描，请关闭提示后手动导出。'
                        }
                    } else {
                        if (![FribbelsControl]::ConfirmVisibleScanResult([IntPtr]$window, $result.Button)) {
                            if ($waiting) { return }
                            throw '已在 Fribbels 画面确认装备扫描完成，未能点击「确定」。'
                        }
                        $null = Wait-Value { ![FribbelsControl]::CaptureScanResult([IntPtr]$window) } `
                            3 '已在 Fribbels 画面确认装备扫描完成，请关闭提示后手动导出。'
                    }
                }
                return $result.Status
            }
        }
        $start = Find-ImportControl 43 $startNames
        if (!$start) {
            if ($waiting) { return }
            throw '找不到 Fribbels 的扫描按钮，请展开「自动导入装备」。'
        }
        $edit = $start.FindStatusField()
        if (!$edit) {
            if ($waiting) { return }
            throw '无法定位 Fribbels 的扫描结果，可手动导出 gear.txt。'
        }
        if ($focus) {
            $edit.FocusStatusField()
            Start-Sleep -Milliseconds 280
            return Read-Status -waiting:$waiting -closingScan:$closingScan -probe $probe
        }
        $usedAccessibleText = $false
        try {
            $status = $edit.Read([ref]$usedAccessibleText)
        } catch [Runtime.InteropServices.COMException] {
            if ($waiting) { return }
            throw
        }
        if ($probe) {
            $probe.Reads += 1
            $probe.Empty = [string]::IsNullOrWhiteSpace($status)
            $probe.UsedAccessibleText = $usedAccessibleText
            # Give the renderer two polls to publish changes, then request focus once.
            if ($probe.Reads -eq 3) { $edit.FocusStatusField() }
        }
        return $status
    }

    function Require-Idle([switch]$beforeRestart) {
        $result = Find-ScanResultDialog -visible
        if ($result -and $result.Status -eq 'result-ready') {
            throw 'Fribbels 有一份尚未导出的扫描结果，请先保存。'
        }
        if ($beforeRestart) {
            # An existing renderer may have an empty accessibility tree, which is why we restart.
            $status = Read-Status -waiting
        } else {
            $status = Wait-Value {
                $statusText = Read-Status -waiting
                if ($null -ne $statusText) { @{ Text = $statusText } }
            } 4 '无法定位 Fribbels 的扫描状态框，请检查「自动导入装备」区。' -retryForeground
            $status = $status.Text
            if ([string]::IsNullOrWhiteSpace($status)) { $status = Read-Status -focus }
        }
        if ($status -match $started -or $status -match $reading) {
            throw 'Fribbels 已有装备扫描在进行，请先处理当前扫描。'
        }
        if ($status -match '^\s*\{\s*"items"\s*:') {
            throw 'Fribbels 有一份尚未导出的扫描结果，请先保存。'
        }
        if ($status -notmatch $scanEnded -and (Find-ScannerProcesses -refresh | Where-Object {
            $_.Identity -ne $env:E7_FRIBBELS_FINISHED_PROCESS
        })) {
            throw 'Fribbels 已有扫描进程，请先在导入页处理当前扫描。若已停止且结果已处理，请关闭 Fribbels 后再试。'
        }
    }

    function Request-ScanStop($button) {
        $receipt = $env:E7_FRIBBELS_STOP_RECEIPT
        if ($receipt) { [IO.File]::WriteAllText($receipt, 'stop-requested') }
        $button.Invoke()
    }

    function Stop-EquipmentScan([double]$stopSeconds = 8) {
        $timer = [Diagnostics.Stopwatch]::StartNew()
        $requested = $env:E7_FRIBBELS_STOP_REQUESTED -eq '1'
        $startConfirmed = $env:E7_FRIBBELS_START_CONFIRMED -eq '1'
        $sawStatus = $false
        $sawScanning = $false
        $probe = @{ Reads = 0; Empty = $true }
        do {
            $ownsScan = $startConfirmed -or $requested
            $status = Read-Status -waiting -closingScan:$ownsScan -probe $probe
            if ($null -ne $status) { $sawStatus = $true }
            if ($status -eq 'result-ready' -or $status -match $gearResult) { return 'result-retained' }
            if ($status -match $reading) { return 'parsing' }
            if ($ownsScan -and ($status -eq 'scan-failed' -or $status -match $scanEnded)) {
                return 'stopped'
            }
            if (!$requested -and ($status -match $started -or
                    ([string]::IsNullOrWhiteSpace($status) -and (Find-OwnScanner)))) {
                $sawScanning = $true
                $end = Find-ImportControl 43 $stopNames
                if ($end) {
                    $requested = $true
                    Request-ScanStop $end
                    $probe.Reads = 0
                }
            }
            if ($timer.Elapsed.TotalMilliseconds -ge 500 -and $timer.Elapsed.TotalSeconds -lt $stopSeconds) {
                Show-FribbelsForRecognition
            }
            if ($timer.Elapsed.TotalSeconds -lt $stopSeconds) { Start-Sleep -Milliseconds 280 }
        } while ($timer.Elapsed.TotalSeconds -lt $stopSeconds)
        if ($requested) { throw '已请求停止 Fribbels 扫描，请在导入页查看状态。' }
        if ($sawScanning) { throw 'Fribbels 仍在扫描，未找到可用的「停止扫描」按钮。' }
        if (!$sawStatus) { throw '收尾时无法读取 Fribbels 导入页的扫描状态。' }
        throw '未能确认本次 Fribbels 扫描的状态，请查看导入页。'
    }

    function Prefer-AllEquipment {
        $names = @('All', '全部', '所有')
        try {
            for ($check = 0; $check -lt 2; $check++) {
                $option = Find-ImportControl 45 $names
                if (!$option) { break }
                $visible = $option.VisibleRadioSelection([IntPtr]$window)
                if ($visible -eq $true -or ($null -eq $visible -and $option.IsChecked)) { return }
                if ($check -eq 1 -or !$option.TryInvoke()) { break }
                Start-Sleep -Milliseconds 280
            }
        } catch [Runtime.InteropServices.COMException] {
            # Scanning also works with the current filter if the radio control is unavailable.
        }
        [Console]::Out.WriteLine('equipment-filter-unconfirmed')
    }

    function Find-SaveDialog {
        $handle = [FribbelsControl]::FindOwnedDialog([IntPtr]$window)
        if ($handle -eq [IntPtr]::Zero) { return }
        $dialog = $uia::FromHandle($handle)
        if ($dialog.Current.Name -in @('Save file','Save As','另存为','保存文件','另存新檔')) { return $handle }
    }

    function Save-Export {
        $output = $env:E7_FRIBBELS_RESULT
        if ([IO.File]::Exists($output)) { throw '装备导出目标已存在，请重新开始以避免覆盖。' }
        if (Find-SaveDialog) { throw 'Fribbels 已有保存窗口，请先完成保存。' }
        $export = Wait-Value { Find-ImportControl 43 @('Export','导出','匯出','導出') } `
            4 '找不到 Fribbels 的导出按钮，请手动导出 gear.txt。' -retryForeground
        $export.InvokeExport()
        $dialog = Wait-Value { Find-SaveDialog } 6 'Fribbels 未打开保存窗口，请检查导入页。' -retryForeground
        $null = Wait-Value {
            $errorCode = [FribbelsControl]::FillSaveDialog($dialog, $output)
            if ($errorCode -eq 'missing-controls') { return }
            if ($errorCode) { throw ('无法填写 Fribbels 的保存窗口（' + $errorCode + '），请手动导出 gear.txt。') }
            $true
        } 5 'Fribbels 的文件名输入框未就绪，请手动导出 gear.txt。' -retryForeground
        $null = Wait-Value {
            if (![IO.File]::Exists($output) -or (Find-SaveDialog)) { return }
            try {
                # Wait until Fribbels has closed its write handle. Python validates the JSON next.
                $file = [IO.File]::Open($output, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
            } catch [IO.IOException] { return }
            try { $file.Length -gt 0 } finally { $file.Dispose() }
        } 7 '未确认装备文件已保存，请查看 Fribbels 的导出结果。'
    }

    function Stop-ExportRecovery([string]$message) {
        [Console]::Out.WriteLine($message)
        exit 2
    }

    function Find-ConfiguredFribbelsProcesses {
        Get-Process -Name ([IO.Path]::GetFileNameWithoutExtension($exe)) -ErrorAction SilentlyContinue |
            Where-Object { $_.Path -eq $exe }
    }

    function Open-FribbelsForScan($window) {
        $source = 'opened'
        if (!$window -and (Find-ConfiguredFribbelsProcesses)) {
            $window = Wait-Value { Find-Window } 6 'Fribbels 已在运行，但未找到主窗口。请从 Fribbels 正常退出后重试。'
        }
        if ($window) {
            # A minimized old window can be closed normally. The new one is checked below.
            $checkingBeforeScan = $false
            $windowOwner = $uia::FromHandle([IntPtr]$window).Current.ProcessId
            if (Find-SaveDialog) { throw 'Fribbels 的保存窗口仍开着，请完成保存后再获取装备。' }
            Require-Idle -beforeRestart
            $owner = Get-Process -Id $windowOwner -ErrorAction SilentlyContinue
            if ($owner -and !$owner.HasExited) {
                if ($owner.Path -ne $exe -or $owner.MainWindowHandle.ToInt64() -ne [long]$window) {
                    throw '无法确认要重启的 Fribbels 主窗口，请关闭 Fribbels 后重试。'
                }
                if (!$owner.CloseMainWindow()) {
                    throw 'Fribbels 未接受关闭请求。请保存工作并正常退出后重试。'
                }
            }
            $null = Wait-Value { !(Find-ConfiguredFribbelsProcesses) } 12 `
                'Fribbels 在 12 秒内未退出。请处理窗口里的提示并正常退出，再重试。'
            $source = 'restarted'
        }

        # Keep the Windows accessibility tree available when another window covers Fribbels.
        $launchArgs = @('--force-renderer-accessibility=complete', '--disable-features=CalculateNativeWinOcclusion')
        Start-Process -FilePath $exe -ArgumentList $launchArgs `
            -WorkingDirectory (Split-Path -Parent $exe) -WindowStyle Normal
        $window = Wait-Value { Find-Window } 24 'Fribbels 未能打开，请确认它能正常运行。'
        return @{ Window = $window; Source = $source }
    }

    $window = Find-Window
    if (!$window -and $action -ne 'prepare') {
        if ($action -in @('export','collect')) { Stop-ExportRecovery '原扫描对应的 Fribbels 窗口已关闭。' }
        throw '扫描使用的 Fribbels 窗口已关闭，请重新开始。'
    }
    if ($action -ne 'prepare') { Assert-FribbelsVisibleForPreflight }
    if ($action -eq 'cancel') { [FribbelsControl]::RestoreIfMinimized([IntPtr]$window) }
    if ($action -ne 'prepare') { $windowOwner = $uia::FromHandle([IntPtr]$window).Current.ProcessId }
    $scannerFile = Join-Path (Split-Path -Parent $exe) 'data\py\scanner.py'
    $escapedScannerFile = [regex]::Escape($scannerFile)
    $scannerArgument = '(?:^|\s)(?:"' + $escapedScannerFile + '"|' + $escapedScannerFile + ')(?=\s|$)'
    $exeName = [IO.Path]::GetFileName($exe).Replace("'", "\'")
    $scannerProcessFilter = "Name = '$exeName' OR Name = 'py.exe' OR Name LIKE 'python%.exe'"
    $scannerProbe = @{ Available = (Test-Path -LiteralPath $scannerFile -PathType Leaf); Next = [datetime]::MinValue; Matches = @() }
    $visibleResultProbe = @{ Unavailable = $false; Next = [datetime]::MinValue }
    $scanRequestedAfter = [long]$env:E7_FRIBBELS_SCAN_REQUESTED_AFTER
    $scanProcess = $env:E7_FRIBBELS_SCAN_PROCESS
    $started = 'Started scanning|开始扫描|正在扫描|開始掃描|正在掃描'
    $reading = 'Reading items|正在读取|读取装备中|讀取裝備中|正在讀取'
    $gearResult = '^\s*\{\s*"items"\s*:'
    $scanEnded = 'did not find any data|Item reading failed|Failed to start|未找到.*数据|未找到.*數據|读取装备出错|讀取裝備出錯|扫描失败|掃描失敗|Exported data to|导出数据到|匯出資料至|輸出資料至|導出數據到'
    $startNames = @('Start scanning', '开始扫描', '開始掃描')
    $stopNames = @('Stop scanning', '停止扫描', '停止掃描')
    $titles = @('Import gear automatically', '自动导入装备', '自動匯入裝備')

    if ($action -eq 'prepare') {
        $opened = Open-FribbelsForScan $window
        $window = $opened.Window
        $windowOwner = $uia::FromHandle([IntPtr]$window).Current.ProcessId
        $scannerProbe = @{ Available = (Test-Path -LiteralPath $scannerFile -PathType Leaf); Next = [datetime]::MinValue; Matches = @() }
        Assert-FribbelsVisibleForPreflight
        $result = Find-ScanResultDialog -visible
        if ($result -and $result.Status -eq 'result-ready') {
            throw 'Fribbels 有一份尚未导出的扫描结果，请先保存。'
        }
        $tabNames = @('Importer', '导入', '匯入', '導入', 'Import')
        $initialWaitSeconds = 10
        $tabWaitSeconds = 8
        $observed = @{ Selected = $false }
        $entry = Wait-Value {
            $section = Find-Control 43 $titles
            if ($section) { return @{ Section = $section } }
            $tab = Find-Control 45 $tabNames
            if ($tab) {
                if (!$tab.IsChecked) { return @{ Tab = $tab } }
                $observed.Selected = $true
            }
        } $initialWaitSeconds { Get-ImportTimeoutMessage $initialWaitSeconds $observed.Selected } -retryForeground
        $section = $entry.Section
        if ($entry.Tab) {
            $entry.Tab.Invoke()
            $observed.Selected = $false
            $section = Wait-Value {
                $visibleSection = Find-Control 43 $titles
                if ($visibleSection) { return $visibleSection }
                $tab = Find-Control 45 $tabNames
                if ($tab -and $tab.IsChecked) { $observed.Selected = $true }
            } $tabWaitSeconds { Get-ImportTimeoutMessage $tabWaitSeconds $observed.Selected -afterClick } -retryForeground
        }
        if (!(Find-ImportControl 43 $startNames)) {
            $section.Invoke()
        }
        $null = Wait-Value { Find-ImportControl 43 $startNames } `
            8 '未能读取 Fribbels 的自动导入装备区。请展开该区域后重试。' -retryForeground
        Require-Idle
        [Console]::Out.WriteLine("$window|$($opened.Source)|$windowOwner")
    } elseif ($action -eq 'start') {
        Show-FribbelsForRecognition
        Require-Idle
        Prefer-AllEquipment
        Require-Idle
        $start = Wait-Value { Find-ImportControl 43 $startNames } `
            4 '找不到 Fribbels 开始扫描按钮。' -retryForeground
        $scanRequestedAfter = [datetime]::UtcNow.Ticks
        [IO.File]::WriteAllText($env:E7_FRIBBELS_RESULT, [string]$scanRequestedAfter)
        $start.Invoke()
        $probe = @{ Reads = 0; Empty = $true }
        $observedScanner = @{ Identity = ''; Since = [datetime]::MinValue }
        $confirmation = Wait-Value {
            $status = Read-Status -waiting -probe $probe
            if ($status -match 'Failed to start|扫描失败|掃描失敗') {
                throw 'Fribbels 无法开始扫描，请查看它提示的 Python 和 Npcap 环境。'
            }
            $owned = Find-OwnScanner
            if ($status -match $started) {
                return @{ Process = $owned; Source = $(if ($probe.UsedAccessibleText) { 'accessible-text' }) }
            }
            if (!$owned -or ![string]::IsNullOrWhiteSpace($status)) {
                $observedScanner.Identity = ''
            } elseif ($owned.Identity -ne $observedScanner.Identity) {
                $observedScanner.Identity = $owned.Identity
                $observedScanner.Since = [datetime]::UtcNow
            } elseif ([datetime]::UtcNow -ge $observedScanner.Since.AddMilliseconds(850)) {
                return @{ Process = $owned; Source = 'scanner-process' }
            }
        } 12 {
            if (!$probe.Reads) { '无法读取 Fribbels 的扫描状态框，请让导入页露出一部分后重试。' }
            elseif ($probe.Empty) { '未从状态框或本次新启动的扫描进程确认 Fribbels 已开始扫描，请查看导入页。' }
            else { '未从 Fribbels 的状态框读到开始扫描提示，请查看导入页。' }
        } -retryForeground
        if ($confirmation.Process) {
            [IO.File]::AppendAllText($env:E7_FRIBBELS_RESULT, "`n$($confirmation.Process.Identity)")
        }
        if ($confirmation.Source) { [Console]::Out.WriteLine($confirmation.Source) }
    } elseif ($action -eq 'cancel') {
        [Console]::Out.WriteLine((Stop-EquipmentScan))
    } elseif ($action -in @('export','collect')) {
        $requested = $env:E7_FRIBBELS_STOP_REQUESTED -eq '1'
        $ownsScan = $requested -or $env:E7_FRIBBELS_START_CONFIRMED -eq '1'
        if ($action -eq 'collect' -and $scanProcess -and (Find-ScannerProcesses -refresh | Where-Object {
            $_.Identity -ne $scanProcess
        })) { Stop-ExportRecovery 'Fribbels 已开始另一轮扫描。请在导入页确认结果后手动导出。' }
        if (Find-SaveDialog) { throw 'Fribbels 的保存窗口仍开着，请先处理该窗口，再点「继续导出」。' }
        if ($ownsScan) { Show-FribbelsForRecognition }
        $probe = @{ Reads = 0; Empty = $true }
        $state = Wait-Value {
            $current = Read-Status -waiting -closingScan:$ownsScan -probe $probe
            if ($current -eq 'result-ready' -or $current -match $gearResult) { return 'result-ready' }
            if ($current -eq 'scan-failed' -or $current -match $scanEnded) {
                Stop-ExportRecovery 'Fribbels 未返回可导出的装备，请查看导入页的扫描提示。'
            }
            if ($current -match $reading -or $requested) { return 'reading' }
            if ($action -eq 'export' -and ($current -match $started -or
                    ([string]::IsNullOrWhiteSpace($current) -and (Find-OwnScanner)))) { return 'scanning' }
        } 4 '未读到 Fribbels 的扫描或装备解析状态，请检查导入页。' -retryForeground
        if ($state -eq 'scanning') {
            $end = Wait-Value { Find-ImportControl 43 $stopNames } `
                4 '找不到 Fribbels 停止扫描按钮。' -retryForeground
            Request-ScanStop $end
        }
        if ($state -ne 'result-ready') {
            $probe.Reads = 0
            $null = Wait-Value {
                $status = Read-Status -waiting -closingScan -probe $probe
                if ($status -eq 'result-ready' -or $status -match $gearResult) { $true }
                elseif ($status -eq 'scan-failed' -or $status -match 'did not find|failed|未找到|没有找到|失败|失敗|出错|出錯') {
                    Stop-ExportRecovery 'Fribbels 无法读取装备，请查看其扫描提示。'
                }
            } 45 {
                '这轮未能确认 Fribbels 的装备结果。' + $visibleResultProbe.Detail
            } -retryForeground
        }
        Save-Export
    }
} catch {
    if ($checkingBeforeScan -and $window -and [FribbelsControl]::IsIconic([IntPtr]$window)) {
        [Console]::Out.WriteLine($minimizedMessage)
        exit 1
    }
    [Console]::Out.WriteLine($_.Exception.Message)
    exit 1
}
