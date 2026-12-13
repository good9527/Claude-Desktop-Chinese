<p align="center">
  <img src=".github/assets/social-preview.svg" alt="Claude Desktop Chinese Localization" width="100%" />
</p>

<div align="center">

[简体中文](README.md) · **English**

# Anthropic Claude Desktop Chinese Localization & Self-Healing Patch
### Windows Store ACL Penetration · 63,452 Keys (100% Coverage) · Auto-Healing Daemon · Zero-BOM Merge

[![Release](https://img.shields.io/github/v/release/good9527/Claude-Desktop-Chinese?style=flat-square&color=d97706&labelColor=18181b&label=Release)](https://github.com/good9527/Claude-Desktop-Chinese/releases)
[![CI Build](https://img.shields.io/github/actions/workflow/status/good9527/Claude-Desktop-Chinese/ci.yml?style=flat-square&labelColor=18181b&label=CI)](https://github.com/good9527/Claude-Desktop-Chinese/actions)
[![Tests](https://img.shields.io/badge/Tests-30%2F30_Passed-16a34a?style=flat-square&labelColor=18181b)](https://github.com/good9527/Claude-Desktop-Chinese)
[![Coverage](https://img.shields.io/badge/Coverage-100%25_(63452_Keys)-d97706?style=flat-square&labelColor=18181b)](https://github.com/good9527/Claude-Desktop-Chinese)
[![Platform](https://img.shields.io/badge/Platform-Windows_%C2%B7_macOS_%C2%B7_Linux-27272a?style=flat-square&labelColor=18181b)](https://github.com/good9527/Claude-Desktop-Chinese)
[![License](https://img.shields.io/badge/License-MIT-27272a?style=flat-square&labelColor=18181b)](LICENSE)

**Zero-dependency Simplified Chinese (`zh-CN`) localization patch and update-resilient auto-healing system for Anthropic Claude Desktop.**

[Quick Install](#quick-install) · [v2.0 Highlights](#whats-new) · [CLI Reference](#cli-reference) · [Compatibility](#compatibility) · [Doctor](#doctor) · [Ecosystem](#ecosystem) · [FAQ](#faq)

</div>

---

<p align="center">
  <img src=".github/assets/showcase.svg" alt="Claude Desktop Chinese Localization Showcase" width="100%" />
</p>

<a id="whats-new"></a>
## `01` · What's New in v2.3

- **Full 5.x/Latest `ion-dist.asar` Dictionary Coverage (63,452 Keys)**: Expanded dictionary to cover **100%** of `i18n/en-US.json` (53,085 keys) and `i18n/dynamic/en-US.json` (52 keys) extracted from official Claude Desktop `19.9903.1`, while preserving all legacy 2.x–4.x keys.
- **Claude Desktop 5.x `ion-dist.asar` Native Engine**: Zero-dependency C# ASAR Pickle engine on Windows and Python stdlib ASAR engine on macOS/Linux — patches both `i18n/en-US.json` and `i18n/dynamic/en-US.json` via space-padded in-place overwrite (~30ms) or automatic atomic repack fallback.
- **Zero-Defect Dictionary Audit**: Full recursive ICU MessageFormat AST check, React-Intl tag parity, and regression guards pass with **0 syntax errors, 0 case collisions, and 0 Chinglish regressions**, plus direct `.asar` extraction in `scripts/diff_upstream.py`.
- **SHA256 Manifest Smart Sync (`dist/manifest.json`)**: Online installers verify the lightweight manifest hash first, skipping redundant 1.5 MB downloads when cached strings are up to date and validating SHA256 before atomic replacement.
- **PowerShell 5.1 & 7+ Case-Sensitive Zero-BOM Engine**: Ordinal case-sensitive dictionary engine outputting clean UTF-8 without BOM.
- **Smart Elevation + `-Restart` / `-Log` Flags**: Silent Win32 installs, one-click UAC with flag forwarding for Windows Store MSIX, optional automatic app restart (`-Restart`), and built-in watcher log inspection (`-Log` / `--log`).
- **30/30 Automated E2E Tests**: Full ICU AST validation, SHA256 manifest verification, Chinglish guards, ASAR in-place & repack roundtrip testing, and live Windows PowerShell 5.1 zero-BOM merge testing.

---

<a id="quick-install"></a>
## `02` · Quick Install

### Windows (PowerShell)

```powershell
irm https://fastly.jsdelivr.net/gh/good9527/Claude-Desktop-Chinese@main/install.ps1 | iex
```

### macOS & Linux (Terminal)

```bash
curl -fsSL https://fastly.jsdelivr.net/gh/good9527/Claude-Desktop-Chinese@main/install.sh | bash
```

### Offline / Air-Gapped Setup

1. Download `Claude-Desktop-Chinese-Universal-Offline.zip` from [Releases](https://github.com/good9527/Claude-Desktop-Chinese/releases).
2. Extract and run:
   - **Windows**: `install.bat`, or `powershell -ExecutionPolicy Bypass -File install.ps1 -Offline`
   - **macOS / Linux**: `bash install.sh --offline`

---

<a id="cli-reference"></a>
## `03` · CLI Reference

| Action | Windows (`install.ps1`) | macOS / Linux (`install.sh`) |
|---|---|---|
| Install / Update localization | `-Install` (`-i`) | `--install` (`-i`) |
| 100-point system health doctor | `-Doctor` (`-doc`, `-diag`) | `--doctor` (`--diag`) |
| Status check / JSON schema output | `-Check -Json` (`-c -Json`) | `--check --json` (`-c --json`) |
| Auto-heal daemon control | `-Daemon enable\|disable\|status` | `--daemon enable\|disable\|status` |
| Install & restart Claude Desktop | `-Restart` | *(restart app manually)* |
| Skip background daemon setup | `-NoDaemon` | — |
| Show recent watcher log | `-Log` | `--log` |
| Offline mode (cached / local dict) | `-Offline` | `--offline` |
| Custom install or `en-US.json` path | `-Path "<path>"` (`-p`) | `--path "<path>"` (`-p`) |
| Quiet / non-interactive mode | `-Quiet` (`-q`, `-Silent`) | `--quiet` (`-q`, `--silent`) |
| Restore English & stop daemon | `-Restore` / `-Uninstall` (`-r` / `-u`) | `--restore` / `--uninstall` (`-r` / `-u`) |

---

<a id="compatibility"></a>
## `04` · Compatibility Matrix

| Distribution | Detection | Permission Handling | Auto-Healing Daemon |
|---|---|---|---|
| **Windows Store (MSIX)** | ✓ Auto-detected | ✓ On-demand UAC + `takeown`/`icacls` | ✓ Task Scheduler + Registry + Startup (10s) |
| **Windows Win32 Installer** | ✓ Auto-detected | ✓ Silent user-space write | ✓ Triple-layer daemon (10s) |
| **macOS (Apple Silicon / Intel)** | ✓ `install.sh` | ✓ Standard / `sudo` | ✓ `~/Library/LaunchAgents` (60s) |
| **Linux (Desktop standard paths)** | ✓ `install.sh` | ✓ Standard / `sudo` | ✓ `systemd --user` timer / `cron` |

> [!NOTE]
> This patch automatically detects both unpacked `ion-dist/i18n/en-US.json` (2.x–4.x) and packed `ion-dist.asar` archives (`AnthropicPBC.Claude` 5.x+) across Windows, macOS, and Linux, without touching MCP configs, prompts, or model output. Use `python scripts/diff_upstream.py <path-to-ion-dist.asar> --out missing.json` to inspect untranslated upstream keys.

---

<a id="doctor"></a>
## `05` · Doctor Diagnostics

```powershell
# Windows
powershell -ExecutionPolicy Bypass -File install.ps1 -Doctor

# macOS / Linux
bash install.sh --doctor
```

Inspects OS/PowerShell compatibility, Claude target detection, JSON integrity & CJK coverage, ACL write permissions, all persistence layers, and multi-CDN mirror latencies.

---

<a id="ecosystem"></a>
## `06` · Open-Source Ecosystem

All 5 public projects maintained by [good9527](https://github.com/good9527):

| Repository | Focus | Highlights |
|---|---|---|
| [**Claude-Desktop-Chinese ↗**](https://github.com/good9527/Claude-Desktop-Chinese) | Claude Desktop Localization | This repo — 63,452 keys (100% coverage), MSIX ACL bypass, PS 5.1/7+ zero-BOM & auto-heal |
| [**Antigravity-Chinese-Patch ↗**](https://github.com/good9527/Antigravity-Chinese-Patch) | Google Antigravity Localization | Zero-dependency hot-patch, quota timer localization & 4-tier self-healing |
| [**win-automation-mcp ↗**](https://github.com/good9527/win-automation-mcp) | Windows Desktop MCP Server | Compact 9 / Expert 111 dual-profile, WinRT OCR, millisecond offline Win32/UIA control |
| [**ovobj-converter ↗**](https://github.com/good9527/ovobj-converter) | Ovital Binary Vector Toolkit | Native `.ovobj` binary decoder/encoder & multi-format GIS/CAD converter |
| [**china-medical-insurance ↗**](https://github.com/good9527/china-medical-insurance) | Medical Insurance Policy Engine | 348 pooling regions, 17,794 automated assertions, [Live Demo ↗](https://good9527.github.io/china-medical-insurance/) |

---

<a id="faq"></a>
## `07` · FAQ

- **Q: Why does Windows Store Claude prompt for UAC?**  
  Windows Store apps live in `C:\Program Files\WindowsApps`, protected by `TrustedInstaller`. The installer automatically requests UAC once when patching Store builds; standard Win32 installs require zero elevation.
- **Q: Will this break MCP servers, Cowork, or Artifacts?**  
  No. Only UI display strings in `en-US.json` are merged incrementally while preserving all unknown keys, ICU placeholders, and React-Intl tags.
- **Q: How do I restore the official English UI?**  
  Run `powershell -ExecutionPolicy Bypass -File install.ps1 -Restore` on Windows or `bash install.sh --restore` on macOS/Linux. Both stop the auto-heal daemon and restore your backed-up original `en-US.json`.

---

## Disclaimer · Contact

- This project is an open-source technical study for personal learning and accessibility; original UI copy and trademarks remain the property of Anthropic.
- Contact: [keepkid0824@gmail.com](mailto:keepkid0824@gmail.com) · [github.com/good9527](https://github.com/good9527)
