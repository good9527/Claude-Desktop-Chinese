#!/usr/bin/env bash
set -euo pipefail

# ==========================================================
#     Claude Desktop Chinese Patch Universal Installer
#     Supports: macOS (Apple Silicon / Intel) & Linux
# ==========================================================

REPO_OWNER="good9527"
REPO_NAME="Claude-Desktop-Chinese"
CACHE_DIR="$HOME/.claude-chinese-patch"
BACKUP_FILE="$CACHE_DIR/en-US-original.json"
CACHED_DICT="$CACHE_DIR/zh-CN.json"
HEAL_SCRIPT="$CACHE_DIR/heal.sh"
MAC_PLIST="$HOME/Library/LaunchAgents/com.good9527.claude-chinese-watcher.plist"
LINUX_SYSTEMD_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"

SCRIPT_SOURCE="${BASH_SOURCE[0]:-}"
if [ -n "$SCRIPT_SOURCE" ] && [ -f "$SCRIPT_SOURCE" ]; then
    SCRIPT_DIR="$(cd "$(dirname "$SCRIPT_SOURCE")" && pwd)"
else
    SCRIPT_DIR=""
fi
LOCAL_DICT="${SCRIPT_DIR:+$SCRIPT_DIR/dist/zh-CN.json}"

ACTION="install"
DAEMON_ACTION=""
QUIET=false
JSON_OUT=false
OFFLINE=false
CUSTOM_PATH=""

while [ $# -gt 0 ]; do
    case "$1" in
        --install|-i) ACTION="install" ;;
        --restore|-r|--uninstall|-u) ACTION="restore" ;;
        --check|-c) ACTION="check" ;;
        --doctor|--diag) ACTION="doctor" ;;
        --log) ACTION="log" ;;
        --daemon)
            ACTION="daemon"
            if [ $# -gt 1 ] && [[ "${2:-}" != -* ]]; then
                DAEMON_ACTION="$2"
                shift
            else
                DAEMON_ACTION="enable"
            fi
            ;;
        --daemon-on) ACTION="daemon"; DAEMON_ACTION="enable" ;;
        --daemon-off) ACTION="daemon"; DAEMON_ACTION="disable" ;;
        --quiet|-q|--silent) QUIET=true ;;
        --json) JSON_OUT=true ;;
        --offline) OFFLINE=true ;;
        --path|-p)
            if [ $# -gt 1 ]; then
                CUSTOM_PATH="$2"
                shift
            fi
            ;;
    esac
    shift
done

log_msg() {
    if [ "$QUIET" != "true" ]; then
        printf '%s\n' "$1"
    fi
}

require_python() {
    if ! command -v python3 >/dev/null 2>&1; then
        echo "Error: python3 is required on macOS/Linux." >&2
        exit 1
    fi
}

find_i18n_file() {
    if [ -n "$CUSTOM_PATH" ]; then
        if [ -f "$CUSTOM_PATH" ]; then
            printf '%s\n' "$CUSTOM_PATH"
            return 0
        fi
        if [ -f "$CUSTOM_PATH/app/resources/ion-dist/i18n/en-US.json" ]; then
            printf '%s\n' "$CUSTOM_PATH/app/resources/ion-dist/i18n/en-US.json"
            return 0
        fi
        if [ -d "$CUSTOM_PATH" ]; then
            local found
            found=$(find "$CUSTOM_PATH" -name "en-US.json" 2>/dev/null | head -n 1 || true)
            if [ -n "$found" ]; then
                printf '%s\n' "$found"
                return 0
            fi
        fi
    fi

    local candidates=(
        "/Applications/Claude.app/Contents/Resources/app/resources/ion-dist/i18n/en-US.json"
        "$HOME/Applications/Claude.app/Contents/Resources/app/resources/ion-dist/i18n/en-US.json"
        "/opt/Claude/resources/app/resources/ion-dist/i18n/en-US.json"
        "/opt/claude-desktop/resources/app/resources/ion-dist/i18n/en-US.json"
        "/usr/share/claude/resources/app/resources/ion-dist/i18n/en-US.json"
        "/usr/lib/claude-desktop/resources/app/resources/ion-dist/i18n/en-US.json"
        "$HOME/.local/share/claude/resources/app/resources/ion-dist/i18n/en-US.json"
        "$HOME/.local/share/claude-desktop/resources/app/resources/ion-dist/i18n/en-US.json"
    )
    local p
    for p in "${candidates[@]}"; do
        if [ -f "$p" ]; then
            printf '%s\n' "$p"
            return 0
        fi
    done

    for base in "/Applications/Claude.app" "$HOME/Applications/Claude.app" "/opt/Claude" "/opt/claude-desktop" "/usr/lib/claude-desktop"; do
        if [ -d "$base" ]; then
            local found
            found=$(find "$base" -name "en-US.json" 2>/dev/null | grep "ion-dist" | head -n 1 || true)
            if [ -n "$found" ]; then
                printf '%s\n' "$found"
                return 0
            fi
        fi
    done
    return 0
}

cjk_count_file() {
    local target="$1"
    python3 - "$target" <<'PY'
import sys
from pathlib import Path
try:
    text = Path(sys.argv[1]).read_text(encoding="utf-8-sig")
    print(sum(1 for c in text if "\u4e00" <= c <= "\u9fff"))
except Exception:
    print(0)
PY
}

acquire_dictionary() {
    mkdir -p "$CACHE_DIR"
    if [ -n "$LOCAL_DICT" ] && [ -f "$LOCAL_DICT" ]; then
        log_msg "Loading dictionary from local package..."
        cp "$LOCAL_DICT" "$CACHED_DICT"
        return 0
    fi

    if [ "$OFFLINE" != "true" ]; then
        local expected_sha=""
        local tmp_manifest="$CACHE_DIR/manifest.tmp.$$"
        local m_mirrors=(
            "https://fastly.jsdelivr.net/gh/$REPO_OWNER/$REPO_NAME@main/dist/manifest.json"
            "https://cdn.jsdelivr.net/gh/$REPO_OWNER/$REPO_NAME@main/dist/manifest.json"
            "https://ghfast.top/https://raw.githubusercontent.com/$REPO_OWNER/$REPO_NAME/main/dist/manifest.json"
            "https://raw.githubusercontent.com/$REPO_OWNER/$REPO_NAME/main/dist/manifest.json"
        )
        local murl
        for murl in "${m_mirrors[@]}"; do
            if curl -fsSL --connect-timeout 4 --max-time 12 "$murl" -o "$tmp_manifest" 2>/dev/null && [ -s "$tmp_manifest" ]; then
                expected_sha="$(python3 - "$tmp_manifest" <<'PY' 2>/dev/null || true
import json, sys
print(json.load(open(sys.argv[1], "r", encoding="utf-8-sig")).get("sha256", "").lower())
PY
)"
                rm -f "$tmp_manifest"
                if [ -n "$expected_sha" ]; then
                    break
                fi
            fi
            rm -f "$tmp_manifest"
        done

        if [ -n "$expected_sha" ] && [ -f "$CACHED_DICT" ]; then
            if python3 - "$CACHED_DICT" "$expected_sha" <<'PY'
import hashlib, sys
h = hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest().lower()
sys.exit(0 if h == sys.argv[2] else 1)
PY
            then
                log_msg "Cached dictionary matches upstream SHA256; skipping download."
                return 0
            fi
        fi

        log_msg "Downloading latest dictionary via multi-source CDN..."
        local mirrors=(
            "https://fastly.jsdelivr.net/gh/$REPO_OWNER/$REPO_NAME@main/dist/zh-CN.json"
            "https://cdn.jsdelivr.net/gh/$REPO_OWNER/$REPO_NAME@main/dist/zh-CN.json"
            "https://ghfast.top/https://raw.githubusercontent.com/$REPO_OWNER/$REPO_NAME/main/dist/zh-CN.json"
            "https://raw.githubusercontent.com/$REPO_OWNER/$REPO_NAME/main/dist/zh-CN.json"
        )
        local tmp_dl="$CACHED_DICT.tmp.$$"
        local url
        for url in "${mirrors[@]}"; do
            if curl -fsSL --connect-timeout 6 --max-time 25 "$url" -o "$tmp_dl" 2>/dev/null && [ -s "$tmp_dl" ]; then
                if python3 - "$tmp_dl" "$expected_sha" <<'PY'
import hashlib, json, sys
raw = open(sys.argv[1], "rb").read()
expected = sys.argv[2]
if expected and hashlib.sha256(raw).hexdigest().lower() != expected:
    sys.exit(1)
d = json.loads(raw.decode("utf-8-sig"))
assert isinstance(d, dict) and len(d) >= 15000
PY
                then
                    mv -f "$tmp_dl" "$CACHED_DICT"
                    return 0
                fi
            fi
            rm -f "$tmp_dl"
        done
        if [ -f "$CACHED_DICT" ]; then
            log_msg "[!] Online download failed; falling back to local cached dictionary."
            return 0
        fi
        echo "Error: Failed to download translation dictionary. Please check your network." >&2
        exit 1
    fi

    if [ -f "$CACHED_DICT" ]; then
        log_msg "Loading dictionary from offline cache..."
        return 0
    fi
    echo "Error: Offline mode requested, but no dictionary found at $CACHED_DICT." >&2
    exit 1
}

patch_i18n_file() {
    local target="$1"
    local dict_file="$2"
    python3 - "$target" "$dict_file" <<'PY'
import json, os, sys, tempfile

target, dict_file = sys.argv[1], sys.argv[2]
with open(target, "r", encoding="utf-8-sig") as f:
    en = json.load(f)
with open(dict_file, "r", encoding="utf-8-sig") as f:
    zh = json.load(f)

merged = {}
translated = 0
for k, v in en.items():
    zv = zh.get(k)
    if isinstance(zv, str) and zv:
        merged[k] = zv
        translated += 1
    else:
        merged[k] = v

target_dir = os.path.dirname(os.path.abspath(target))
fd, tmp_path = tempfile.mkstemp(prefix=".en-US-patched-", suffix=".json", dir=target_dir)
try:
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(merged, f, ensure_ascii=False, separators=(",", ":"))
    os.replace(tmp_path, target)
except Exception:
    if os.path.exists(tmp_path):
        os.unlink(tmp_path)
    raise

print(f"Successfully patched Claude Desktop ({translated} / {len(en)} keys translated)!")
PY
}

daemon_status() {
    local os_name
    os_name="$(uname -s)"
    if [ "$os_name" = "Darwin" ]; then
        [ -f "$MAC_PLIST" ] && return 0 || return 1
    else
        if command -v systemctl >/dev/null 2>&1 && systemctl --user is-enabled claude-chinese-watcher.timer >/dev/null 2>&1; then
            return 0
        fi
        if [ -f "$LINUX_SYSTEMD_DIR/claude-chinese-watcher.timer" ]; then
            return 0
        fi
        if command -v crontab >/dev/null 2>&1 && crontab -l 2>/dev/null | grep -q "claude-chinese-patch/heal.sh"; then
            return 0
        fi
        return 1
    fi
}

write_heal_script() {
    mkdir -p "$CACHE_DIR"
    cat > "$HEAL_SCRIPT" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
CACHE_DIR="$HOME/.claude-chinese-patch"
CACHED_DICT="$CACHE_DIR/zh-CN.json"
[ -f "$CACHED_DICT" ] || exit 0
CANDIDATES=(
    "/Applications/Claude.app/Contents/Resources/app/resources/ion-dist/i18n/en-US.json"
    "$HOME/Applications/Claude.app/Contents/Resources/app/resources/ion-dist/i18n/en-US.json"
    "/opt/Claude/resources/app/resources/ion-dist/i18n/en-US.json"
    "/opt/claude-desktop/resources/app/resources/ion-dist/i18n/en-US.json"
    "/usr/share/claude/resources/app/resources/ion-dist/i18n/en-US.json"
    "/usr/lib/claude-desktop/resources/app/resources/ion-dist/i18n/en-US.json"
    "$HOME/.local/share/claude/resources/app/resources/ion-dist/i18n/en-US.json"
    "$HOME/.local/share/claude-desktop/resources/app/resources/ion-dist/i18n/en-US.json"
)
TARGET=""
for p in "${CANDIDATES[@]}"; do
    if [ -f "$p" ]; then TARGET="$p"; break; fi
done
[ -n "$TARGET" ] || exit 0
python3 - "$TARGET" "$CACHED_DICT" <<'PY'
import json, os, sys, tempfile
target, dict_file = sys.argv[1], sys.argv[2]
with open(target, "r", encoding="utf-8-sig") as f:
    raw = f.read()
if sum(1 for c in raw if "\u4e00" <= c <= "\u9fff") >= 500:
    sys.exit(0)
en = json.loads(raw)
with open(dict_file, "r", encoding="utf-8-sig") as f:
    zh = json.load(f)
merged = {k: (zh[k] if isinstance(zh.get(k), str) and zh[k] else v) for k, v in en.items()}
fd, tmp_path = tempfile.mkstemp(prefix=".en-US-heal-", suffix=".json", dir=os.path.dirname(os.path.abspath(target)))
try:
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(merged, f, ensure_ascii=False, separators=(",", ":"))
    os.replace(tmp_path, target)
except Exception:
    if os.path.exists(tmp_path):
        os.unlink(tmp_path)
    raise
PY
SH
    chmod +x "$HEAL_SCRIPT"
}

set_daemon_state() {
    local act="$1"
    local os_name
    os_name="$(uname -s)"
    if [ "$act" = "enable" ]; then
        write_heal_script
        if [ "$os_name" = "Darwin" ]; then
            mkdir -p "$HOME/Library/LaunchAgents"
            cat > "$MAC_PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>com.good9527.claude-chinese-watcher</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/bash</string>
    <string>$HEAL_SCRIPT</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>StartInterval</key>
  <integer>60</integer>
  <key>StandardOutPath</key>
  <string>$CACHE_DIR/watcher.log</string>
  <key>StandardErrorPath</key>
  <string>$CACHE_DIR/watcher.log</string>
</dict>
</plist>
PLIST
            launchctl unload "$MAC_PLIST" >/dev/null 2>&1 || true
            launchctl load "$MAC_PLIST" >/dev/null 2>&1 || true
            log_msg "[+] macOS LaunchAgent auto-healing daemon enabled (60s interval)."
        else
            mkdir -p "$LINUX_SYSTEMD_DIR"
            cat > "$LINUX_SYSTEMD_DIR/claude-chinese-watcher.service" <<UNIT
[Unit]
Description=Claude Desktop Chinese Auto-Healing Watcher

[Service]
Type=oneshot
ExecStart=/bin/bash "$HEAL_SCRIPT"
UNIT
            cat > "$LINUX_SYSTEMD_DIR/claude-chinese-watcher.timer" <<TIMER
[Unit]
Description=Run Claude Desktop Chinese Auto-Heal every 60s

[Timer]
OnBootSec=15s
OnUnitActiveSec=60s

[Install]
WantedBy=timers.target
TIMER
            if command -v systemctl >/dev/null 2>&1 && systemctl --user daemon-reload >/dev/null 2>&1; then
                systemctl --user enable --now claude-chinese-watcher.timer >/dev/null 2>&1 || true
                log_msg "[+] Linux systemd --user auto-healing timer enabled."
            elif command -v crontab >/dev/null 2>&1; then
                (crontab -l 2>/dev/null | grep -v "claude-chinese-patch/heal.sh"; echo "* * * * * /bin/bash \"$HEAL_SCRIPT\" >/dev/null 2>&1") | crontab - || true
                log_msg "[+] Linux cron auto-healing job enabled."
            fi
        fi
    elif [ "$act" = "disable" ]; then
        if [ "$os_name" = "Darwin" ]; then
            launchctl unload "$MAC_PLIST" >/dev/null 2>&1 || true
            rm -f "$MAC_PLIST"
        else
            if command -v systemctl >/dev/null 2>&1; then
                systemctl --user disable --now claude-chinese-watcher.timer >/dev/null 2>&1 || true
            fi
            rm -f "$LINUX_SYSTEMD_DIR/claude-chinese-watcher.service" "$LINUX_SYSTEMD_DIR/claude-chinese-watcher.timer"
            if command -v crontab >/dev/null 2>&1; then
                (crontab -l 2>/dev/null | grep -v "claude-chinese-patch/heal.sh") | crontab - || true
            fi
        fi
        log_msg "Auto-healing daemon disabled."
    elif [ "$act" = "status" ]; then
        if daemon_status; then
            echo "Auto-Healing Daemon Status: ENABLED"
            exit 0
        else
            echo "Auto-Healing Daemon Status: DISABLED"
            exit 1
        fi
    fi
}

require_python
I18N_FILE="$(find_i18n_file)"

if [ "$ACTION" = "log" ]; then
    if [ -f "$CACHE_DIR/watcher.log" ]; then
        tail -n 30 "$CACHE_DIR/watcher.log"
    else
        echo "No watcher log found at $CACHE_DIR/watcher.log"
    fi
    exit 0
fi

if [ "$ACTION" = "daemon" ]; then
    set_daemon_state "$DAEMON_ACTION"
    exit 0
fi

if [ "$ACTION" = "check" ]; then
    DAEMON_ACTIVE=false
    if daemon_status; then DAEMON_ACTIVE=true; fi
    if [ "$JSON_OUT" = "true" ]; then
        python3 - "${I18N_FILE:-}" "$BACKUP_FILE" "$DAEMON_ACTIVE" "$(uname -s)" <<'PY'
import json, os, sys
from pathlib import Path

i18n_file, backup_file, daemon_str, sys_name = sys.argv[1:5]
daemon_active = daemon_str == "true"
platform_name = "darwin" if sys_name == "Darwin" else "linux"
dict_keys = 0
chinese_ratio = 0.0
status = "unpatched"
if i18n_file and os.path.isfile(i18n_file):
    try:
        data = json.loads(Path(i18n_file).read_text(encoding="utf-8-sig"))
        dict_keys = len(data)
        cjk = sum(1 for v in data.values() if isinstance(v, str) and any("\u4e00" <= c <= "\u9fff" for c in v))
        chinese_ratio = round(cjk / dict_keys, 4) if dict_keys else 0.0
        if cjk > 500:
            status = "healthy" if daemon_active else "patched"
    except Exception:
        status = "corrupted"

payload = {
    "project": "Claude-Desktop-Chinese",
    "version": "2.1.0",
    "platform": platform_name,
    "claude_path": i18n_file or None,
    "status": status,
    "tier_a_watcher_active": daemon_active,
    "dictionary_keys": dict_keys,
    "chinese_ratio": chinese_ratio,
    "hasBackup": os.path.isfile(backup_file),
    "healthy": bool(i18n_file),
}
print(json.dumps(payload, ensure_ascii=False, indent=2))
PY
        [ -n "$I18N_FILE" ] && exit 0 || exit 1
    fi

    echo "=========================================================="
    echo "     Claude Desktop Chinese Patch Diagnostics (Unix)      "
    echo "=========================================================="
    echo "  Language File Location : ${I18N_FILE:-NOT FOUND}"
    echo "  Backup File Present    : $([ -f "$BACKUP_FILE" ] && echo "PRESENT [OK]" || echo "MISSING")"
    echo "  Auto-Healing Daemon    : $([ "$DAEMON_ACTIVE" = "true" ] && echo "ENABLED [OK]" || echo "DISABLED")"
    echo "=========================================================="
    [ -n "$I18N_FILE" ] && exit 0 || exit 1
fi

find_claude_asar() {
    local base_dirs=(
        "/Applications/Claude.app/Contents/Resources"
        "$HOME/Applications/Claude.app/Contents/Resources"
        "/opt/Claude/resources"
        "/opt/claude-desktop/resources"
        "/usr/share/claude/resources"
        "/usr/lib/claude-desktop/resources"
        "$HOME/.local/share/claude/resources"
        "$HOME/.local/share/claude-desktop/resources"
    )
    if [ -n "$CUSTOM_PATH" ] && [ -d "$CUSTOM_PATH" ]; then
        base_dirs=("$CUSTOM_PATH" "${base_dirs[@]}")
    fi
    local d
    for d in "${base_dirs[@]}"; do
        if [ -d "$d" ]; then
            local hit
            hit=$(find "$d" -maxdepth 3 \( -name "ion-dist.asar" -o -name "app.asar" \) 2>/dev/null | head -n 1 || true)
            if [ -n "$hit" ]; then
                printf '%s\n' "$hit"
                return 0
            fi
        fi
    done
    return 0
}

if [ "$ACTION" = "doctor" ]; then
    echo "=========================================================="
    echo "       Claude Desktop Chinese Patch System Doctor (Unix)  "
    echo "=========================================================="
    echo "  * OS / Arch        : $(uname -s) $(uname -m)"
    echo "  * Language File    : ${I18N_FILE:-NOT FOUND}"
    if [ -z "$I18N_FILE" ]; then
        ASAR_FILE="$(find_claude_asar)"
        if [ -n "$ASAR_FILE" ]; then
            echo "  * Packed Archive   : $ASAR_FILE (i18n packed in .asar)"
        fi
    fi
    CJK_COUNT=0
    if [ -n "$I18N_FILE" ] && [ -f "$I18N_FILE" ]; then
        CJK_COUNT="$(cjk_count_file "$I18N_FILE")"
        echo "  * Write Permission : $([ -w "$I18N_FILE" ] && echo "[PASS] Writable" || echo "[WARN] Requires sudo/chmod")"
    fi
    echo "  * Chinese Chars    : $CJK_COUNT"
    echo "  * Backup Present   : $([ -f "$BACKUP_FILE" ] && echo "[PASS] Yes" || echo "[WARN] No")"
    if daemon_status; then
        echo "  * Auto-Heal Daemon : [PASS] Enabled"
    else
        echo "  * Auto-Heal Daemon : [INFO] Disabled"
    fi
    echo "=========================================================="
    [ -n "$I18N_FILE" ] && exit 0 || exit 1
fi

if [ "$ACTION" = "restore" ]; then
    set_daemon_state "disable" || true
    if [ -n "$I18N_FILE" ] && [ -f "$BACKUP_FILE" ]; then
        cp "$BACKUP_FILE" "$I18N_FILE"
        log_msg "Successfully restored official English language file!"
        exit 0
    else
        echo "Error: Cannot restore. Backup file or Claude installation not found." >&2
        exit 1
    fi
fi

if [ -z "$I18N_FILE" ] || [ ! -f "$I18N_FILE" ]; then
    ASAR_FILE="$(find_claude_asar)"
    if [ -n "$ASAR_FILE" ]; then
        echo "Error: Found packed Claude archive ($ASAR_FILE), but unpacked en-US.json was not present. Please report your Claude version on GitHub Issues." >&2
    else
        echo "Error: Claude Desktop en-US.json not found. Please ensure Claude Desktop is installed." >&2
    fi
    exit 1
fi

log_msg "Target language file: $I18N_FILE"
mkdir -p "$CACHE_DIR"

if [ ! -f "$BACKUP_FILE" ]; then
    CJK_EXISTING="$(cjk_count_file "$I18N_FILE")"
    if [ "$CJK_EXISTING" -lt 500 ]; then
        log_msg "Creating clean official backup..."
        cp "$I18N_FILE" "$BACKUP_FILE"
    fi
fi

acquire_dictionary
patch_i18n_file "$I18N_FILE" "$CACHED_DICT"
set_daemon_state "enable" || true

log_msg "=========================================================="
log_msg "     [+] 汉化补丁安装成功！(Patch Successfully Installed) "
log_msg "=========================================================="
