#Requires -Version 5.1

[CmdletBinding()]
param(
    [ValidateSet('Fribbels', 'Java', 'Python', 'Npcap')]
    [string[]] $Component = @('Fribbels', 'Java', 'Python', 'Npcap'),

    [ValidateRange(5, 3600)]
    [int] $TimeoutSeconds = 300,

    [string] $OutputDirectory,

    [hashtable] $MirrorUrls = @{},

    [switch] $KeepFiles
)

$ErrorActionPreference = 'Stop'
$curl = (Get-Command curl.exe -CommandType Application -ErrorAction Stop).Source

# 每组是同一个文件。大小和 SHA-256 均以官方文件为准。
$fribbelsAsset = 'FribbelsE7Optimizer-Setup-1.10.0.exe'
$fribbelsUrl = "https://github.com/fribbels/Fribbels-Epic-7-Optimizer/releases/download/v1.10.0/$fribbelsAsset"
$javaAsset = 'OpenJDK11U-jre_x64_windows_hotspot_11.0.32.1_1.zip'
$pythonAsset = 'python-3.12.10-amd64.exe'
$packages = [ordered]@{
    Fribbels = @{
        File = $fribbelsAsset
        Size = 180671830
        Sha256 = 'f5cb1d889c6e9d9eacb593153134141bd9264bff8e0db89c5dd0df9127fa0015'
        Sources = [ordered]@{
            'GitHub 官方' = $fribbelsUrl
            'GHFast 第三方加速' = "https://ghfast.top/$fribbelsUrl"
        }
    }
    Java = @{
        File = $javaAsset
        Size = 43578373
        Sha256 = 'f8c7da672f5dba36b6f870608820b6b598cfae91296929f1b8f21ef2f1e8a0dd'
        Sources = [ordered]@{
            'Adoptium 官方' = "https://github.com/adoptium/temurin11-binaries/releases/download/jdk-11.0.32.1%2B1/$javaAsset"
            '阿里云镜像' = "https://mirrors.aliyun.com/eclipse/temurin-compliance/temurin/11/jdk-11.0.32.1%2B1/$javaAsset"
        }
    }
    Python = @{
        File = $pythonAsset
        Size = 26964224
        Sha256 = '67b5635e80ea51072b87941312d00ec8927c4db9ba18938f7ad2d27b328b95fb'
        Sources = [ordered]@{
            'Python 官网' = "https://www.python.org/ftp/python/3.12.10/$pythonAsset"
            '华为云镜像' = "https://repo.huaweicloud.com/python/3.12.10/$pythonAsset"
        }
    }
    Npcap = @{
        File = 'npcap-1.90.exe'
        Size = 1325256
        # 从官网获取并验证 Nmap Software LLC 的 Authenticode 签名后记录。
        Sha256 = '682b57e1c05ef375931975c9d6ded40888f4bfdf9f4b11571e654f962f1199b6'
        Sources = [ordered]@{ 'Npcap 官网' = 'https://npcap.com/dist/npcap-1.90.exe' }
    }
}

foreach ($key in $MirrorUrls.Keys) {
    if (-not $packages.Contains($key)) {
        throw "未知组件 $key。可选 Fribbels、Java、Python、Npcap。"
    }
    $mirror = [uri] $MirrorUrls[$key]
    if (-not $mirror.IsAbsoluteUri -or $mirror.Scheme -ne 'https' -or $mirror.UserInfo) {
        throw "$key 的镜像须使用无账号凭据的 HTTPS 下载地址。"
    }
    $packages[$key].Sources['自定义镜像'] = $mirror.AbsoluteUri
}

function Measure-PackageDownload {
    param(
        [string] $Name,
        [System.Collections.DictionaryEntry] $Source,
        [hashtable] $Package,
        [string] $RunDirectory,
        [int] $Index
    )

    $prefix = Join-Path $RunDirectory ('{0:D2}-{1}' -f $Index, $Name)
    $part = "$prefix.part"
    $label = "$Name / $($Source.Key)"
    $url = [uri] $Source.Value
    $arguments = @(
        '--disable', '--noproxy', '*', '--location', '--max-redirs', '8',
        '--proto', '=https', '--proto-redir', '=https', '--fail', '--silent', '--show-error',
        '--connect-timeout', ([Math]::Min(15, $TimeoutSeconds)), '--max-time', $TimeoutSeconds,
        '--output', ('"{0}"' -f $part),
        '--write-out', '%{http_code}|%{size_download}|%{time_total}|%{time_starttransfer}|%{speed_download}|%{url_effective}',
        '--url', ('"{0}"' -f $url.AbsoluteUri)
    )
    $startInfo = [Diagnostics.ProcessStartInfo]::new($curl, ($arguments -join ' '))
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true

    Write-Host ('正在下载 {0} · {1} · {2:F1} MiB' -f $label, $Package.File, ($Package.Size / 1MB))
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $process = $null
    $manualStatus = ''
    $canReadKeys = -not [Console]::IsInputRedirected
    try {
        $process = [Diagnostics.Process]::Start($startInfo)
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        while (-not $process.WaitForExit(250)) {
            $downloaded = Get-Item -LiteralPath $part -ErrorAction SilentlyContinue
            $bytesSoFar = if ($downloaded) { $downloaded.Length } else { 0 }
            $elapsed = $timer.Elapsed.TotalSeconds
            $speedSoFar = $bytesSoFar / $elapsed / 1MB
            $percent = [int] [Math]::Min(100, [Math]::Floor(100 * $bytesSoFar / $Package.Size))
            $progress = '已下载 {0:F2} / {1:F2} MiB · 平均 {2:F3} MiB/s · {3:F1} 秒' -f `
                ($bytesSoFar / 1MB), ($Package.Size / 1MB), $speedSoFar, $elapsed
            Write-Progress -Activity $label -Status $progress -PercentComplete $percent
            if ($canReadKeys) {
                try {
                    if ([Console]::KeyAvailable) {
                        switch ([Console]::ReadKey($true).Key) {
                            'S' { $manualStatus = '已跳过' }
                            'Q' { $manualStatus = '提前结束' }
                        }
                    }
                } catch [InvalidOperationException], [IO.IOException] {
                    $canReadKeys = $false
                }
            }
            if ($manualStatus) {
                $timer.Stop()
                Stop-Process -InputObject $process -ErrorAction SilentlyContinue
                if (-not $process.WaitForExit(2000)) { throw '下载进程未能退出。' }
                break
            }
        }
        $timer.Stop()
        $exitCode = $process.ExitCode
        $fields = $stdout.GetAwaiter().GetResult().Trim() -split '\|', 6
        $errorText = $stderr.GetAwaiter().GetResult().Trim()
        $hasCurlStats = $fields.Count -eq 6
        $hash = ''
        $keptFile = ''
        $http = if ($hasCurlStats) { $fields[0] } elseif (-not $manualStatus) { '000' }
        $bytes = if ($hasCurlStats) { [long] $fields[1] } else { (Get-Item -LiteralPath $part -ErrorAction SilentlyContinue).Length }
        $seconds = if ($hasCurlStats) { [double] $fields[2] } else { $timer.Elapsed.TotalSeconds }
        $speed = if ($hasCurlStats) { [double] $fields[4] / 1MB } else { [long] $bytes / $seconds / 1MB }
        if ($manualStatus) {
            $status = $manualStatus
            $exitCode = $null
        } elseif ($exitCode -eq 28) {
            $status = '超时'
        } elseif ($exitCode -eq 22) {
            $status = 'HTTP 错误'
        } elseif ($exitCode -ne 0 -or -not $hasCurlStats -or -not (Test-Path -LiteralPath $part -PathType Leaf)) {
            $status = '下载失败'
        } else {
            $hash = (Get-FileHash -LiteralPath $part -Algorithm SHA256).Hash.ToLowerInvariant()
            $status = if ($hash -eq $Package.Sha256) { '通过' } else { 'SHA-256 不匹配' }
            if ($KeepFiles -and $status -eq '通过') {
                $keptFile = "$prefix-$($Package.File)"
                Move-Item -LiteralPath $part -Destination $keptFile
            }
        }

        [pscustomobject]@{
            Component = $Name
            File = $Package.File
            Source = $Source.Key
            Host = $url.Host
            FinalHost = if ($hasCurlStats -and $fields[5]) { ([uri] $fields[5]).Host } else { '' }
            Status = $status
            HTTP = $http
            Bytes = [long] $bytes
            ExpectedBytes = $Package.Size
            Seconds = [Math]::Round($seconds, 3)
            FirstByteSeconds = if ($hasCurlStats -and $http -ne '000' -and [double] $fields[3] -gt 0) { [Math]::Round([double] $fields[3], 3) } else { $null }
            MiBPerSecond = [Math]::Round($speed, 3)
            SHA256 = $hash
            ExpectedSHA256 = $Package.Sha256
            CurlExit = $exitCode
            Error = $errorText
            SavedFile = $keptFile
        }
    } finally {
        Write-Progress -Activity $label -Completed
        if ($process) {
            if (-not $process.HasExited) {
                Stop-Process -InputObject $process -ErrorAction SilentlyContinue
                [void] $process.WaitForExit(2000)
            }
            $process.Dispose()
        }
        Remove-Item -LiteralPath $part -ErrorAction SilentlyContinue
    }
}

if ([string]::IsNullOrWhiteSpace($OutputDirectory)) {
    $OutputDirectory = Join-Path (Split-Path -LiteralPath $PSScriptRoot) 'data/dev-archive/download-tests'
}
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
$run = New-Item -Path (Join-Path $OutputDirectory $stamp) -ItemType Directory
$report = Join-Path $run.FullName 'results.csv'
$utf8Bom = [Text.UTF8Encoding]::new($true)
$results = [Collections.Generic.List[object]]::new()
Write-Host "逐个完整下载，每个来源最多 $TimeoutSeconds 秒。使用直连模式。"
if (-not [Console]::IsInputRedirected) {
    Write-Host '下载中按 S 跳过当前来源，按 Q 结束整轮。两种操作都会保存已下载部分的平均速度。'
}
if ($KeepFiles) {
    Write-Host '通过 SHA-256 校验的下载包将保存在结果目录。'
}

:downloads foreach ($name in ($Component | Select-Object -Unique)) {
    $package = $packages[$name]
    foreach ($source in $package.Sources.GetEnumerator()) {
        $result = Measure-PackageDownload -Name $name -Source $source -Package $package `
            -RunDirectory $run.FullName -Index ($results.Count + 1)
        $results.Add($result)
        $csv = $results | ConvertTo-Csv -NoTypeInformation
        [IO.File]::WriteAllLines($report, [string[]] $csv, $utf8Bom)
        $httpStatus = if ($result.HTTP) { " · HTTP $($result.HTTP)" } else { '' }
        Write-Host ('  {0}{1} · {2:F2} / {3:F2} MiB · {4} 秒 · {5} MiB/s' -f `
            $result.Status, $httpStatus, ($result.Bytes / 1MB), ($result.ExpectedBytes / 1MB), $result.Seconds, $result.MiBPerSecond)
        if ($result.Status -eq '提前结束') { break downloads }
    }
}

$results | Format-Table Component, Source, Status, HTTP, Seconds, FirstByteSeconds, MiBPerSecond -AutoSize
Write-Host "结果文件 $report"
