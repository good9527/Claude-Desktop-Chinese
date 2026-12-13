<p align="center">
  <img src=".github/assets/social-preview.svg" alt="Claude Desktop Chinese Localization" width="100%" />
</p>

<div align="center">

**简体中文** · [English](README.en.md)

# Anthropic Claude Desktop 深度汉化补丁与自愈系统
### 攻破微软商店权限锁 · 22,337 词条 100% 覆盖 · 官方升级自动保活 · 零 BOM 大小写敏感引擎

[![Release](https://img.shields.io/github/v/release/good9527/Claude-Desktop-Chinese?style=flat-square&color=d97706&labelColor=18181b&label=Release)](https://github.com/good9527/Claude-Desktop-Chinese/releases)
[![CI Build](https://img.shields.io/github/actions/workflow/status/good9527/Claude-Desktop-Chinese/ci.yml?style=flat-square&labelColor=18181b&label=CI)](https://github.com/good9527/Claude-Desktop-Chinese/actions)
[![Tests](https://img.shields.io/badge/Tests-30%2F30_Passed-16a34a?style=flat-square&labelColor=18181b)](https://github.com/good9527/Claude-Desktop-Chinese)
[![Coverage](https://img.shields.io/badge/Coverage-100%25_(22337_Keys)-d97706?style=flat-square&labelColor=18181b)](https://github.com/good9527/Claude-Desktop-Chinese)
[![Platform](https://img.shields.io/badge/Platform-Windows_%C2%B7_macOS_%C2%B7_Linux-27272a?style=flat-square&labelColor=18181b)](https://github.com/good9527/Claude-Desktop-Chinese)
[![License](https://img.shields.io/badge/License-MIT-27272a?style=flat-square&labelColor=18181b)](LICENSE)

**专为 Anthropic Claude 桌面版打造 — 彻底解决 WindowsApps 商店版权限拒绝与后台自动更新回滚痛点**

[极速安装](#quick-install) · [v2.0 升级亮点](#whats-new) · [CLI 参数速查](#cli-reference) · [平台支持矩阵](#compatibility) · [四级自愈架构](#architecture) · [体检诊断](#doctor) · [常见问答](#faq)

</div>

---

<p align="center">
  <img src=".github/assets/showcase.svg" alt="Claude Desktop 深度汉化效果与极速自愈展示" width="100%" />
</p>

<a id="whats-new"></a>
<details open>
<summary><h2>`01` · v2.2 重大升级亮点 (5.x ASAR 原位引擎 & 质量重修)</h2></summary>

- **原生兼容 Claude Desktop 5.x `ion-dist.asar` 新格式**：内置零依赖 C# ASAR Pickle 引擎（Windows）与纯 Python ASAR 引擎（macOS/Linux），支持 `AnthropicPBC.Claude` 微软商店新版等长空格填充原位热注入（~30ms）与溢出重打包双模式，同时 100% 向下兼容 2.x–4.x 明文目录版。
- **4,933 + 2,136 轮全量词条精译重修**：彻底清除全部半英半中机翻、258 处 `协同 (协同 (Cowork))` 嵌套错乱、9 处损坏 ICU 语法及 3 处 React-Intl 标签错位，词库扩展至 **22,337 条**，全量 ICU AST 与标点校验 **0 错误**（并支持 `diff_upstream.py` 直读 `.asar` 提取新版词条）。
- **SHA256 词库清单增量同步 (`dist/manifest.json`)**：在线安装先核验轻量清单哈希，本地已是最新时自动跳过重复下载，下载后二次验签再原子落盘。
- **Windows PowerShell 5.1 / 7+ 双引擎零 BOM 合并**：重构 JSON 读写内核，彻底修复原生 Windows 10/11 PowerShell 5.1 下因大小写键碰撞与三元运算符导致的崩溃，严格输出**无 BOM UTF-8**。
- **智能按需提权与 `-Restart` / `-Log` 实用参数**：Win32 客户端零弹窗静默安装；支持安装后自动重启客户端（`-Restart`）与直接查看守护日志（`-Log` / `--log`）。
- **全平台自动自愈守护 & 上游增量探测**：Windows 三重持久化 + 10 秒轻量心跳；macOS（`LaunchAgents`）与 Linux（`systemd --user` / `cron`）支持 `--daemon`；内置 `scripts/diff_upstream.py` 与 `.asar` 归档主动探测。

</details>

---

<a id="quick-install"></a>
## `02` · 极速一键安装

### Windows (PowerShell 终端直接运行 · 推荐)

```powershell
irm https://fastly.jsdelivr.net/gh/good9527/Claude-Desktop-Chinese@main/install.ps1 | iex
```

> [!TIP]
> - **智能按需提权**：Win32 版零弹窗静默安装；遇到微软商店受保护目录自动弹出一次 UAC 确认框并透传全部命令行参数，全自动攻破 `TrustedInstaller` 权限锁。
> - **22,337 词条 100% 精准覆盖**：Artifacts（制品）、Cowork、MCP 服务配置面板、模型扩展思考（Extended Thinking）全量精译，ICU 语法树全检 0 错误。
> - **全平台永久自愈守护**：Windows 三重持久化 + 10 秒轻量元数据轮询（~0% CPU）；macOS (`LaunchAgents`) 与 Linux (`systemd --user`) 同样支持 `--daemon` 自动守护。
> - **PS 5.1 / PS 7+ 双引擎零 BOM 写入**：严格区分大小写键合并并输出纯 UTF-8（无 BOM），彻底杜绝 PowerShell 5.1 键冲突崩溃与 Electron JSON 解析异常。

<details>
<summary><b>备用网络安装命令（国内镜像 / GitHub 直连）</b></summary>

```powershell
# 备用源 1 (jsDelivr CDN):
irm https://cdn.jsdelivr.net/gh/good9527/Claude-Desktop-Chinese@main/install.ps1 | iex

# 备用源 2 (ghfast 加速代理):
irm https://ghfast.top/https://raw.githubusercontent.com/good9527/Claude-Desktop-Chinese/main/install.ps1 | iex

# 备用源 3 (GitHub Raw 直连):
irm https://raw.githubusercontent.com/good9527/Claude-Desktop-Chinese/main/install.ps1 | iex
```
</details>

### macOS & Linux (终端直接运行)

```bash
curl -fsSL https://fastly.jsdelivr.net/gh/good9527/Claude-Desktop-Chinese@main/install.sh | bash
```

### 离线环境 / 企业内网安装 (Offline Setup)

1. 前往 [Releases](https://github.com/good9527/Claude-Desktop-Chinese/releases) 下载 `Claude-Desktop-Chinese-Universal-Offline.zip`（或对应版本的 `Claude-Desktop-Chinese-v*.zip`）。
2. 解压后在当前目录下运行：
   - **Windows**：双击运行 `install.bat`，或在 PowerShell 执行 `powershell -ExecutionPolicy Bypass -File install.ps1 -Offline`（或运行交互面板 `patch_claude.ps1`）
   - **macOS / Linux**：终端执行 `bash install.sh --offline`
3. 零外网依赖，纯本地完成安全注入。

---

<a id="cli-reference"></a>
## `03` · CLI 命令参数速查表

Windows (`install.ps1` / `uninstall.ps1`) 与 macOS/Linux (`install.sh`) 均支持完整的非交互式命令行参数：

| 功能说明 | Windows (`install.ps1`) | macOS / Linux (`install.sh`) |
|---|---|---|
| **安装 / 更新汉化** | `-Install` (`-i`) | `--install` (`-i`) |
| **系统深度体检 (100 分制)** | `-Doctor` (`-doc`, `-diag`) | `--doctor` (`--diag`) |
| **状态检查 / JSON 输出** | `-Check -Json` (`-c -Json`) | `--check --json` (`-c --json`) |
| **守护进程管理** | `-Daemon enable\|disable\|status` | `--daemon enable\|disable\|status` |
| **安装并立即重启 Claude** | `-Restart` | *（手动重启或 `Cmd+R`）* |
| **仅打补丁不装后台守护** | `-NoDaemon` | — |
| **查看最近守护日志** | `-Log` | `--log` |
| **纯离线安装 (不联网)** | `-Offline` | `--offline` |
| **指定客户端 / 语言文件路径** | `-Path "<路径>"` (`-p`) | `--path "<路径>"` (`-p`) |
| **静默模式** | `-Quiet` (`-q`, `-Silent`) | `--quiet` (`-q`, `--silent`) |
| **一键还原官方英文并停守护** | `-Restore` / `-Uninstall` (`-r` / `-u`) | `--restore` / `--uninstall` (`-r` / `-u`) |

---

<a id="compatibility"></a>
## `04` · 平台支持矩阵与兼容性说明

| 平台 / 分发版本 | 安装方式支持 | 权限穿透 / 提权 | 后台自动自愈方式 |
|---|---|---|---|
| **Windows Store (MSIX)** | ✓ 全自动探测 | ✓ UAC 按需提权 + `takeown`/`icacls` | ✓ 计划任务 + 注册表 + 启动项 (10s 轮询) |
| **Windows Win32 / 独立安装包** | ✓ 全自动探测 | ✓ 用户目录免提权静默写入 | ✓ 三重自愈守护 (10s 轮询) |
| **macOS (Apple Silicon / Intel)** | ✓ `install.sh` | ✓ 标准权限 / `sudo` | ✓ `~/Library/LaunchAgents` (60s 定时自愈) |
| **Linux (桌面版标准路径)** | ✓ `install.sh` | ✓ 标准权限 / `sudo` | ✓ `systemd --user` timer / `cron` 降级 |

> **全格式兼容架构**：本补丁优先匹配明文 `ion-dist/i18n/en-US.json`（2.x–4.x），当客户端升级为 `.asar` 打包布局（如 Microsoft Store `5.x` `AnthropicPBC.Claude` 中的 `ion-dist.asar`）时自动无缝切换为原位等长 / 重打包双模式注入；亦可使用 `python scripts/diff_upstream.py "<路径>\ion-dist.asar" --out missing.json` 直接提取上游新增词条。

---

<a id="doctor"></a>
## `05` · 一键体检自愈诊断 (Doctor System)

想检测当前 Claude 客户端的汉化与权限健康状态？随时在终端运行内置的自愈医生：

```powershell
# Windows:
powershell -ExecutionPolicy Bypass -File install.ps1 -Doctor

# macOS / Linux:
bash install.sh --doctor
```

- 自动输出 100 分制健康度诊断表；
- 深度检测：Windows 商店版受保护目录路径、JSON 完整性、中文字符统计、ACL 读写权限穿透状态、三重后台守护进程与四大 CDN 毫秒级网络测速；
- 发现未授权或未汉化时一键给出修复命令。

---

<a id="comparison"></a>
## `06` · 方案横向对比

| 核心维度 | 传统民间手动复制包 | 本项目 (`good9527/Claude-Desktop-Chinese`) |
|---|:---:|:---:|
| **Windows 商店 (MSIX) 权限** | – 提示“拒绝访问”，手动改 ACL 极繁琐 | ✓ **按需智能提权 + 权限穿透引擎，一键 UAC 攻破** |
| **微软商店升级后自动失效** | – 每次更新新建目录，汉化瞬间丢失 | ✓ **最高特权守护巡检，新版本生成瞬间全自动静默接管** |
| **词条覆盖率与翻译深度** | – 仅数千条核心词，设置面板大量英文 | ✓ **22,337 词条 100% 全量精译，包含 MCP、Cowork 与制品** |
| **增量字典安全合并** | – 覆盖导致官方新 key 缺失闪退白屏 | ✓ **大小写敏感零 BOM 合并 + 全量 ICU AST 校验，绝不闪退** |
| **模型思考与代码保护** | – 误伤 Extended Thinking 或代码块 | ✓ **严格沙箱隔离，绝不篡改模型思考、Markdown 与用户输入** |
| **工程质量与持续集成** | – 无自动化测试 | ✓ **26 项自动化端到端测试全通过，覆盖 PS 5.1 / macOS / Linux** |

---

<a id="architecture"></a>
## `07` · 四级自愈架构

```mermaid
graph LR
    A["微软商店更新 Claude"] --> B["生成新版 WindowsApps 目录"]
    B --> C["Tier 1: 最高特权守护服务<br/>(无需弹窗直接接管新目录)"]
    C --> D["Tier 2: 22,337 词条安全合并<br/>(保留官方新字段，注入中文)"]
    D --> E["Tier 3: 零 BOM 原子安全写入<br/>(避开文件占用锁)"]
    E --> F["Tier 4: 三重自启心跳巡检<br/>(单实例互斥 + 10s 极速自愈)"]
    F --> G["永久纯净中文界面"]
```

1. **Tier 1 (最高特权自愈守护)**：配置系统最高执行等级 (`-RunLevel Highest`)，新版本生成瞬间无需再次弹窗，直接接管新目录；
2. **Tier 2 (22,337 词条安全增量合并)**：采用大小写敏感键值差分算法，保留 Anthropic 官方未来新增字段，彻底杜绝闪退；
3. **Tier 3 (零 BOM 原子安全写入)**：严格输出纯 UTF-8（无 BOM）并通过临时文件原子覆盖，避免 Windows 运行时文件锁与 JSON 解析冲突；
4. **Tier 4 (10s 极速心跳自愈守护)**：单实例互斥运行，每 10 秒轻量对比文件元数据（~0% CPU），一旦官方更新覆盖文件，10 秒内静默自动热注入。

---

<a id="faq"></a>
## `08` · 常见问答

<details open>
<summary><b>Q1: 为什么从微软商店下载的 Claude 汉化时会弹窗提示授权？</b></summary>
<b>答</b>：因为 Windows 商店应用存放在受微软最高安全策略保护的 <code>C:\Program Files\WindowsApps</code> 目录下，默认由 <code>TrustedInstaller</code> 系统权限锁死。本补丁采用原生系统安全机制，仅在检测到受保护目录时自动弹出一次 UAC 确认框，点击“是”即可自动攻破权限锁并完成安装；普通 Win32 用户目录安装则完全免弹窗。
</details>

<details>
<summary><b>Q2: 汉化完成后需要重启软件吗？</b></summary>
<b>答</b>：安装脚本执行完毕后，只需彻底关闭 Claude 客户端并重新打开，或者在窗口内按下 <code>Ctrl + R</code> 刷新页面，即可立即看到完整的中文界面。
</details>

<details>
<summary><b>Q3: 汉化会影响我的 MCP (Model Context Protocol) 或 Artifacts 吗？</b></summary>
<b>答</b>：<b>绝对不会。</b> 补丁只对界面文案与交互按钮进行中文化，不改动任何 MCP 通信协议、配置文件或者模型推理过程，官方原生高级特性 100% 正常运作。如需让 Claude Desktop 具备直接控制 Windows 键鼠与窗口的能力，可搭配 <a href="https://github.com/good9527/win-automation-mcp"><b>win-automation-mcp ↗</b></a> 使用。
</details>

<details>
<summary><b>Q4: 如何一键恢复官方英文原版？</b></summary>
<b>答</b>：安装时已自动备份官方纯净原版。如需还原，只需在终端执行：
<pre>powershell -ExecutionPolicy Bypass -File install.ps1 -Restore</pre>
即可先关闭后台自愈守护并 100% 还原官方英文文件（macOS / Linux 请运行 <code>bash install.sh --restore</code>）。
</details>

---

## `09` · 开源生态矩阵

作者维护的 5 个公开开源项目：

| 项目仓库 | 核心定位 | 技术特点 |
|---|---|---|
| [**Claude-Desktop-Chinese ↗**](https://github.com/good9527/Claude-Desktop-Chinese) | **Claude 桌面版汉化补丁** | 本项目 — 攻破微软商店权限锁 · 22,337 词条 100% 精译 · 全平台自愈守护 |
| [**Antigravity-Chinese-Patch ↗**](https://github.com/good9527/Antigravity-Chinese-Patch) | **Google Antigravity 汉化补丁** | 零依赖原生热注入 · 动态额度倒计时解析 · 10s 级极速自愈 |
| [**win-automation-mcp ↗**](https://github.com/good9527/win-automation-mcp) | **Windows 桌面自动化 MCP** | Compact 9 / Expert 111 双模工具 · WinRT OCR · 毫秒级离线键鼠与窗口控制 |
| [**ovobj-converter ↗**](https://github.com/good9527/ovobj-converter) | **Ovital 二进制矢量转换器** | 高性能解析与编码奥维 <code>.ovobj</code> 原生二进制矢量 · 多格式 GIS/CAD 工具箱 |
| [**china-medical-insurance ↗**](https://github.com/good9527/china-medical-insurance) | **全国医保待遇估算知识库** | 覆盖 348 个统筹区 · 17,794 项法规断言核验 · <a href="https://good9527.github.io/china-medical-insurance/">在线即开即用 ↗</a> |

---

## `10` · Star History

<p align="center">
  <a href="https://star-history.com/#good9527/Claude-Desktop-Chinese&Date">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/good9527/Claude-Desktop-Chinese/main/.github/assets/star-history-dark.svg" />
      <source media="(prefers-color-scheme: light)" srcset="https://raw.githubusercontent.com/good9527/Claude-Desktop-Chinese/main/.github/assets/star-history-light.svg" />
      <img alt="Star History Chart" src="https://raw.githubusercontent.com/good9527/Claude-Desktop-Chinese/main/.github/assets/star-history-dark.svg" width="100%" />
    </picture>
  </a>
</p>

---

## 免责声明 · Contact

- 本项目为开源技术研究成果，仅供个人学习与交流使用，不含任何商业盈利行为；界面原文案及客户端版权均归 Anthropic 官方所有。
- 联系作者：[keepkid0824@gmail.com](mailto:keepkid0824@gmail.com) · [github.com/good9527](https://github.com/good9527)
