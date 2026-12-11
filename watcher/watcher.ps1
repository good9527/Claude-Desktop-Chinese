param(
    [Parameter(Mandatory=$false)][switch]$RegisterTask,
    [Parameter(Mandatory=$false)][switch]$UnregisterTask,
    [Parameter(Mandatory=$false)][ValidateSet("enable", "disable", "status", "")][string]$Daemon = "",
    [Parameter(Mandatory=$false)][switch]$DaemonOn,
    [Parameter(Mandatory=$false)][switch]$DaemonOff,
    [Parameter(Mandatory=$false)][switch]$Status,
    [Parameter(Mandatory=$false)][switch]$RunOnce,
    [Parameter(Mandatory=$false)][switch]$Check,
    [Parameter(Mandatory=$false)][switch]$Json,
    [Parameter(Mandatory=$false)][string]$Path,
    [Parameter(Mandatory=$false)][switch]$Quiet
)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
[Console]::InputEncoding = [System.Text.Encoding]::UTF8
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$ErrorActionPreference = "SilentlyContinue"

$repoOwner = "good9527"
$repoName = "Claude-Desktop-Chinese"
$cacheDir = Join-Path $env:LOCALAPPDATA "Claude-Chinese-Patch"
$cachedDict = Join-Path $cacheDir "zh-CN.json"
$canonicalWatcher = Join-Path $cacheDir "watcher.ps1"
$logFile = Join-Path $cacheDir "watcher.log"
$taskName = "ClaudeDesktopChineseWatcher"
$regRunKey = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run"
$regRunName = "ClaudeDesktopChineseAutoHeal"
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Write-Log {
    param([string]$Message, [string]$Level = "INFO")
    $timestamp = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss.fff")
    $logLine = "[$timestamp] [$Level] $Message"
    if (-not $Quiet) {
        switch ($Level) {
            "ERROR"   { Write-Host $logLine -ForegroundColor Red }
            "WARN"    { Write-Host $logLine -ForegroundColor Yellow }
            "SUCCESS" { Write-Host $logLine -ForegroundColor Green }
            default   { Write-Host $logLine -ForegroundColor Gray }
        }
    }
    try {
        if (-not (Test-Path -LiteralPath $cacheDir)) {
            New-Item -ItemType Directory -Path $cacheDir -Force | Out-Null
        }
        if ((Test-Path -LiteralPath $logFile) -and ((Get-Item -LiteralPath $logFile).Length -gt 524288)) {
            $tail = Get-Content -LiteralPath $logFile -Tail 200 -Encoding UTF8 -ErrorAction SilentlyContinue
            [System.IO.File]::WriteAllLines($logFile, [string[]]$tail, $utf8NoBom)
        }
        [System.IO.File]::AppendAllText($logFile, $logLine + [Environment]::NewLine, $utf8NoBom)
    } catch {}
}

function Read-JsonDictionary {
    param([Parameter(Mandatory=$true)][string]$FilePath)
    $text = [System.IO.File]::ReadAllText($FilePath, [System.Text.Encoding]::UTF8)
    $dict = New-Object System.Collections.Specialized.OrderedDictionary ([System.StringComparer]::Ordinal)

    if ($PSVersionTable.PSVersion.Major -lt 6) {
        Add-Type -AssemblyName System.Web.Extensions -ErrorAction Stop
        $ser = New-Object System.Web.Script.Serialization.JavaScriptSerializer
        $ser.MaxJsonLength = [int]::MaxValue
        $raw = $ser.DeserializeObject($text)
        if ($raw -is [System.Collections.IDictionary]) {
            foreach ($entry in $raw.GetEnumerator()) {
                $val = if ($null -ne $entry.Value) { [string]$entry.Value } else { "" }
                $dict[[string]$entry.Key] = $val
            }
        }
    } else {
        $doc = [System.Text.Json.JsonDocument]::Parse($text)
        try {
            foreach ($prop in $doc.RootElement.EnumerateObject()) {
                $val = if ($prop.Value.ValueKind -eq [System.Text.Json.JsonValueKind]::String) {
                    $prop.Value.GetString()
                } else {
                    $prop.Value.ToString()
                }
                $dict[$prop.Name] = $val
            }
        } finally {
            $doc.Dispose()
        }
    }
    return $dict
}

function Append-JsonEscapedString {
    param(
        [System.Text.StringBuilder]$Sb,
        [string]$Value
    )
    [void]$Sb.Append('"')
    if ($null -ne $Value) {
        for ($idx = 0; $idx -lt $Value.Length; $idx++) {
            $ch = $Value[$idx]
            $code = [int][char]$ch
            switch ($code) {
                34 { [void]$Sb.Append('\"') }
                92 { [void]$Sb.Append('\\') }
                8  { [void]$Sb.Append('\b') }
                12 { [void]$Sb.Append('\f') }
                10 { [void]$Sb.Append('\n') }
                13 { [void]$Sb.Append('\r') }
                9  { [void]$Sb.Append('\t') }
                default {
                    if ($code -lt 32) {
                        [void]$Sb.AppendFormat('\u{0:x4}', $code)
                    } else {
                        [void]$Sb.Append($ch)
                    }
                }
            }
        }
    }
    [void]$Sb.Append('"')
}

function Write-JsonDictionary {
    param(
        [Parameter(Mandatory=$true)]$Dict,
        [Parameter(Mandatory=$true)][string]$FilePath
    )
    $sb = New-Object System.Text.StringBuilder (1024 * 64)
    [void]$sb.Append('{')
    $first = $true
    foreach ($entry in $Dict.GetEnumerator()) {
        if (-not $first) { [void]$sb.Append(',') }
        $first = $false
        Append-JsonEscapedString -Sb $sb -Value ([string]$entry.Key)
        [void]$sb.Append(':')
        Append-JsonEscapedString -Sb $sb -Value ([string]$entry.Value)
    }
    [void]$sb.Append('}')
    [System.IO.File]::WriteAllText($FilePath, $sb.ToString(), $utf8NoBom)
}

function Get-CdnFile {
    param([string]$RelPath, [string]$Dest)
    $mirrors = @(
        "https://fastly.jsdelivr.net/gh/$repoOwner/$repoName@main/$RelPath",
        "https://cdn.jsdelivr.net/gh/$repoOwner/$repoName@main/$RelPath",
        "https://ghfast.top/https://raw.githubusercontent.com/$repoOwner/$repoName/main/$RelPath",
        "https://raw.githubusercontent.com/$repoOwner/$repoName/main/$RelPath"
    )
    $tmp = "$Dest.tmp.$([Guid]::NewGuid().ToString('N'))"
    foreach ($url in $mirrors) {
        try {
            $wc = New-Object System.Net.WebClient
            $wc.Encoding = [System.Text.Encoding]::UTF8
            $wc.Headers.Add("User-Agent", "ClaudeChineseWatcher/2.0")
            $wc.DownloadFile($url, $tmp)
            if ((Test-Path -LiteralPath $tmp) -and ((Get-Item -LiteralPath $tmp).Length -gt 100)) {
                Move-Item -LiteralPath $tmp -Destination $Dest -Force
                return $true
            }
        } catch {}
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
    }
    return $false
}

function Find-ClaudeI18nFile {
    if ($Path -and (Test-Path -LiteralPath $Path)) {
        if ($Path -like "*en-US.json") { return $Path }
        $candidate = Join-Path $Path "app\resources\ion-dist\i18n\en-US.json"
        if (Test-Path -LiteralPath $candidate) { return $candidate }
        $found = Get-ChildItem -LiteralPath $Path -Filter "en-US.json" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($found) { return $found.FullName }
    }

    $appx = Get-AppxPackage -Name "*Claude*" -ErrorAction SilentlyContinue | Sort-Object Version -Descending | Select-Object -First 1
    if ($appx -and $appx.InstallLocation) {
        $candidate = Join-Path $appx.InstallLocation "app\resources\ion-dist\i18n\en-US.json"
        if (Test-Path -LiteralPath $candidate) { return $candidate }
        $found = Get-ChildItem -LiteralPath $appx.InstallLocation -Filter "en-US.json" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($found) { return $found.FullName }
    }

    $exeCandidates = @(
        "$env:LOCALAPPDATA\AnthropicClaude",
        "$env:LOCALAPPDATA\Programs\Claude",
        "$env:ProgramFiles\Claude",
        "${env:ProgramFiles(x86)}\Claude"
    )
    foreach ($dir in $exeCandidates) {
        if (Test-Path -LiteralPath $dir) {
            $found = Get-ChildItem -LiteralPath $dir -Filter "en-US.json" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($found) { return $found.FullName }
        }
    }
    return $null
}

function Ensure-WritableFile {
    param([string]$FilePath)
    if (-not (Test-Path -LiteralPath $FilePath)) { return $false }
    try {
        $stream = [System.IO.File]::Open($FilePath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite)
        $stream.Close()
        return $true
    } catch {
        try {
            & takeown.exe /F "$FilePath" /A 2>&1 | Out-Null
            & icacls.exe "$FilePath" /grant "*S-1-5-32-544:F" 2>&1 | Out-Null
            & icacls.exe "$FilePath" /grant "${env:USERNAME}:(F)" 2>&1 | Out-Null
            $stream = [System.IO.File]::Open($FilePath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite)
            $stream.Close()
            return $true
        } catch {
            return $false
        }
    }
}

function Get-CjkCount {
    param([string]$Text)
    if (-not $Text) { return 0 }
    return ([regex]::Matches($Text, "[\u4e00-\u9fff]")).Count
}

function Apply-ClaudePatch {
    param([string]$TargetFile, [string]$DictFile)

    if (-not $TargetFile -or -not (Test-Path -LiteralPath $TargetFile)) {
        Write-Log "Target i18n file not found." "ERROR"
        return $false
    }
    if (-not $DictFile -or -not (Test-Path -LiteralPath $DictFile)) {
        Write-Log "Translation dictionary file not found: $DictFile" "ERROR"
        return $false
    }

    try {
        $enDict = Read-JsonDictionary -FilePath $TargetFile
        $zhDict = Read-JsonDictionary -FilePath $DictFile

        if ($enDict.Count -eq 0 -or $zhDict.Count -lt 1000) {
            Write-Log "Dictionary sanity check failed (en=$($enDict.Count), zh=$($zhDict.Count))." "ERROR"
            return $false
        }

        $merged = New-Object System.Collections.Specialized.OrderedDictionary ([System.StringComparer]::Ordinal)
        $total = 0
        $translated = 0

        foreach ($entry in $enDict.GetEnumerator()) {
            $total++
            $k = [string]$entry.Key
            $enVal = [string]$entry.Value
            if ($zhDict.Contains($k) -and -not [string]::IsNullOrEmpty([string]$zhDict[$k])) {
                $merged[$k] = [string]$zhDict[$k]
                $translated++
            } else {
                $merged[$k] = $enVal
            }
        }

        if (-not (Test-Path -LiteralPath $cacheDir)) {
            New-Item -ItemType Directory -Path $cacheDir -Force | Out-Null
        }
        $tempFile = Join-Path $cacheDir ("en-US-patched-" + [Guid]::NewGuid().ToString("N") + ".json")
        Write-JsonDictionary -Dict $merged -FilePath $tempFile

        Ensure-WritableFile -FilePath $TargetFile | Out-Null
        $success = $false
        for ($i = 1; $i -le 5; $i++) {
            try {
                [System.IO.File]::Copy($tempFile, $TargetFile, $true)
                $success = $true
                break
            } catch {
                Start-Sleep -Milliseconds (300 * $i)
            }
        }
        Remove-Item -LiteralPath $tempFile -Force -ErrorAction SilentlyContinue

        if ($success) {
            Write-Log "Successfully patched Claude en-US.json ($translated / $total keys translated)!" "SUCCESS"
            return $true
        } else {
            Write-Log "Failed to overwrite en-US.json (file locked or permission denied)." "WARN"
            return $false
        }
    } catch {
        Write-Log "Patch execution error: $($_.Exception.Message)" "ERROR"
        return $false
    }
}

function Stop-RunningWatchers {
    try {
        $procs = Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
            $_.CommandLine -like "*watcher.ps1*" -and $_.ProcessId -ne $PID
        }
        foreach ($p in $procs) {
            Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue
        }
    } catch {}
}

function Set-DaemonState {
    param([string]$Action)

    if ($Action -eq "enable") {
        if (-not (Test-Path -LiteralPath $cacheDir)) {
            New-Item -ItemType Directory -Path $cacheDir -Force | Out-Null
        }
        if ($PSCommandPath -and (Test-Path -LiteralPath $PSCommandPath) -and ($PSCommandPath -ne $canonicalWatcher)) {
            Copy-Item -LiteralPath $PSCommandPath -Destination $canonicalWatcher -Force
        } elseif (-not (Test-Path -LiteralPath $canonicalWatcher)) {
            Get-CdnFile -RelPath "watcher/watcher.ps1" -Dest $canonicalWatcher | Out-Null
        }

        $runOnceCmd = "powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$canonicalWatcher`" -RunOnce -Quiet"

        # Layer 1: Scheduled Task (Elevated when available)
        try {
            $actionObj = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$canonicalWatcher`""
            $triggerObj = New-ScheduledTaskTrigger -AtLogOn
            $settingsObj = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)
            $principalObj = New-ScheduledTaskPrincipal -UserId $env:USERNAME -LogonType Interactive -RunLevel Highest
            Register-ScheduledTask -TaskName $taskName -Action $actionObj -Trigger $triggerObj -Settings $settingsObj -Principal $principalObj -Force -ErrorAction SilentlyContinue | Out-Null
        } catch {}

        # Layer 2: HKCU Run registry autostart
        Set-ItemProperty -Path $regRunKey -Name $regRunName -Value $runOnceCmd -Force -ErrorAction SilentlyContinue

        # Layer 3: Shell:Startup User Startup Folder
        try {
            $startupDir = [Environment]::GetFolderPath('Startup')
            if ($startupDir -and (Test-Path -LiteralPath $startupDir)) {
                $wsh = New-Object -ComObject WScript.Shell
                $lnkPath = Join-Path $startupDir "ClaudeDesktopChineseWatcher.lnk"
                $shortcut = $wsh.CreateShortcut($lnkPath)
                $shortcut.TargetPath = "powershell.exe"
                $shortcut.Arguments = "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$canonicalWatcher`""
                $shortcut.WorkingDirectory = $cacheDir
                $shortcut.WindowStyle = 7
                $shortcut.Save()
            }
        } catch {}

        try {
            $runningWatcher = Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
                ($_.CommandLine -like "*watcher.ps1*") -and $_.ProcessId -ne $PID
            }
            if (-not $runningWatcher -and (Test-Path -LiteralPath $canonicalWatcher)) {
                Start-Process -FilePath "powershell.exe" -ArgumentList "-WindowStyle Hidden -NoProfile -ExecutionPolicy Bypass -File `"$canonicalWatcher`"" -WindowStyle Hidden
                Write-Log "Background auto-healing watcher process spawned successfully!" "SUCCESS"
            }
        } catch {}

        Write-Log "Auto-healing daemon enabled (Task + Registry + Startup Folder)." "SUCCESS"
        return $true
    } elseif ($Action -eq "disable") {
        Stop-RunningWatchers
        Remove-ItemProperty -Path $regRunKey -Name $regRunName -ErrorAction SilentlyContinue
        try { Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue } catch {}
        try {
            $startupDir = [Environment]::GetFolderPath('Startup')
            if ($startupDir -and (Test-Path -LiteralPath $startupDir)) {
                Remove-Item (Join-Path $startupDir "ClaudeDesktopChineseWatcher.lnk") -Force -ErrorAction SilentlyContinue
            }
        } catch {}
        Write-Log "Auto-healing daemon disabled and background processes stopped." "WARN"
        return $true
    } elseif ($Action -eq "status") {
        $regExists = $null -ne (Get-ItemProperty -Path $regRunKey -Name $regRunName -ErrorAction SilentlyContinue)
        $taskExists = $null -ne (Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue)
        $startupDir = [Environment]::GetFolderPath('Startup')
        $startupExists = if ($startupDir -and (Test-Path -LiteralPath $startupDir)) {
            Test-Path -LiteralPath (Join-Path $startupDir "ClaudeDesktopChineseWatcher.lnk")
        } else {
            $false
        }
        return ($regExists -or $taskExists -or $startupExists)
    }
    return $false
}

function Resolve-DictSource {
    $scriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { $cacheDir }
    $repoRoot = Split-Path $scriptDir -Parent
    $localCandidates = @(
        (Join-Path $repoRoot "dist\zh-CN.json"),
        (Join-Path $scriptDir "dist\zh-CN.json"),
        $cachedDict
    )
    foreach ($cand in $localCandidates) {
        if ($cand -and (Test-Path -LiteralPath $cand)) {
            return $cand
        }
    }
    if (-not (Test-Path -LiteralPath $cacheDir)) {
        New-Item -ItemType Directory -Path $cacheDir -Force | Out-Null
    }
    if (Get-CdnFile -RelPath "dist/zh-CN.json" -Dest $cachedDict) {
        return $cachedDict
    }
    return $null
}

function Start-ClaudeWatcherService {
    $createdNew = $false
    $mutex = New-Object System.Threading.Mutex($true, "Local\ClaudeDesktopChineseWatcherMutex", [ref]$createdNew)
    if (-not $createdNew) {
        Write-Log "Another watcher instance is already running. Exiting duplicate instance." "INFO"
        return
    }

    try {
        Write-Log "Starting Claude Desktop background auto-healing service..." "INFO"

        $dictSource = Resolve-DictSource
        $cachedI18nPath = Find-ClaudeI18nFile
        if ($cachedI18nPath -and $dictSource) {
            try {
                $txt = [System.IO.File]::ReadAllText($cachedI18nPath, [System.Text.Encoding]::UTF8)
                if ((Get-CjkCount -Text $txt) -lt 500) {
                    Apply-ClaudePatch -TargetFile $cachedI18nPath -DictFile $dictSource | Out-Null
                }
            } catch {}
        }

        Write-Log "Claude Desktop Watcher active. Entering 10-second fast heartbeat loop..." "SUCCESS"

        $lastCheckedUtc = [DateTime]::MinValue
        $lastTargetLength = -1
        if ($cachedI18nPath -and (Test-Path -LiteralPath $cachedI18nPath)) {
            $initialItem = Get-Item -LiteralPath $cachedI18nPath -ErrorAction SilentlyContinue
            if ($initialItem) {
                $lastCheckedUtc = $initialItem.LastWriteTimeUtc
                $lastTargetLength = $initialItem.Length
            }
        }

        $tick = 0
        while ($true) {
            Start-Sleep -Seconds 10
            $tick++
            try {
                # Periodically re-discover (every 60s) or when cached path is missing to catch Store version switches
                if (-not $cachedI18nPath -or -not (Test-Path -LiteralPath $cachedI18nPath) -or ($tick % 6 -eq 0)) {
                    $discovered = Find-ClaudeI18nFile
                    if ($discovered -and ($discovered -ne $cachedI18nPath)) {
                        Write-Log "Detected new Claude installation path: $discovered" "WARN"
                        $cachedI18nPath = $discovered
                        $lastCheckedUtc = [DateTime]::MinValue
                        $lastTargetLength = -1
                    }
                }

                if ($cachedI18nPath -and (Test-Path -LiteralPath $cachedI18nPath)) {
                    $item = Get-Item -LiteralPath $cachedI18nPath -ErrorAction SilentlyContinue
                    if ($item -and (($item.LastWriteTimeUtc -ne $lastCheckedUtc) -or ($item.Length -ne $lastTargetLength))) {
                        $lastCheckedUtc = $item.LastWriteTimeUtc
                        $lastTargetLength = $item.Length

                        $txt = [System.IO.File]::ReadAllText($cachedI18nPath, [System.Text.Encoding]::UTF8)
                        if ((Get-CjkCount -Text $txt) -lt 500) {
                            if (-not $dictSource -or -not (Test-Path -LiteralPath $dictSource)) {
                                $dictSource = Resolve-DictSource
                            }
                            if ($dictSource) {
                                Write-Log "Official update detected in Claude ($cachedI18nPath)! Auto-healing..." "WARN"
                                Apply-ClaudePatch -TargetFile $cachedI18nPath -DictFile $dictSource | Out-Null
                                $newItem = Get-Item -LiteralPath $cachedI18nPath -ErrorAction SilentlyContinue
                                if ($newItem) {
                                    $lastCheckedUtc = $newItem.LastWriteTimeUtc
                                    $lastTargetLength = $newItem.Length
                                }
                            }
                        }
                    }
                }
            } catch {}
        }
    } finally {
        try {
            $mutex.ReleaseMutex()
            $mutex.Dispose()
        } catch {}
    }
}

# Parameter Dispatch
if ($RegisterTask -or $DaemonOn -or ($Daemon -eq "enable")) {
    Set-DaemonState -Action "enable" | Out-Null
    exit 0
}
if ($UnregisterTask -or $DaemonOff -or ($Daemon -eq "disable")) {
    Set-DaemonState -Action "disable" | Out-Null
    exit 0
}
if (($Daemon -eq "status") -or $Status) {
    $st = Set-DaemonState -Action "status"
    $statusLabel = if ($st) { "ENABLED" } else { "DISABLED" }
    Write-Host "Auto-Healing Daemon Status: $statusLabel"
    if ($st) { exit 0 } else { exit 1 }
}

$i18nFile = Find-ClaudeI18nFile
$dictSource = Resolve-DictSource

if ($Check) {
    $daemonActive = Set-DaemonState -Action "status"
    if ($Json) {
        $payload = @{
            i18nFile = $i18nFile
            dictSource = $dictSource
            daemonActive = $daemonActive
            healthy = ($null -ne $i18nFile -and $null -ne $dictSource)
        }
        Write-Output ($payload | ConvertTo-Json)
        if ($i18nFile) { exit 0 } else { exit 1 }
    }
    $i18nDisplay = if ($i18nFile) { $i18nFile } else { "NOT FOUND" }
    $dictDisplay = if ($dictSource) { $dictSource } else { "NOT FOUND" }
    $daemonDisplay = if ($daemonActive) { "ENABLED [OK]" } else { "DISABLED" }
    Write-Host "==========================================================" -ForegroundColor Cyan
    Write-Host "     Claude Desktop Chinese Patch Diagnostics             " -ForegroundColor Cyan
    Write-Host "==========================================================" -ForegroundColor Cyan
    Write-Host "  i18n File Location  : $i18nDisplay"
    Write-Host "  Dictionary Location : $dictDisplay"
    Write-Host "  Auto-Healing Daemon : $daemonDisplay"
    Write-Host "==========================================================" -ForegroundColor Cyan
    if ($i18nFile) { exit 0 } else { exit 1 }
}

if ($RunOnce) {
    if ($i18nFile -and $dictSource) {
        $res = Apply-ClaudePatch -TargetFile $i18nFile -DictFile $dictSource
        if ($res) { exit 0 } else { exit 1 }
    }
    exit 1
}

Start-ClaudeWatcherService
