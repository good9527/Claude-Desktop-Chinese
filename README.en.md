<p align="center">
  <img src=".github/assets/social-preview.svg" alt="Claude Desktop Chinese Localization" width="100%" />
</p>

<div align="center">

[简体中文](README.md) | **English**

# Anthropic Claude Desktop Chinese Localization & Self-Healing Patch
### ⚡ Windows Store ACL Penetration · 22,337 Keys (100% Coverage) · Auto-Healing Daemon · Zero-BOM Merge

[![Release](https://img.shields.io/github/v/release/good9527/Claude-Desktop-Chinese?style=flat-square&color=d97706&label=Release)](https://github.com/good9527/Claude-Desktop-Chinese/releases)
[![CI Build](https://img.shields.io/github/actions/workflow/status/good9527/Claude-Desktop-Chinese/ci.yml?style=flat-square&label=CI%20Build)](https://github.com/good9527/Claude-Desktop-Chinese/actions)
[![Tests](https://img.shields.io/badge/Tests-23%2F23%20Passed-38ef7d?style=flat-square)](https://github.com/good9527/Claude-Desktop-Chinese)
[![Coverage](https://img.shields.io/badge/Coverage-100%25%20(22337%20Keys)-f59e0b?style=flat-square)](https://github.com/good9527/Claude-Desktop-Chinese)
[![Platform](https://img.shields.io/badge/Platform-Windows%20(Win32%20%26%20MSIX)%20%7C%20macOS%20%7C%20Linux-blue?style=flat-square)](https://github.com/good9527/Claude-Desktop-Chinese)
[![License](https://img.shields.io/badge/License-MIT-a855f7?style=flat-square)](LICENSE)

**Zero-dependency Simplified Chinese (`zh-CN`) localization patch and permanent update-resilient auto-healing system for Anthropic Claude Desktop.**

[⚡ Quick Install](#quick-install) • [🆕 v2.0.0 Highlights](#whats-new) • [🧰 CLI Reference](#cli-reference) • [📋 Compatibility](#compatibility) • [🩺 Doctor Diagnostics](#doctor) • [🤖 FAQ](#faq)

</div>

---

<p align="center">
  <img src=".github/assets/showcase.svg" alt="Claude Desktop Chinese Localization Showcase" width="100%" />
</p>

<a id="whats-new"></a>
## 🆕 What's New in v2.0.0

- **4,933 Entries Re-translated & Audited**: Eliminated machine-translated fragments, recursive term bugs, ICU MessageFormat syntax errors, and React-Intl tag mismatches — reaching **22,337 keys** with **100.00% coverage** of the official desktop strings and **0 ICU AST errors**.
- **PowerShell 5.1 & 7+ Case-Sensitive Zero-BOM Engine**: Replaced PS 7-only syntax and case-insensitive `ConvertFrom-Json` with an ordinal case-sensitive dictionary engine outputting clean UTF-8 without BOM.
- **Smart On-Demand Elevation**: Win32 user-directory installs run silently with no UAC prompt; protected Microsoft Store (`WindowsApps`) installs trigger UAC once and forward all CLI flags cleanly.
- **Cross-Platform Auto-Healing Parity**: Windows triple-layer persistence (10s lightweight metadata loop + single-instance mutex), macOS `LaunchAgents` (60s interval), and Linux `systemd --user` timer / `cron` fallback.
- **23/23 Automated E2E Tests**: Full ICU AST validation, case-collision guards, regression pattern checks, and live Windows PowerShell 5.1 zero-BOM merge testing.

---

<a id="quick-install"></a>
## ⚡ Quick Install

### 🪟 Windows (PowerShell)

```powershell
irm https://fastly.jsdelivr.net/gh/good9527/Claude-Desktop-Chinese@main/install.ps1 | iex
```

### 🍎 macOS & 🐧 Linux (Terminal)

```bash
curl -fsSL https://fastly.jsdelivr.net/gh/good9527/Claude-Desktop-Chinese@main/install.sh | bash
```

### 📦 Offline / Air-Gapped Setup

1. Download `Claude-Desktop-Chinese-Universal-Offline.zip` from [Releases](https://github.com/good9527/Claude-Desktop-Chinese/releases).
2. Extract and run:
   - **Windows**: `install.bat`, or `powershell -ExecutionPolicy Bypass -File install.ps1 -Offline`
   - **macOS / Linux**: `bash install.sh --offline`

---

<a id="cli-reference"></a>
## 🧰 CLI Reference

| Action | Windows (`install.ps1`) | macOS / Linux (`install.sh`) |
|---|---|---|
| Install / Update localization | `-Install` (`-i`) | `--install` (`-i`) |
| 100-point system health doctor | `-Doctor` (`-doc`, `-diag`) | `--doctor` (`--diag`) |
| Status check / JSON schema output | `-Check -Json` (`-c -Json`) | `--check --json` (`-c --json`) |
| Auto-heal daemon control | `-Daemon enable\|disable\|status` | `--daemon enable\|disable\|status` |
| Offline mode (cached/local dict) | `-Offline` | `--offline` |
| Custom install or `en-US.json` path | `-Path "<path>"` (`-p`) | `--path "<path>"` (`-p`) |
| Quiet / non-interactive mode | `-Quiet` (`-q`, `-Silent`) | `--quiet` (`-q`, `--silent`) |
| Restore English & stop daemon | `-Restore` / `-Uninstall` (`-r` / `-u`) | `--restore` / `--uninstall` (`-r` / `-u`) |

---

<a id="compatibility"></a>
## 📋 Compatibility Matrix

| Distribution | Detection | Permission Handling | Auto-Healing Daemon |
|---|---|---|---|
| **Windows Store (MSIX)** | ✅ Auto-detected | ✅ On-demand UAC + `takeown`/`icacls` | ✅ Task Scheduler + Registry + Startup (10s) |
| **Windows Win32 Installer** | ✅ Auto-detected | ✅ Silent user-space write | ✅ Triple-layer daemon (10s) |
| **macOS (Apple Silicon / Intel)** | ✅ `install.sh` | ✅ Standard / `sudo` | ✅ `~/Library/LaunchAgents` (60s) |
| **Linux (Desktop standard paths)** | ✅ `install.sh` | ✅ Standard / `sudo` | ✅ `systemd --user` timer / `cron` |

> [!NOTE]
> This patch targets unpacked `ion-dist/i18n/en-US.json` language resources and never modifies MCP configs, prompts, or model output. If a future Claude Desktop release packages `en-US.json` inside an `.asar` archive on your system, please open an [Issue](https://github.com/good9527/Claude-Desktop-Chinese/issues) with your version and install layout.

---

<a id="doctor"></a>
## 🩺 Doctor Diagnostics

```powershell
# Windows
powershell -ExecutionPolicy Bypass -File install.ps1 -Doctor

# macOS / Linux
bash install.sh --doctor
```

Inspects OS/PowerShell compatibility, Claude target detection, JSON integrity & CJK coverage, ACL write permissions, all persistence layers, and multi-CDN mirror latencies.

---

<a id="faq"></a>
## 🤖 FAQ

- **Q: Why does Windows Store Claude prompt for UAC?**  
  Windows Store apps live in `C:\Program Files\WindowsApps`, protected by `TrustedInstaller`. The installer automatically requests UAC once when patching Store builds; standard Win32 installs require zero elevation.
- **Q: Will this break MCP servers, Cowork, or Artifacts?**  
  No. Only UI display strings in `en-US.json` are merged incrementally while preserving all unknown keys, ICU placeholders, and React-Intl tags.
- **Q: How do I restore the official English UI?**  
  Run `powershell -ExecutionPolicy Bypass -File install.ps1 -Restore` on Windows or `bash install.sh --restore` on macOS/Linux. Both stop the auto-heal daemon and restore your backed-up original `en-US.json`.

---

## ⚖️ Disclaimer

- This project is an open-source technical study for personal learning and accessibility.
- All original UI text and trademarks remain the property of Anthropic.
