# ============================================================
#  Claude Desktop Chinese Language Patch Uninstaller
#  Stops daemon, removes persistence, and restores en-US.json
# ============================================================

param(
    [Parameter(Mandatory=$false)][Alias("q")][switch]$Quiet,
    [Parameter(Mandatory=$false)][Alias("p")][string]$Path,
    [Parameter(Mandatory=$false)][switch]$PurgeCache
)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
[Console]::InputEncoding = [System.Text.Encoding]::UTF8
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$ErrorActionPreference = "Stop"

$repoOwner = "good9527"
$repoName = "Claude-Desktop-Chinese"
$PatchDir = Join-Path $env:LOCALAPPDATA "Claude-Chinese-Patch"
$BackupFile = Join-Path $PatchDir "en-US-original.json"
$regRunKey = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run"
$regRunName = "ClaudeDesktopChineseAutoHeal"
$taskName = "ClaudeDesktopChineseWatcher"

function Write-Step {
    param(
        [Parameter(Mandatory = $true)][string]$Message,
        [string]$Color = "Yellow"
    )
    if (-not $Quiet) {
        Write-Host ""
        Write-Host $Message -ForegroundColor $Color
    }
}

function Write-Info {
    param([string]$Message, [string]$Color = "Gray")
    if (-not $Quiet) {
        Write-Host $Message -ForegroundColor $Color
    }
}

function Test-IsAdmin {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]$identity
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Test-FileWritable {
    param([string]$FilePath)
    if (-not $FilePath -or -not (Test-Path -LiteralPath $FilePath)) { return $false }
    try {
        $fs = [System.IO.File]::Open($FilePath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite)
        $fs.Close()
        return $true
    } catch {
        return $false
    }
}

function Ensure-WritableFile {
    param([string]$FilePath)
    if (-not (Test-Path -LiteralPath $FilePath)) { return $false }
    if (Test-FileWritable -FilePath $FilePath) { return $true }
    try {
        & takeown.exe /F "$FilePath" /A 2>&1 | Out-Null
        & icacls.exe "$FilePath" /grant "*S-1-5-32-544:F" 2>&1 | Out-Null
        & icacls.exe "$FilePath" /grant "${env:USERNAME}:(F)" 2>&1 | Out-Null
        return (Test-FileWritable -FilePath $FilePath)
    } catch {
        return $false
    }
}

function Read-JsonDictionary {
    param([Parameter(Mandatory = $true)][string]$FilePath)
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

function Start-ElevatedSelf {
    if (Test-IsAdmin) { return }

    Write-Info "  Requesting administrator permission..." "Yellow"
    $fwd = New-Object System.Collections.Generic.List[string]
    if ($Quiet) { $fwd.Add("-Quiet") }
    if ($PurgeCache) { $fwd.Add("-PurgeCache") }
    if ($Path) { $fwd.Add("-Path `"$($Path.Replace('"', '\"'))`"") }
    $fwdStr = $fwd -join " "

    $tempDownloaded = $false
    $script = if ($PSCommandPath -and (Test-Path -LiteralPath $PSCommandPath)) {
        $PSCommandPath
    } else {
        $temp = Join-Path $env:TEMP "claude_zh_uninstall.ps1"
        $mirrors = @(
            "https://fastly.jsdelivr.net/gh/$repoOwner/$repoName@main/uninstall.ps1",
            "https://cdn.jsdelivr.net/gh/$repoOwner/$repoName@main/uninstall.ps1",
            "https://raw.githubusercontent.com/$repoOwner/$repoName/main/uninstall.ps1"
        )
        $ok = $false
        foreach ($url in $mirrors) {
            try {
                $wc = New-Object System.Net.WebClient
                $wc.Encoding = [System.Text.Encoding]::UTF8
                $wc.DownloadFile($url, $temp)
                if ((Test-Path -LiteralPath $temp) -and ((Get-Item -LiteralPath $temp).Length -gt 100)) {
                    $ok = $true
                    break
                }
            } catch {}
        }
        if (-not $ok) {
            throw "Failed to download elevated uninstaller script."
        }
        $tempDownloaded = $true
        $temp
    }

    try {
        $psArgs = "-NoProfile -ExecutionPolicy Bypass -Command `"& '$script' $fwdStr; `$ec = `$LASTEXITCODE; if (`$ec -eq `$null) { `$ec = 0 }; exit `$ec`""
        $proc = Start-Process -FilePath "powershell.exe" -ArgumentList $psArgs -Verb RunAs -PassThru
        $proc.WaitForExit()
        exit $proc.ExitCode
    } finally {
        if ($tempDownloaded) {
            Remove-Item -LiteralPath $script -Force -ErrorAction SilentlyContinue
        }
    }
}

function Find-ClaudeTarget {
    if ($Path -and (Test-Path -LiteralPath $Path)) {
        if ($Path -like "*en-US.json") {
            return @{ File = $Path; Exe = $null; Label = "Custom Path" }
        }
        $cand = Join-Path $Path "app\resources\ion-dist\i18n\en-US.json"
        if (Test-Path -LiteralPath $cand) {
            $exe = Join-Path $Path "app\Claude.exe"
            return @{ File = $cand; Exe = $exe; Label = "Custom Path" }
        }
        $found = Get-ChildItem -LiteralPath $Path -Filter "en-US.json" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($found) { return @{ File = $found.FullName; Exe = $null; Label = "Custom Path" } }
    }

    $appx = Get-AppxPackage -Name "*Claude*" -ErrorAction SilentlyContinue | Sort-Object Version -Descending | Select-Object -First 1
    if ($appx -and $appx.InstallLocation) {
        $cand = Join-Path $appx.InstallLocation "app\resources\ion-dist\i18n\en-US.json"
        if (Test-Path -LiteralPath $cand) {
            return @{ File = $cand; Exe = (Join-Path $appx.InstallLocation "app\Claude.exe"); Label = "Microsoft Store v$($appx.Version)" }
        }
        $found = Get-ChildItem -LiteralPath $appx.InstallLocation -Filter "en-US.json" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($found) {
            return @{ File = $found.FullName; Exe = (Join-Path $appx.InstallLocation "app\Claude.exe"); Label = "Microsoft Store v$($appx.Version)" }
        }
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
            if ($found) {
                $exeFound = Get-ChildItem -LiteralPath $dir -Filter "Claude.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
                return @{ File = $found.FullName; Exe = $(if ($exeFound) { $exeFound.FullName } else { $null }); Label = "Win32 Desktop" }
            }
        }
    }
    return $null
}

function Disable-AutoHealDaemon {
    try {
        $procs = Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
            $_.CommandLine -like "*watcher.ps1*" -and $_.ProcessId -ne $PID
        }
        foreach ($p in $procs) {
            Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue
        }
    } catch {}

    Remove-ItemProperty -Path $regRunKey -Name $regRunName -ErrorAction SilentlyContinue
    try { Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue } catch {}
    try {
        $startupDir = [Environment]::GetFolderPath('Startup')
        if ($startupDir -and (Test-Path -LiteralPath $startupDir)) {
            Remove-Item (Join-Path $startupDir "ClaudeDesktopChineseWatcher.lnk") -Force -ErrorAction SilentlyContinue
        }
    } catch {}
}

function Wait-ForExit {
    param([Parameter(Mandatory = $true)][string]$ProcessName)
    $running = Get-Process -Name $ProcessName -ErrorAction SilentlyContinue
    if (-not $running) { return }
    $running | Stop-Process -Force -ErrorAction SilentlyContinue
    for ($i = 1; $i -le 10; $i++) {
        Start-Sleep -Milliseconds 400
        if (-not (Get-Process -Name $ProcessName -ErrorAction SilentlyContinue)) {
            return
        }
    }
    throw "$ProcessName is still running. Please close it and run this script again."
}

function Replace-ProtectedFile {
    param(
        [Parameter(Mandatory = $true)][string]$Source,
        [Parameter(Mandatory = $true)][string]$Destination
    )
    Ensure-WritableFile -FilePath $Destination | Out-Null
    for ($i = 1; $i -le 5; $i++) {
        try {
            [System.IO.File]::Copy($Source, $Destination, $true)
            return
        } catch {
            if ($i -eq 5) { throw }
            Start-Sleep -Milliseconds (400 * $i)
        }
    }
}

Write-Info ""
Write-Info "==========================================" "Cyan"
Write-Info "  Claude Chinese Patch - Uninstall" "Cyan"
Write-Info "==========================================" "Cyan"

try {
    if (-not (Test-Path -LiteralPath $BackupFile)) {
        throw "Backup file was not found: $BackupFile. Run the installer once to create a backup, or reinstall Claude."
    }

    Write-Step "[1/5] Detecting Claude installation..."
    $target = Find-ClaudeTarget
    if (-not $target) {
        throw "Claude Desktop installation was not found."
    }
    $enUsFile = $target.File
    Write-Info "  Found: $($target.Label)" "Green"
    Write-Info "  Target: $enUsFile" "Gray"

    if (($enUsFile -like "*WindowsApps*") -or (-not (Test-FileWritable -FilePath $enUsFile))) {
        Start-ElevatedSelf
    }

    Write-Step "[2/5] Stopping auto-healing daemon..."
    Disable-AutoHealDaemon
    Write-Info "  Daemon stopped and autostart entries removed." "Green"

    Write-Step "[3/5] Closing Claude..."
    Wait-ForExit -ProcessName "Claude"
    Write-Info "  Done." "Green"

    Write-Step "[4/5] Restoring original English..."
    $backupData = Read-JsonDictionary -FilePath $BackupFile
    $backupKeyCount = $backupData.Count

    Replace-ProtectedFile -Source $BackupFile -Destination $enUsFile

    $verifyData = Read-JsonDictionary -FilePath $enUsFile
    $verifyKeyCount = $verifyData.Count
    if ($verifyKeyCount -ne $backupKeyCount) {
        throw "Verification failed: expected $backupKeyCount keys, found $verifyKeyCount."
    }
    Write-Info "  Restored and verified ($verifyKeyCount keys)." "Green"

    if ($PurgeCache -and (Test-Path -LiteralPath $PatchDir)) {
        Remove-Item -LiteralPath $PatchDir -Recurse -Force -ErrorAction SilentlyContinue
        Write-Info "  Cache directory purged." "Gray"
    }

    Write-Step "[5/5] Starting Claude..."
    if ($target.Exe -and (Test-Path -LiteralPath $target.Exe) -and -not $Quiet) {
        Start-Process -FilePath $target.Exe -ErrorAction SilentlyContinue
        Write-Info "  Claude started." "Green"
    } else {
        Write-Info "  Restore complete." "Green"
    }

    Write-Info ""
    Write-Info "==========================================" "Cyan"
    Write-Info "  Done! Claude restored to English." "Cyan"
    Write-Info "==========================================" "Cyan"
    Write-Info ""
} catch {
    Write-Host ""
    Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host ""
    if (-not $Quiet) {
        Read-Host "Press Enter to exit"
    }
    exit 1
}

if (-not $Quiet) {
    Read-Host "Press Enter to exit"
}
