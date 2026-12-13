#!/usr/bin/env bash
set -euo pipefail

# ==========================================================
#     Claude Desktop Chinese Patch Universal Installer
#     Supports: macOS (Apple Silicon / Intel) & Linux
#     Compatible with loose en-US.json and 5.x ion-dist.asar
# ==========================================================

REPO_OWNER="good9527"
REPO_NAME="Claude-Desktop-Chinese"
CACHE_DIR="$HOME/.claude-chinese-patch"
BACKUP_FILE="$CACHE_DIR/en-US-original.json"
DYNAMIC_BACKUP_FILE="$CACHE_DIR/en-US-dynamic-original.json"
CACHED_DICT="$CACHE_DIR/zh-CN.json"
HEAL_SCRIPT="$CACHE_DIR/heal.sh"
MAC_LABEL="com.good9527.claude-chinese-watcher"
MAC_PLIST="$HOME/Library/LaunchAgents/$MAC_LABEL.plist"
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

asar_has_entry() {
    local asar_file="$1"
    local entry_path="$2"
    python3 - "$asar_file" "$entry_path" <<'PY' >/dev/null 2>&1
import json, struct, sys
path, entry = sys.argv[1], sys.argv[2].strip("/")
parts = [p for p in entry.split("/") if p]
with open(path, "rb") as f:
    flag, buf_size, hdr_size, str_len = struct.unpack("<4I", f.read(16))
    if flag != 4:
        sys.exit(1)
    root = json.loads(f.read(str_len).decode("utf-8"))
curr = root
for i, seg in enumerate(parts):
    curr = curr.get("files", {}).get(seg)
    if not isinstance(curr, dict):
        sys.exit(1)
    if i == len(parts) - 1:
        if "size" in curr and not curr.get("unpacked"):
            sys.exit(0)
sys.exit(1)
PY
}

find_i18n_file() {
    if [ -n "$CUSTOM_PATH" ]; then
        if [ -f "$CUSTOM_PATH" ]; then
            if [[ "$CUSTOM_PATH" == *.asar ]]; then
                return 0
            fi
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
        return 0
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

find_claude_asar() {
    local asar_candidates=()
    if [ -n "$CUSTOM_PATH" ]; then
        if [ -f "$CUSTOM_PATH" ] && [[ "$CUSTOM_PATH" == *.asar ]]; then
            asar_candidates+=("$CUSTOM_PATH")
        elif [ -d "$CUSTOM_PATH" ]; then
            for rel in "Contents/Resources/ion-dist.asar" "app/resources/ion-dist.asar" "resources/ion-dist.asar" "ion-dist.asar"; do
                [ -f "$CUSTOM_PATH/$rel" ] && asar_candidates+=("$CUSTOM_PATH/$rel")
            done
            local hit
            hit=$(find "$CUSTOM_PATH" -maxdepth 4 -name "ion-dist.asar" 2>/dev/null | head -n 1 || true)
            [ -n "$hit" ] && asar_candidates+=("$hit")
        fi
    else
        asar_candidates=(
            "/Applications/Claude.app/Contents/Resources/ion-dist.asar"
            "$HOME/Applications/Claude.app/Contents/Resources/ion-dist.asar"
            "/opt/Claude/resources/ion-dist.asar"
            "/opt/claude-desktop/resources/ion-dist.asar"
            "/usr/share/claude/resources/ion-dist.asar"
            "/usr/lib/claude-desktop/resources/ion-dist.asar"
            "$HOME/.local/share/claude/resources/ion-dist.asar"
            "$HOME/.local/share/claude-desktop/resources/ion-dist.asar"
        )
    fi

    local p
    for p in "${asar_candidates[@]}"; do
        if [ -f "$p" ]; then
            if asar_has_entry "$p" "i18n/en-US.json"; then
                printf '%s\t%s\n' "$p" "i18n/en-US.json"
                return 0
            elif asar_has_entry "$p" "resources/i18n/en-US.json"; then
                printf '%s\t%s\n' "$p" "resources/i18n/en-US.json"
                return 0
            fi
        fi
    done
    return 0
}

TARGET_MODE="none"
TARGET_PATH=""
TARGET_ENTRY=""
DISPLAY_PATH=""

resolve_target() {
    local loose
    loose="$(find_i18n_file)"
    if [ -n "$loose" ] && [ -f "$loose" ]; then
        TARGET_MODE="loose"
        TARGET_PATH="$loose"
        TARGET_ENTRY=""
        DISPLAY_PATH="$loose"
        return 0
    fi

    local asar_hit
    asar_hit="$(find_claude_asar)"
    if [ -n "$asar_hit" ]; then
        TARGET_MODE="asar"
        TARGET_PATH="${asar_hit%%$'\t'*}"
        TARGET_ENTRY="${asar_hit#*$'\t'}"
        DISPLAY_PATH="${TARGET_PATH}!/${TARGET_ENTRY}"
        return 0
    fi
    return 0
}

read_target_stats() {
    python3 - "$TARGET_MODE" "$TARGET_PATH" "$TARGET_ENTRY" <<'PY'
import json, struct, sys

mode, tpath, entry = sys.argv[1:4]

def read_asar_bytes(path, ep):
    parts = [p for p in ep.strip("/").split("/") if p]
    with open(path, "rb") as f:
        flag, buf_size, hdr_size, str_len = struct.unpack("<4I", f.read(16))
        root = json.loads(f.read(str_len).decode("utf-8"))
        data_start = 8 + buf_size
        curr = root
        for i, seg in enumerate(parts):
            curr = curr["files"][seg]
        off = int(curr.get("offset", 0))
        sz = int(curr["size"])
        f.seek(data_start + off)
        return f.read(sz)

try:
    raw = read_asar_bytes(tpath, entry) if mode == "asar" else open(tpath, "rb").read()
    text = raw.decode("utf-8-sig")
    data = json.loads(text)
    keys = len(data) if isinstance(data, dict) else 0
    cjk_entries = sum(1 for v in data.values() if isinstance(v, str) and any("\u4e00" <= c <= "\u9fff" for c in v)) if isinstance(data, dict) else 0
    cjk_chars = sum(1 for c in text if "\u4e00" <= c <= "\u9fff")
    print(f"OK\t{keys}\t{cjk_entries}\t{cjk_chars}")
except Exception as e:
    print(f"ERR\t0\t0\t0")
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

patch_target() {
    python3 - "$TARGET_MODE" "$TARGET_PATH" "$TARGET_ENTRY" "$CACHED_DICT" "$BACKUP_FILE" "$DYNAMIC_BACKUP_FILE" <<'PY'
import hashlib, json, os, shutil, struct, sys, tempfile

mode, target_path, entry_path, dict_file, backup_file, dynamic_backup_file = sys.argv[1:7]

def read_asar_entry(asar_path, ep):
    parts = [p for p in ep.strip("/").split("/") if p]
    with open(asar_path, "rb") as f:
        flag, buf_size, hdr_size, str_len = struct.unpack("<4I", f.read(16))
        root = json.loads(f.read(str_len).decode("utf-8"))
        data_start = 8 + buf_size
        curr = root
        for seg in parts:
            curr = curr.get("files", {}).get(seg)
            if not isinstance(curr, dict):
                return None
        if curr.get("unpacked") or "size" not in curr:
            return None
        off = int(curr.get("offset", 0))
        sz = int(curr["size"])
        f.seek(data_start + off)
        return raw_bytes(f.read(sz)), root, curr, data_start, off, sz

def raw_bytes(b):
    return b

def update_integrity(node, data):
    integ = node.get("integrity")
    if not isinstance(integ, dict):
        return
    bs = int(integ.get("blockSize") or 4194304)
    integ["algorithm"] = "SHA256"
    integ["hash"] = hashlib.sha256(data).hexdigest()
    blocks = []
    if not data:
        blocks.append(hashlib.sha256(b"").hexdigest())
    else:
        for i in range(0, len(data), bs):
            blocks.append(hashlib.sha256(data[i:i+bs]).hexdigest())
    integ["blocks"] = blocks

def write_asar_entry(asar_path, ep, new_bytes):
    _, root, node, data_start, off, sz = read_asar_entry(asar_path, ep)
    if len(new_bytes) <= sz:
        padded = new_bytes + b" " * (sz - len(new_bytes))
        with open(asar_path, "r+b") as f:
            f.seek(data_start + off)
            f.write(padded)
            f.flush()
            os.fsync(f.fileno())
        return "in-place"

    old_file_len = os.path.getsize(asar_path)
    old_payload_len = max(0, old_file_len - data_start)
    node["offset"] = str(old_payload_len)
    node["size"] = len(new_bytes)
    update_integrity(node, new_bytes)

    hdr_bytes = json.dumps(root, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    pad = (-len(hdr_bytes)) % 4
    aligned_len = len(hdr_bytes) + pad
    hdr_size = aligned_len + 4
    buf_size = hdr_size + 4

    tdir = os.path.dirname(os.path.abspath(asar_path))
    fd, tmp_path = tempfile.mkstemp(prefix=".asar-patch-", suffix=".tmp", dir=tdir)
    try:
        with open(asar_path, "rb") as src, os.fdopen(fd, "wb") as dst:
            dst.write(struct.pack("<4I", 4, buf_size, hdr_size, len(hdr_bytes)))
            dst.write(hdr_bytes)
            if pad:
                dst.write(b"\x00" * pad)
            src.seek(data_start)
            rem = old_payload_len
            while rem > 0:
                chunk = src.read(min(1048576, rem))
                if not chunk:
                    break
                dst.write(chunk)
                rem -= len(chunk)
            dst.write(new_bytes)
            dst.flush()
            os.fsync(dst.fileno())
        os.replace(tmp_path, asar_path)
    except Exception:
        if os.path.exists(tmp_path):
            os.unlink(tmp_path)
        raise
    return "repack"

if mode == "asar":
    cur_raw = read_asar_entry(target_path, entry_path)[0]
else:
    with open(target_path, "rb") as f:
        cur_raw = f.read()

cur_text = cur_raw.decode("utf-8-sig")
if not os.path.isfile(backup_file) and sum(1 for c in cur_text if "\u4e00" <= c <= "\u9fff") < 500:
    os.makedirs(os.path.dirname(backup_file), exist_ok=True)
    with open(backup_file, "wb") as bf:
        bf.write(cur_raw)

en = json.loads(cur_text)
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

merged_bytes = json.dumps(merged, ensure_ascii=False, separators=(",", ":")).encode("utf-8")

if mode == "asar":
    wmode = write_asar_entry(target_path, entry_path, merged_bytes)
    dyn_entry = "i18n/dynamic/en-US.json"
    dyn_info = read_asar_entry(target_path, dyn_entry)
    if dyn_info is not None:
        dyn_raw = dyn_info[0]
        dyn_text = dyn_raw.decode("utf-8-sig")
        if not os.path.isfile(dynamic_backup_file) and sum(1 for c in dyn_text if "\u4e00" <= c <= "\u9fff") < 10:
            os.makedirs(os.path.dirname(dynamic_backup_file), exist_ok=True)
            with open(dynamic_backup_file, "wb") as bf:
                bf.write(dyn_raw)
        dyn_en = json.loads(dyn_text)
        dyn_merged = {k: (zh[k] if isinstance(zh.get(k), str) and zh[k] else v) for k, v in dyn_en.items()}
        dyn_bytes = json.dumps(dyn_merged, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
        write_asar_entry(target_path, dyn_entry, dyn_bytes)
else:
    target_dir = os.path.dirname(os.path.abspath(target_path))
    fd, tmp_path = tempfile.mkstemp(prefix=".en-US-patched-", suffix=".json", dir=target_dir)
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(merged_bytes)
        os.replace(tmp_path, target_path)
    except Exception:
        if os.path.exists(tmp_path):
            os.unlink(tmp_path)
        raise
    wmode = "file"

pct = round((translated / len(en)) * 100, 1) if en else 0.0
print(f"Successfully patched Claude Desktop ({translated} / {len(en)} keys, {pct}%, mode={wmode})!")
PY
}

restore_target() {
    python3 - "$TARGET_MODE" "$TARGET_PATH" "$TARGET_ENTRY" "$BACKUP_FILE" "$DYNAMIC_BACKUP_FILE" <<'PY'
import hashlib, json, os, struct, sys, tempfile

mode, target_path, entry_path, backup_file, dynamic_backup_file = sys.argv[1:6]
with open(backup_file, "rb") as f:
    raw = f.read()

if mode == "loose":
    target_dir = os.path.dirname(os.path.abspath(target_path))
    fd, tmp_path = tempfile.mkstemp(prefix=".en-US-restore-", suffix=".json", dir=target_dir)
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(raw)
        os.replace(tmp_path, target_path)
    except Exception:
        if os.path.exists(tmp_path):
            os.unlink(tmp_path)
        raise
else:
    parts = [p for p in entry_path.strip("/").split("/") if p]
    with open(target_path, "rb") as f:
        flag, buf_size, hdr_size, str_len = struct.unpack("<4I", f.read(16))
        root = json.loads(f.read(str_len).decode("utf-8"))
        data_start = 8 + buf_size
        curr = root
        for seg in parts:
            curr = curr["files"][seg]
        off = int(curr.get("offset", 0))
        sz = int(curr["size"])
    if len(raw) <= sz:
        padded = raw + b" " * (sz - len(raw))
        with open(target_path, "r+b") as f:
            f.seek(data_start + off)
            f.write(padded)
            f.flush()
            os.fsync(f.fileno())
    else:
        raise RuntimeError("Unexpected restore buffer overflow")
    if os.path.isfile(dynamic_backup_file):
        with open(dynamic_backup_file, "rb") as df:
            dyn_raw = df.read()
        dparts = ["i18n", "dynamic", "en-US.json"]
        with open(target_path, "rb") as f:
            flag, buf_size, hdr_size, str_len = struct.unpack("<4I", f.read(16))
            root = json.loads(f.read(str_len).decode("utf-8"))
            data_start = 8 + buf_size
        curr = root
        for seg in dparts:
            curr = curr.get("files", {}).get(seg) if isinstance(curr, dict) else None
        if isinstance(curr, dict) and "size" in curr and not curr.get("unpacked"):
            doff = int(curr.get("offset", 0))
            dsz = int(curr["size"])
            if len(dyn_raw) <= dsz:
                with open(target_path, "r+b") as f:
                    f.seek(data_start + doff)
                    f.write(dyn_raw + b" " * (dsz - len(dyn_raw)))
                    f.flush()
                    os.fsync(f.fileno())
print("Restored original English resource successfully.")
PY
}

daemon_status() {
    local os_name
    os_name="$(uname -s)"
    if [ "$os_name" = "Darwin" ]; then
        local uid
        uid="$(id -u)"
        if launchctl print "gui/$uid/$MAC_LABEL" >/dev/null 2>&1; then
            return 0
        fi
        if launchctl list 2>/dev/null | grep -q "$MAC_LABEL"; then
            return 0
        fi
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
python3 - "$CACHED_DICT" <<'PY'
import hashlib, json, os, struct, sys, tempfile

dict_file = sys.argv[1]
loose_candidates = [
    "/Applications/Claude.app/Contents/Resources/app/resources/ion-dist/i18n/en-US.json",
    os.path.expanduser("~/Applications/Claude.app/Contents/Resources/app/resources/ion-dist/i18n/en-US.json"),
    "/opt/Claude/resources/app/resources/ion-dist/i18n/en-US.json",
    "/opt/claude-desktop/resources/app/resources/ion-dist/i18n/en-US.json",
    "/usr/share/claude/resources/app/resources/ion-dist/i18n/en-US.json",
    "/usr/lib/claude-desktop/resources/app/resources/ion-dist/i18n/en-US.json",
    os.path.expanduser("~/.local/share/claude/resources/app/resources/ion-dist/i18n/en-US.json"),
    os.path.expanduser("~/.local/share/claude-desktop/resources/app/resources/ion-dist/i18n/en-US.json"),
]
asar_candidates = [
    "/Applications/Claude.app/Contents/Resources/ion-dist.asar",
    os.path.expanduser("~/Applications/Claude.app/Contents/Resources/ion-dist.asar"),
    "/opt/Claude/resources/ion-dist.asar",
    "/opt/claude-desktop/resources/ion-dist.asar",
    "/usr/share/claude/resources/ion-dist.asar",
    "/usr/lib/claude-desktop/resources/ion-dist.asar",
    os.path.expanduser("~/.local/share/claude/resources/ion-dist.asar"),
    os.path.expanduser("~/.local/share/claude-desktop/resources/ion-dist.asar"),
]

def read_asar_entry(asar_path, ep="i18n/en-US.json"):
    parts = [p for p in ep.strip("/").split("/") if p]
    with open(asar_path, "rb") as f:
        flag, buf_size, hdr_size, str_len = struct.unpack("<4I", f.read(16))
        root = json.loads(f.read(str_len).decode("utf-8"))
        data_start = 8 + buf_size
        curr = root
        for seg in parts:
            curr = curr.get("files", {}).get(seg)
            if not isinstance(curr, dict):
                return None
        if curr.get("unpacked") or "size" not in curr:
            return None
        off = int(curr.get("offset", 0))
        sz = int(curr["size"])
        f.seek(data_start + off)
        return f.read(sz), root, curr, data_start, off, sz

mode, target, entry = None, None, "i18n/en-US.json"
for p in loose_candidates:
    if os.path.isfile(p):
        mode, target = "loose", p
        break
if not target:
    for ap in asar_candidates:
        if os.path.isfile(ap) and read_asar_entry(ap, "i18n/en-US.json"):
            mode, target = "asar", ap
            break
if not target:
    sys.exit(0)

raw = open(target, "rb").read().decode("utf-8-sig") if mode == "loose" else read_asar_entry(target, entry)[0].decode("utf-8-sig")
if sum(1 for c in raw if "\u4e00" <= c <= "\u9fff") >= 500:
    sys.exit(0)

en = json.loads(raw)
zh = json.load(open(dict_file, "r", encoding="utf-8-sig"))
merged = {k: (zh[k] if isinstance(zh.get(k), str) and zh[k] else v) for k, v in en.items()}
merged_bytes = json.dumps(merged, ensure_ascii=False, separators=(",", ":")).encode("utf-8")

if mode == "loose":
    fd, tmp_path = tempfile.mkstemp(prefix=".en-US-heal-", suffix=".json", dir=os.path.dirname(os.path.abspath(target)))
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(merged_bytes)
        os.replace(tmp_path, target)
    except Exception:
        if os.path.exists(tmp_path):
            os.unlink(tmp_path)
        raise
else:
    _, root, node, data_start, off, sz = read_asar_entry(target, entry)
    if len(merged_bytes) <= sz:
        with open(target, "r+b") as f:
            f.seek(data_start + off)
            f.write(merged_bytes + b" " * (sz - len(merged_bytes)))
            f.flush()
            os.fsync(f.fileno())
    dyn_info = read_asar_entry(target, "i18n/dynamic/en-US.json")
    if dyn_info is not None:
        draw, _, _, dstart, doff, dsz = dyn_info
        den = json.loads(draw.decode("utf-8-sig"))
        dmerged = {k: (zh[k] if isinstance(zh.get(k), str) and zh[k] else v) for k, v in den.items()}
        dbytes = json.dumps(dmerged, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
        if len(dbytes) <= dsz:
            with open(target, "r+b") as f:
                f.seek(dstart + doff)
                f.write(dbytes + b" " * (dsz - len(dbytes)))
                f.flush()
                os.fsync(f.fileno())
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
            local uid
            uid="$(id -u)"
            mkdir -p "$HOME/Library/LaunchAgents"
            cat > "$MAC_PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$MAC_LABEL</string>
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
            launchctl bootout "gui/$uid/$MAC_LABEL" >/dev/null 2>&1 || launchctl unload "$MAC_PLIST" >/dev/null 2>&1 || true
            if ! launchctl bootstrap "gui/$uid" "$MAC_PLIST" >/dev/null 2>&1; then
                launchctl load -w "$MAC_PLIST" >/dev/null 2>&1 || true
            fi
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
            local uid
            uid="$(id -u)"
            launchctl bootout "gui/$uid/$MAC_LABEL" >/dev/null 2>&1 || launchctl unload "$MAC_PLIST" >/dev/null 2>&1 || true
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
resolve_target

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
    STATS_LINE="ERR	0	0	0"
    if [ -n "$TARGET_PATH" ]; then
        STATS_LINE="$(read_target_stats)"
    fi
    if [ "$JSON_OUT" = "true" ]; then
        python3 - "${DISPLAY_PATH:-}" "$TARGET_MODE" "$BACKUP_FILE" "$DAEMON_ACTIVE" "$(uname -s)" "$STATS_LINE" <<'PY'
import json, os, sys

display_path, target_mode, backup_file, daemon_str, sys_name, stats_line = sys.argv[1:7]
daemon_active = daemon_str == "true"
platform_name = "darwin" if sys_name == "Darwin" else "linux"
parts = stats_line.split("\t")
ok_flag = parts[0] == "OK"
dict_keys = int(parts[1]) if len(parts) > 1 else 0
cjk_entries = int(parts[2]) if len(parts) > 2 else 0
cjk_chars = int(parts[3]) if len(parts) > 3 else 0
chinese_ratio = round(cjk_entries / dict_keys, 4) if dict_keys else 0.0
if not ok_flag and display_path:
    status = "corrupted"
elif cjk_chars > 500 or cjk_entries > 500 or (0 < dict_keys <= 100 and chinese_ratio >= 0.4):
    status = "healthy" if daemon_active else "patched"
else:
    status = "unpatched"

payload = {
    "project": "Claude-Desktop-Chinese",
    "version": "2.3.0",
    "platform": platform_name,
    "target_mode": target_mode,
    "claude_path": display_path or None,
    "status": status,
    "tier_a_watcher_active": daemon_active,
    "dictionary_keys": dict_keys,
    "chinese_ratio": chinese_ratio,
    "hasBackup": os.path.isfile(backup_file),
    "healthy": bool(display_path),
}
print(json.dumps(payload, ensure_ascii=False, indent=2))
PY
        [ -n "$TARGET_PATH" ] && exit 0 || exit 1
    fi

    echo "=========================================================="
    echo "     Claude Desktop Chinese Patch Diagnostics (Unix)      "
    echo "=========================================================="
    echo "  Target Mode            : ${TARGET_MODE}"
    echo "  Language Target        : ${DISPLAY_PATH:-NOT FOUND}"
    echo "  Backup File Present    : $([ -f "$BACKUP_FILE" ] && echo "PRESENT [OK]" || echo "MISSING")"
    echo "  Auto-Healing Daemon    : $([ "$DAEMON_ACTIVE" = "true" ] && echo "ENABLED [OK]" || echo "DISABLED")"
    echo "=========================================================="
    [ -n "$TARGET_PATH" ] && exit 0 || exit 1
fi

if [ "$ACTION" = "doctor" ]; then
    echo "=========================================================="
    echo "       Claude Desktop Chinese Patch System Doctor (Unix)  "
    echo "=========================================================="
    echo "  * OS / Arch        : $(uname -s) $(uname -m)"
    echo "  * Target Mode      : ${TARGET_MODE}"
    echo "  * Language Target  : ${DISPLAY_PATH:-NOT FOUND}"
    CJK_COUNT=0
    if [ -n "$TARGET_PATH" ] && [ -f "$TARGET_PATH" ]; then
        STATS_LINE="$(read_target_stats)"
        CJK_COUNT="$(printf '%s' "$STATS_LINE" | awk -F'\t' '{print $4}')"
        echo "  * Write Permission : $([ -w "$TARGET_PATH" ] && echo "[PASS] Writable" || echo "[WARN] Requires sudo/chmod")"
    fi
    echo "  * Chinese Chars    : ${CJK_COUNT:-0}"
    echo "  * Backup Present   : $([ -f "$BACKUP_FILE" ] && echo "[PASS] Yes" || echo "[WARN] No")"
    if daemon_status; then
        echo "  * Auto-Heal Daemon : [PASS] Enabled"
    else
        echo "  * Auto-Heal Daemon : [INFO] Disabled"
    fi
    echo "=========================================================="
    [ -n "$TARGET_PATH" ] && exit 0 || exit 1
fi

if [ "$ACTION" = "restore" ]; then
    set_daemon_state "disable" || true
    if [ -n "$TARGET_PATH" ] && [ -f "$BACKUP_FILE" ]; then
        restore_target
        log_msg "Successfully restored official English language resource!"
        exit 0
    else
        echo "Error: Cannot restore. Backup file or Claude installation not found." >&2
        exit 1
    fi
fi

if [ -z "$TARGET_PATH" ] || [ ! -f "$TARGET_PATH" ]; then
    echo "Error: Claude Desktop localization resource (en-US.json / ion-dist.asar) not found. Please ensure Claude Desktop is installed." >&2
    exit 1
fi

log_msg "Target resource ($TARGET_MODE): $DISPLAY_PATH"
mkdir -p "$CACHE_DIR"

acquire_dictionary
patch_target
set_daemon_state "enable" || true

log_msg "=========================================================="
log_msg "     [+] 汉化补丁安装成功！(Patch Successfully Installed) "
log_msg "=========================================================="
