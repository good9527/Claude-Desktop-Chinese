param(
    [Parameter(Mandatory=$false)][switch]$Check,
    [Parameter(Mandatory=$false)][switch]$Doctor,
    [Parameter(Mandatory=$false)][switch]$Restore,
    [Parameter(Mandatory=$false)][switch]$Daemon
)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
[Console]::InputEncoding = [System.Text.Encoding]::UTF8

$scriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Definition }
$installScript = Join-Path $scriptDir "install.ps1"

if ($Doctor)  { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installScript -Doctor; exit $LASTEXITCODE }
if ($Check)   { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installScript -Check; exit $LASTEXITCODE }
if ($Restore) { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installScript -Restore; exit $LASTEXITCODE }
if ($Daemon)  { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installScript -Daemon "enable"; exit $LASTEXITCODE }

function Show-Menu {
    Clear-Host
    Write-Host "======================================================================" -ForegroundColor Cyan
    Write-Host "          Claude Desktop 中文汉化管理面板 (Elite Toolkit)              " -ForegroundColor Yellow
    Write-Host "          永久自愈 · 零依赖原生注入 · 22,300+ 词条全量覆盖            " -ForegroundColor Green
    Write-Host "======================================================================" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "  1. [Install/Update] 一键安装 / 更新中文语言包 (Install Patch)" -ForegroundColor Green
    Write-Host "  2. [Doctor Check]   系统深度体检诊断 (100分制自愈诊断)" -ForegroundColor Cyan
    Write-Host "  3. [Check Status]   快速状态检测 (Quick Health Check)" -ForegroundColor Blue
    Write-Host "  4. [Toggle Daemon]  开启 / 关闭后台自动守护 (Auto-Healing Daemon)" -ForegroundColor Magenta
    Write-Host "  5. [Restore Backup] 一键恢复官方原版英文 (One-Click Rollback)" -ForegroundColor Yellow
    Write-Host "  6. [Exit]           退出控制台 (Exit)" -ForegroundColor Gray
    Write-Host ""
    Write-Host "======================================================================" -ForegroundColor Cyan
    $choice = Read-Host "请输入选项 [1-6]"

    switch ($choice) {
        "1" { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installScript; Pause }
        "2" { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installScript -Doctor; Pause }
        "3" { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installScript -Check; Pause }
        "4" {
            & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installScript -Daemon "status" | Out-Null
            $target = if ($LASTEXITCODE -eq 0) { "disable" } else { "enable" }
            & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installScript -Daemon $target
            Write-Host "守护状态已切换为: $target" -ForegroundColor Green
            Pause
        }
        "5" { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installScript -Restore; Pause }
        "6" { exit 0 }
        default { Show-Menu }
    }
    Show-Menu
}

Show-Menu
