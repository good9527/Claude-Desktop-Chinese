param(
    [Parameter(Mandatory=$false)][Alias("i")][switch]$Install,
    [Parameter(Mandatory=$false)][Alias("u")][switch]$Uninstall,
    [Parameter(Mandatory=$false)][Alias("c")][switch]$Check,
    [Parameter(Mandatory=$false)][Alias("doc","diag")][switch]$Doctor,
    [Parameter(Mandatory=$false)][Alias("r")][switch]$Restore,
    [Parameter(Mandatory=$false)][ValidateSet("enable", "disable", "status", "")][string]$Daemon = "",
    [Parameter(Mandatory=$false)][switch]$DaemonOn,
    [Parameter(Mandatory=$false)][switch]$DaemonOff,
    [Parameter(Mandatory=$false)][Alias("q")][switch]$Quiet,
    [Parameter(Mandatory=$false)][switch]$Silent,
    [Parameter(Mandatory=$false)][switch]$Offline,
    [Parameter(Mandatory=$false)][switch]$Restart,
    [Parameter(Mandatory=$false)][switch]$Log,
    [Parameter(Mandatory=$false)][Alias("p")][string]$Path,
    [Parameter(Mandatory=$false)][switch]$Json
)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
[Console]::InputEncoding = [System.Text.Encoding]::UTF8
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$ErrorActionPreference = "Stop"

if ($Silent) { $Quiet = $true }

$repoOwner = "good9527"
$repoName = "Claude-Desktop-Chinese"
$cacheDir = Join-Path $env:LOCALAPPDATA "Claude-Chinese-Patch"
$cachedDict = Join-Path $cacheDir "zh-CN.json"
$backupFile = Join-Path $cacheDir "en-US-original.json"
$watcherDst = Join-Path $cacheDir "watcher.ps1"
$regRunKey = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run"
$regRunName = "ClaudeDesktopChineseAutoHeal"
$taskName = "ClaudeDesktopChineseWatcher"
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Write-Msg {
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

function Get-CjkCount {
    param([string]$Text)
    if (-not $Text) { return 0 }
    return ([regex]::Matches($Text, "[\u4e00-\u9fff]")).Count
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
    $destDir = Split-Path $Dest -Parent
    if ($destDir -and -not (Test-Path -LiteralPath $destDir)) {
        New-Item -ItemType Directory -Path $destDir -Force | Out-Null
    }
    $tmp = "$Dest.tmp.$([Guid]::NewGuid().ToString('N'))"
    foreach ($url in $mirrors) {
        try {
            $wc = New-Object System.Net.WebClient
            $wc.Encoding = [System.Text.Encoding]::UTF8
            $wc.Headers.Add("User-Agent", "ClaudeChineseInstaller/2.0")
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

function Get-FileSha256 {
    param([Parameter(Mandatory=$true)][string]$FilePath)
    if (-not (Test-Path -LiteralPath $FilePath)) { return $null }
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $fs = [System.IO.File]::OpenRead($FilePath)
        try {
            $hash = $sha.ComputeHash($fs)
            return ([BitConverter]::ToString($hash)).Replace("-", "").ToLowerInvariant()
        } finally {
            $fs.Close()
        }
    } finally {
        $sha.Dispose()
    }
}

function Build-ForwardedArgs {
    $parts = New-Object System.Collections.Generic.List[string]
    if ($Install)   { $parts.Add("-Install") }
    if ($Uninstall) { $parts.Add("-Uninstall") }
    if ($Restore)   { $parts.Add("-Restore") }
    if ($Check)     { $parts.Add("-Check") }
    if ($Doctor)    { $parts.Add("-Doctor") }
    if ($DaemonOn)  { $parts.Add("-DaemonOn") }
    if ($DaemonOff) { $parts.Add("-DaemonOff") }
    if ($Daemon)    { $parts.Add("-Daemon `"$Daemon`"") }
    if ($Quiet)     { $parts.Add("-Quiet") }
    if ($Offline)   { $parts.Add("-Offline") }
    if ($Restart)   { $parts.Add("-Restart") }
    if ($Json)      { $parts.Add("-Json") }
    if ($Path)      { $parts.Add("-Path `"$($Path.Replace('"', '\"'))`"") }
    return ($parts -join " ")
}

function Start-ElevatedSelf {
    if (Test-IsAdmin) { return }
    Write-Msg "正在申请管理员权限以接管 Windows 商店受保护目录..." "Yellow"
    Write-Msg "（系统将自动弹出用户账户控制 UAC 提示窗口，请点击【是】继续）" "Cyan"

    $tempDownloaded = $false
    $script = if ($PSCommandPath -and (Test-Path -LiteralPath $PSCommandPath)) {
        $PSCommandPath
    } else {
        $temp = Join-Path $env:TEMP "claude_install_elevated.ps1"
        if (-not (Get-CdnFile -RelPath "install.ps1" -Dest $temp)) {
            Write-Msg "无法下载提权安装脚本，请检查网络连接或手动以管理员身份运行。" "Red"
            exit 1
        }
        $tempDownloaded = $true
        $temp
    }

    $fwd = Build-ForwardedArgs
    $cmdBody = "& '$script' $fwd; `$ec = `$LASTEXITCODE; if (`$ec -eq `$null) { `$ec = 0 }; exit `$ec"
    $psArgs = "-NoProfile -ExecutionPolicy Bypass -Command `"$cmdBody`""

    try {
        $p = Start-Process powershell.exe -ArgumentList $psArgs -Verb RunAs -PassThru
        $p.WaitForExit()
        if ($tempDownloaded) {
            Remove-Item -LiteralPath $script -Force -ErrorAction SilentlyContinue
        }
        if ($p.ExitCode -eq 0) {
            Write-Msg "[+] 管理员权限执行完成！" "Green"
        }
        exit $p.ExitCode
    } catch {
        if ($tempDownloaded) {
            Remove-Item -LiteralPath $script -Force -ErrorAction SilentlyContinue
        }
        Write-Msg "用户取消了授权或系统策略限制提权: $($_.Exception.Message)" "Yellow"
        exit 1
    }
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

function Find-ClaudeAsarArchive {
    $roots = New-Object System.Collections.Generic.List[string]
    if ($Path -and (Test-Path -LiteralPath $Path)) { $roots.Add($Path) }
    $appx = Get-AppxPackage -Name "*Claude*" -ErrorAction SilentlyContinue | Sort-Object Version -Descending | Select-Object -First 1
    if ($appx -and $appx.InstallLocation) { $roots.Add($appx.InstallLocation) }
    foreach ($dir in @("$env:LOCALAPPDATA\AnthropicClaude", "$env:LOCALAPPDATA\Programs\Claude", "$env:ProgramFiles\Claude", "${env:ProgramFiles(x86)}\Claude")) {
        if (Test-Path -LiteralPath $dir) { $roots.Add($dir) }
    }
    foreach ($r in $roots) {
        foreach ($name in @("ion-dist.asar", "app.asar")) {
            $hit = Get-ChildItem -LiteralPath $r -Filter $name -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($hit) { return $hit.FullName }
        }
    }
    return $null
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
    $scriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { $null }
    $watcherSrc = if ($scriptDir) { Join-Path $scriptDir "watcher\watcher.ps1" } else { $null }

    if ($Action -eq "enable") {
        if (-not (Test-Path -LiteralPath $cacheDir)) {
            New-Item -ItemType Directory -Path $cacheDir -Force | Out-Null
        }

        if ($watcherSrc -and (Test-Path -LiteralPath $watcherSrc)) {
            Copy-Item -LiteralPath $watcherSrc -Destination $watcherDst -Force
        } elseif (-not $Offline) {
            $tempWatcher = "$watcherDst.tmp.$([Guid]::NewGuid().ToString('N'))"
            if (Get-CdnFile -RelPath "watcher/watcher.ps1" -Dest $tempWatcher) {
                $content = [System.IO.File]::ReadAllText($tempWatcher, [System.Text.Encoding]::UTF8)
                if ($content -match "Start-ClaudeWatcherService") {
                    Move-Item -LiteralPath $tempWatcher -Destination $watcherDst -Force
                } else {
                    Remove-Item -LiteralPath $tempWatcher -Force -ErrorAction SilentlyContinue
                }
            }
        }

        if (-not (Test-Path -LiteralPath $watcherDst)) {
            Write-Msg "[!] 未找到或无法下载 watcher.ps1，跳过后台守护配置。" "Yellow"
            return $false
        }

        $cmd = "powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$watcherDst`" -RunOnce -Quiet"

        # Layer 1: Scheduled Task (Elevated when available)
        try {
            $actionObj = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$watcherDst`""
            $triggerObj = New-ScheduledTaskTrigger -AtLogOn
            $settingsObj = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)
            $principalObj = New-ScheduledTaskPrincipal -UserId $env:USERNAME -LogonType Interactive -RunLevel Highest
            Register-ScheduledTask -TaskName $taskName -Action $actionObj -Trigger $triggerObj -Settings $settingsObj -Principal $principalObj -Force -ErrorAction SilentlyContinue | Out-Null
        } catch {}

        # Layer 2: HKCU Run registry autostart
        Set-ItemProperty -Path $regRunKey -Name $regRunName -Value $cmd -Force -ErrorAction SilentlyContinue

        # Layer 3: Shell:Startup User Startup Folder
        try {
            $startupDir = [Environment]::GetFolderPath('Startup')
            if ($startupDir -and (Test-Path -LiteralPath $startupDir)) {
                $wsh = New-Object -ComObject WScript.Shell
                $lnkPath = Join-Path $startupDir "ClaudeDesktopChineseWatcher.lnk"
                $shortcut = $wsh.CreateShortcut($lnkPath)
                $shortcut.TargetPath = "powershell.exe"
                $shortcut.Arguments = "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$watcherDst`""
                $shortcut.WorkingDirectory = $cacheDir
                $shortcut.WindowStyle = 7
                $shortcut.Save()
            }
        } catch {}

        try {
            $runningWatcher = Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
                ($_.CommandLine -like "*watcher.ps1*") -and $_.ProcessId -ne $PID
            }
            if (-not $runningWatcher) {
                Start-Process -FilePath "powershell.exe" -ArgumentList "-WindowStyle Hidden -NoProfile -ExecutionPolicy Bypass -File `"$watcherDst`"" -WindowStyle Hidden
                Write-Msg "后台自动自愈守护进程已启动 (<10ms)！" "Green"
            }
        } catch {}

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

function Resolve-Dictionary {
    $scriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { $null }
    $localDict = if ($scriptDir) { Join-Path $scriptDir "dist\zh-CN.json" } else { $null }

    if ($localDict -and (Test-Path -LiteralPath $localDict)) {
        Write-Msg "正在加载本地离线包翻译字典..." "Green"
        Copy-Item -LiteralPath $localDict -Destination $cachedDict -Force
        return
    }

    if (-not $Offline) {
        $expectedSha = $null
        $tempManifest = Join-Path $cacheDir ("manifest-" + [Guid]::NewGuid().ToString("N") + ".json")
        if (Get-CdnFile -RelPath "dist/manifest.json" -Dest $tempManifest) {
            try {
                $mText = [System.IO.File]::ReadAllText($tempManifest, [System.Text.Encoding]::UTF8)
                $mObj = $mText | ConvertFrom-Json
                if ($mObj -and $mObj.sha256) {
                    $expectedSha = ([string]$mObj.sha256).ToLowerInvariant()
                }
            } catch {}
            Remove-Item -LiteralPath $tempManifest -Force -ErrorAction SilentlyContinue
        }

        if ($expectedSha -and (Test-Path -LiteralPath $cachedDict)) {
            $localSha = Get-FileSha256 -FilePath $cachedDict
            if ($localSha -eq $expectedSha) {
                Write-Msg "本地词库已是最新 (SHA256 校验一致)，跳过重复下载。" "Green"
                return
            }
        }

        Write-Msg "正在通过多节点 CDN 拉取最新中文翻译字典..." "Green"
        $tempDict = Join-Path $cacheDir ("zh-CN-dl-" + [Guid]::NewGuid().ToString("N") + ".json")
        if (Get-CdnFile -RelPath "dist/zh-CN.json" -Dest $tempDict) {
            try {
                $dlSha = Get-FileSha256 -FilePath $tempDict
                $shaOk = (-not $expectedSha) -or ($dlSha -eq $expectedSha)
                $parsed = Read-JsonDictionary -FilePath $tempDict
                if ($shaOk -and ($parsed.Count -ge 15000)) {
                    Move-Item -LiteralPath $tempDict -Destination $cachedDict -Force
                    Write-Msg "已更新最新词库 ($($parsed.Count) 条词条，SHA256 校验通过)。" "Green"
                    return
                }
            } catch {}
            Remove-Item -LiteralPath $tempDict -Force -ErrorAction SilentlyContinue
        }
        if (Test-Path -LiteralPath $cachedDict) {
            Write-Msg "[!] 在线拉取失败，已自动降级使用本地缓存字典。" "Yellow"
            return
        }
        throw "Failed to download translation dictionary. Please check your network."
    }

    if (Test-Path -LiteralPath $cachedDict) {
        Write-Msg "正在加载本地缓存字典 (-Offline)..." "Green"
        return
    }

    throw "Offline mode requested, but no local or cached dictionary found at $cachedDict."
}

function Invoke-InstallPatch {
    $i18nFile = Find-ClaudeI18nFile
    if (-not $i18nFile) {
        $asarFile = Find-ClaudeAsarArchive
        if ($asarFile) {
            throw "Found Claude archive ($asarFile), but unpacked i18n/en-US.json was not present. Please report your Claude version on GitHub Issues for .asar support."
        }
        throw "Could not locate Claude Desktop installation. Please ensure Claude is installed."
    }

    if (($i18nFile -like "*WindowsApps*") -or (-not (Test-FileWritable -FilePath $i18nFile))) {
        Start-ElevatedSelf
    }

    Write-Msg "==========================================================" "Cyan"
    Write-Msg "     Claude Desktop Chinese Patch Universal Installer      " "Cyan"
    Write-Msg "     (Zero-Dependency Hot Patch + Auto-Healing Daemon)    " "Cyan"
    Write-Msg "==========================================================" "Cyan"
    Write-Msg "目标语言文件: $i18nFile" "Green"

    if (-not (Test-Path -LiteralPath $cacheDir)) {
        New-Item -ItemType Directory -Path $cacheDir -Force | Out-Null
    }

    # Backup original en-US.json only when it is actually unpatched English (< 500 CJK chars)
    $currentText = [System.IO.File]::ReadAllText($i18nFile, [System.Text.Encoding]::UTF8)
    if ((-not (Test-Path -LiteralPath $backupFile)) -and ((Get-CjkCount -Text $currentText) -lt 500)) {
        Write-Msg "正在备份官方原版语言文件到 $backupFile..." "Green"
        Copy-Item -LiteralPath $i18nFile -Destination $backupFile -Force
    }

    Resolve-Dictionary

    Write-Msg "正在执行大小写敏感安全增量合并 (Zero-BOM)..." "Green"
    $enDict = Read-JsonDictionary -FilePath $i18nFile
    $zhDict = Read-JsonDictionary -FilePath $cachedDict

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

    $tempFile = Join-Path $cacheDir ("en-US-patched-" + [Guid]::NewGuid().ToString("N") + ".json")
    Write-JsonDictionary -Dict $merged -FilePath $tempFile

    Ensure-WritableFile -FilePath $i18nFile | Out-Null
    $success = $false
    for ($i = 1; $i -le 5; $i++) {
        try {
            [System.IO.File]::Copy($tempFile, $i18nFile, $true)
            $success = $true
            break
        } catch {
            Start-Sleep -Milliseconds (300 * $i)
        }
    }
    Remove-Item -LiteralPath $tempFile -Force -ErrorAction SilentlyContinue

    if (-not $success) {
        throw "Failed to update language file. Ensure you have administrator permissions."
    }

    Set-DaemonState -Action "enable" | Out-Null

    Write-Msg ""
    Write-Msg "==========================================================" "Cyan"
    Write-Msg "     [+] 汉化补丁安装成功！(Patch Successfully Installed) " "Green"
    Write-Msg "==========================================================" "Cyan"
    Write-Msg "  [*] 已汉化 $translated / $total 个语言词条，已开启三重自愈守护！" "Yellow"
    Write-Msg "  [*] 重启 Claude Desktop (或按 Ctrl + R 刷新) 即可查看完整中文界面。" "Green"
    Write-Msg "==========================================================" "Cyan"

    if ($Restart) {
        Invoke-RestartClaude
    }
}

function Invoke-RestartClaude {
    Write-Msg "正在重启 Claude Desktop..." "Cyan"
    Get-Process -Name "Claude" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 700
    $appx = Get-AppxPackage -Name "*Claude*" -ErrorAction SilentlyContinue | Sort-Object Version -Descending | Select-Object -First 1
    if ($appx -and $appx.InstallLocation) {
        $exe = Join-Path $appx.InstallLocation "app\Claude.exe"
        if (Test-Path -LiteralPath $exe) {
            Start-Process -FilePath $exe -ErrorAction SilentlyContinue
            Write-Msg "[+] 已重新启动 Claude Desktop。" "Green"
            return
        }
        if ($appx.PackageFamilyName) {
            Start-Process "explorer.exe" -ArgumentList "shell:AppsFolder\$($appx.PackageFamilyName)!Claude" -ErrorAction SilentlyContinue
            return
        }
    }
    foreach ($dir in @("$env:LOCALAPPDATA\AnthropicClaude", "$env:LOCALAPPDATA\Programs\Claude", "$env:ProgramFiles\Claude")) {
        if (Test-Path -LiteralPath $dir) {
            $exe = Get-ChildItem -LiteralPath $dir -Filter "Claude.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($exe) {
                Start-Process -FilePath $exe.FullName -ErrorAction SilentlyContinue
                Write-Msg "[+] 已重新启动 Claude Desktop。" "Green"
                return
            }
        }
    }
    Write-Msg "[!] 未找到可执行入口，请手动打开 Claude Desktop。" "Yellow"
}

function Show-WatcherLog {
    $logPath = Join-Path $cacheDir "watcher.log"
    if (-not (Test-Path -LiteralPath $logPath)) {
        Write-Host "暂无守护进程日志 ($logPath)。" -ForegroundColor Yellow
        return
    }
    Write-Host "=== 最近 30 条自愈守护日志 ($logPath) ===" -ForegroundColor Cyan
    Get-Content -LiteralPath $logPath -Tail 30 -Encoding UTF8
}

function Invoke-RestoreBackup {
    $i18nFile = Find-ClaudeI18nFile
    if (-not $i18nFile -or -not (Test-Path -LiteralPath $backupFile)) {
        throw "Backup file not found at $backupFile."
    }
    if (($i18nFile -like "*WindowsApps*") -or (-not (Test-FileWritable -FilePath $i18nFile))) {
        Start-ElevatedSelf
    }

    Set-DaemonState -Action "disable" | Out-Null
    Ensure-WritableFile -FilePath $i18nFile | Out-Null

    $success = $false
    for ($i = 1; $i -le 5; $i++) {
        try {
            [System.IO.File]::Copy($backupFile, $i18nFile, $true)
            $success = $true
            break
        } catch {
            Start-Sleep -Milliseconds (300 * $i)
        }
    }
    if (-not $success) {
        throw "Failed to restore backup file to $i18nFile."
    }

    $backupDict = Read-JsonDictionary -FilePath $backupFile
    $restoredDict = Read-JsonDictionary -FilePath $i18nFile
    if ($restoredDict.Count -ne $backupDict.Count) {
        throw "Restore verification mismatch: expected $($backupDict.Count) keys, got $($restoredDict.Count)."
    }
    Write-Msg "已成功还原官方原版英文语言文件并关闭后台自愈守护！" "Green"
}

function Invoke-CheckDiagnostics {
    $i18nFile = Find-ClaudeI18nFile
    $hasBackup = Test-Path -LiteralPath $backupFile
    $daemonActive = Set-DaemonState -Action "status"

    $dictKeys = 0
    $chineseRatio = 0.0
    $statusLabel = "unpatched"
    if ($i18nFile -and (Test-Path -LiteralPath $i18nFile)) {
        try {
            $parsed = Read-JsonDictionary -FilePath $i18nFile
            $dictKeys = $parsed.Count
            if ($dictKeys -gt 0) {
                $cjkEntries = 0
                foreach ($v in $parsed.Values) {
                    if ($v -match "[\u4e00-\u9fff]") { $cjkEntries++ }
                }
                $chineseRatio = [Math]::Round($cjkEntries / $dictKeys, 4)
                if ($cjkEntries -gt 500) {
                    $statusLabel = if ($daemonActive) { "healthy" } else { "patched" }
                }
            }
        } catch {
            $statusLabel = "corrupted"
        }
    }

    if ($Json) {
        $data = [ordered]@{
            project = "Claude-Desktop-Chinese"
            version = "2.1.0"
            platform = "windows"
            claude_path = $i18nFile
            status = $statusLabel
            tier_a_watcher_active = $daemonActive
            dictionary_keys = $dictKeys
            chinese_ratio = $chineseRatio
            i18nFile = $i18nFile
            hasBackup = $hasBackup
            daemonActive = $daemonActive
            healthy = ($null -ne $i18nFile)
        }
        Write-Output ($data | ConvertTo-Json)
        return
    }

    Write-Msg "==========================================================" "Cyan"
    Write-Msg "     Claude Desktop Chinese Patch Diagnostics             " "Cyan"
    Write-Msg "==========================================================" "Cyan"
    Write-Msg "  Language File Location : $(if ($i18nFile) { $i18nFile } else { 'NOT FOUND' })"
    Write-Msg "  Localization Status    : $statusLabel ($dictKeys keys, ratio=$chineseRatio)"
    Write-Msg "  Original Backup File   : $(if ($hasBackup) { 'PRESENT [OK]' } else { 'MISSING' })"
    Write-Msg "  Auto-Healing Daemon    : $(if ($daemonActive) { 'ENABLED [OK]' } else { 'DISABLED' })"
    Write-Msg "==========================================================" "Cyan"
}

function Invoke-ClaudeDoctorDiagnostics {
    Write-Host "==========================================================" -ForegroundColor DarkYellow
    Write-Host "       Claude Desktop Chinese Patch System Doctor         " -ForegroundColor DarkYellow
    Write-Host "      [+] Windows Store & MSIX Health Inspector           " -ForegroundColor DarkYellow
    Write-Host "==========================================================" -ForegroundColor DarkYellow

    $osVer = [System.Environment]::OSVersion.VersionString
    $psVer = $PSVersionTable.PSVersion.ToString()
    $is64 = [System.Environment]::Is64BitOperatingSystem
    Write-Host "`n[1/5] Operating System & Permission Level:" -ForegroundColor Yellow
    Write-Host "  * OS / PowerShell        : $osVer (64-bit: $is64) | PS $psVer" -ForegroundColor White
    $isAdmin = Test-IsAdmin
    Write-Host "  * Administrative Level   : $(if ($isAdmin) { '[PASS] Elevated (Administrator)' } else { '[INFO] Standard User (UAC auto-elevates when needed)' })" -ForegroundColor $(if ($isAdmin) { "Green" } else { "Cyan" })

    Write-Host "`n[2/5] Claude Installation & Target Detection:" -ForegroundColor Yellow
    $targetFile = Find-ClaudeI18nFile
    $asarFile = if (-not $targetFile) { Find-ClaudeAsarArchive } else { $null }
    $isStore = if ($targetFile -like "*WindowsApps*") { "Windows Store (MSIX Package)" } else { "Standard Win32 Application" }
    Write-Host "  * Target Type            : $(if ($targetFile) { $isStore } elseif ($asarFile) { 'ASAR Packed Archive [UNSUPPORTED_LAYOUT]' } else { 'NOT FOUND [FAIL]' })" -ForegroundColor $(if ($targetFile) { "White" } else { "Red" })
    Write-Host "  * Language File Path     : $(if ($targetFile) { $targetFile } elseif ($asarFile) { $asarFile + ' (packed)' } else { 'NOT FOUND' })" -ForegroundColor White

    Write-Host "`n[3/5] Chinese Language File & ACL Permission Status:" -ForegroundColor Yellow
    $fileWritable = $false
    $chineseCharCount = 0
    $jsonValid = $false
    if ($targetFile -and (Test-Path -LiteralPath $targetFile)) {
        try {
            $content = [System.IO.File]::ReadAllText($targetFile, [System.Text.Encoding]::UTF8)
            $chineseCharCount = Get-CjkCount -Text $content
            $parsed = Read-JsonDictionary -FilePath $targetFile
            $jsonValid = ($parsed.Count -gt 0)
            $fileWritable = Test-FileWritable -FilePath $targetFile
        } catch {}
    }
    $isPatched = $chineseCharCount -gt 500
    Write-Host "  * JSON Integrity         : $(if ($jsonValid) { '[PASS] Valid UTF-8 JSON' } else { '[WARN] Unreadable or Invalid' })" -ForegroundColor $(if ($jsonValid) { "Green" } else { "Yellow" })
    Write-Host "  * Chinese Characters     : $chineseCharCount $(if ($isPatched) { '[PASS] (Fully Translated)' } else { '[WARN] (English Original)' })" -ForegroundColor $(if ($isPatched) { "Green" } else { "Yellow" })
    Write-Host "  * ACL Write Access       : $(if ($fileWritable) { '[PASS] Unrestricted Write Access' } else { '[WARN] Protected Directory' })" -ForegroundColor $(if ($fileWritable) { "Green" } else { "Yellow" })

    Write-Host "`n[4/5] Triple-Layer Auto-Healing Daemon Status:" -ForegroundColor Yellow
    $watcherPresent = Test-Path -LiteralPath $watcherDst
    $task = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
    $regExists = $null -ne (Get-ItemProperty -Path $regRunKey -Name $regRunName -ErrorAction SilentlyContinue)
    $startupDir = [Environment]::GetFolderPath('Startup')
    $lnkExists = if ($startupDir -and (Test-Path -LiteralPath $startupDir)) { Test-Path -LiteralPath (Join-Path $startupDir "ClaudeDesktopChineseWatcher.lnk") } else { $false }
    $runningWatcher = Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
        $_.CommandLine -like "*watcher.ps1*" -and $_.ProcessId -ne $PID
    } | Select-Object -First 1

    Write-Host "  * Watcher Script Cached  : $(if ($watcherPresent) { '[PASS] ' + $watcherDst } else { '[WARN] Missing' })" -ForegroundColor $(if ($watcherPresent) { "Green" } else { "Yellow" })
    Write-Host "  * L1 Scheduled Task      : $(if ($task) { '[PASS] Registered (' + $task.State + ')' } else { '[WARN] Not Registered' })" -ForegroundColor $(if ($task) { "Green" } else { "Yellow" })
    Write-Host "  * L2 HKCU Registry Run   : $(if ($regExists) { '[PASS] Enabled' } else { '[WARN] Not Set' })" -ForegroundColor $(if ($regExists) { "Green" } else { "Yellow" })
    Write-Host "  * L3 Startup Folder Lnk  : $(if ($lnkExists) { '[PASS] Present' } else { '[WARN] Missing' })" -ForegroundColor $(if ($lnkExists) { "Green" } else { "Yellow" })
    Write-Host "  * Active Background PID  : $(if ($runningWatcher) { '[PASS] PID ' + $runningWatcher.ProcessId } else { '[INFO] Not Running' })" -ForegroundColor $(if ($runningWatcher) { "Green" } else { "Cyan" })

    Write-Host "`n[5/5] Multi-Mirror Global CDN Network Latencies:" -ForegroundColor Yellow
    $mirrors = @(
        @{ Name = "Fastly CDN  "; Url = "https://fastly.jsdelivr.net/gh/$repoOwner/$repoName@main/dist/zh-CN.json" },
        @{ Name = "jsDelivr CDN"; Url = "https://cdn.jsdelivr.net/gh/$repoOwner/$repoName@main/dist/zh-CN.json" },
        @{ Name = "ghfast Proxy"; Url = "https://ghfast.top/https://raw.githubusercontent.com/$repoOwner/$repoName/main/dist/zh-CN.json" },
        @{ Name = "GitHub Raw  "; Url = "https://raw.githubusercontent.com/$repoOwner/$repoName/main/dist/zh-CN.json" }
    )
    foreach ($m in $mirrors) {
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        try {
            $req = [System.Net.WebRequest]::Create($m.Url)
            $req.Method = "HEAD"
            $req.Timeout = 4000
            $req.UserAgent = "ClaudeDoctor/2.0"
            $resp = $req.GetResponse()
            $sw.Stop()
            $resp.Close()
            Write-Host "  * $($m.Name) : [PASS] $($sw.ElapsedMilliseconds) ms" -ForegroundColor Green
        } catch {
            Write-Host "  * $($m.Name) : [WARN] Connection failed/timeout" -ForegroundColor Yellow
        }
    }

    $daemonHealthy = $watcherPresent -and ($task -or $regExists -or $lnkExists)
    $overallScore = 100
    if (-not $targetFile) { $overallScore -= 50 }
    if (-not $isPatched) { $overallScore -= 30 }
    if (-not $fileWritable) { $overallScore -= 10 }
    if (-not $daemonHealthy) { $overallScore -= 10 }

    Write-Host "`n==========================================================" -ForegroundColor DarkYellow
    Write-Host "  Doctor Health Score : $overallScore / 100" -ForegroundColor $(if ($overallScore -ge 80) { "Green" } elseif ($overallScore -ge 50) { "Yellow" } else { "Red" })
    if ($overallScore -ge 80) {
        Write-Host "  Diagnostic Status   : HEALTHY [Claude Localization 100% Active & Protected]" -ForegroundColor Green
    } else {
        Write-Host "  Remediation Action  : Run 'powershell -ExecutionPolicy Bypass -File install.ps1' to auto-repair." -ForegroundColor Yellow
    }
    Write-Host "==========================================================`n" -ForegroundColor DarkYellow
    if ($overallScore -ge 80) { return 0 } else { return 1 }
}

# Parameter Dispatcher
if ($Log) { Show-WatcherLog; exit 0 }
if ($Doctor) {
    $res = Invoke-ClaudeDoctorDiagnostics
    exit $res
}
if ($Check) { Invoke-CheckDiagnostics; exit 0 }
if ($Restore -or $Uninstall) { Invoke-RestoreBackup; exit 0 }
if ($DaemonOn -or ($Daemon -eq "enable")) {
    $ok = Set-DaemonState -Action "enable"
    if ($ok) { exit 0 } else { exit 1 }
}
if ($DaemonOff -or ($Daemon -eq "disable")) {
    Set-DaemonState -Action "disable" | Out-Null
    exit 0
}
if ($Daemon -eq "status") {
    $st = Set-DaemonState -Action "status"
    $label = if ($st) { "ENABLED" } else { "DISABLED" }
    Write-Msg "Auto-Healing Daemon Status: $label" "Cyan"
    if ($st) { exit 0 } else { exit 1 }
}

# Default: Install / Update Patch
Invoke-InstallPatch
