#!/usr/bin/env python3
"""Validate release assets for the Claude Desktop Chinese patch project."""

from __future__ import annotations

import argparse
import ast
import collections
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
REFERENCE_EN = ROOT / "local" / "en-US.json"
RELEASE_ZH = ROOT / "dist" / "zh-CN.json"
RELEASE_MANIFEST = ROOT / "dist" / "manifest.json"

POWERSHELL_SCRIPTS = (
    ROOT / "install.ps1",
    ROOT / "uninstall.ps1",
    ROOT / "tools" / "legacy" / "install-old-working.ps1",
    ROOT / "patch_claude.ps1",
    ROOT / "watcher" / "watcher.ps1",
)
PYTHON_SCRIPTS = (
    ROOT / "tools" / "legacy" / "create_hacked_enus.py",
    ROOT / "tools" / "legacy" / "merge.py",
    ROOT / "tools" / "legacy" / "merge2.py",
    ROOT / "scripts" / "build_manifest.py",
    ROOT / "scripts" / "diff_upstream.py",
    ROOT / "scripts" / "validate.py",
    ROOT / "tools" / "legacy" / "split_chunks.py",
    ROOT / "tools" / "legacy" / "translate.py",
    ROOT / "tools" / "legacy" / "translate2.py",
    ROOT / "tools" / "legacy" / "translate3.py",
)
MIN_COVERAGE = 0.98
MIN_CHINESE_RATIO = 0.90

REGRESSION_PATTERNS = (
    ("nested_cowork", re.compile(r"协同\s*\([^()]*协同")),
    ("chinglish_dangshi", re.compile(r"当\.\.\.时")),
    ("chinglish_yinwei", re.compile(r"因为\s+的")),
    ("chinglish_mixed_ascii", re.compile(r"(无法|正在)[a-zA-Z]{2,}")),
    ("chinglish_contraction", re.compile(r"您’re|它’s|可以’t")),
    ("spaced_zhipin", re.compile(r"([\u4e00-\u9fff，。！？：；、“”‘’（《【])\s+制品|制品\s+([\u4e00-\u9fff，。！？：；、“”‘’）》】])")),
    ("triple_juhao", re.compile(r"。。。")),
    ("mixed_ascii_cjk_verb", re.compile(r"(编辑|复制|删除|添加|查看|加载|搜索|创建|更新|打开|关闭|移除|禁用|启用|设置|使用|选择|输入|发送|导出|导入|同步|保存|分享|连接|管理|切换|显示|隐藏|重置|刷新)[a-z]{2,}|[a-z]{2,}(失败|成功)")),
    ("possessive_s_cjk", re.compile(r"[A-Za-z][’']s\s+[\u4e00-\u9fff]|[\u4e00-\u9fff][’']s")),
)


def fail(message: str) -> None:
    print(f"[FAIL] {message}", file=sys.stderr)
    raise SystemExit(1)


def load_json(path: Path) -> dict[str, object]:
    try:
        with path.open("r", encoding="utf-8-sig") as fh:
            data = json.load(fh)
    except Exception as exc:  # noqa: BLE001 - show concise validation failure
        fail(f"{path.relative_to(ROOT)} is not valid JSON: {exc}")

    if not isinstance(data, dict):
        fail(f"{path.relative_to(ROOT)} must contain a JSON object")
    return data


def has_cjk(value: object) -> bool:
    return isinstance(value, str) and any("\u4e00" <= char <= "\u9fff" for char in value)


def parse_icu_ast(text: str) -> list[str]:
    """Validate ICU MessageFormat syntax recursively and return any syntax errors."""
    errors: list[str] = []
    i = 0
    n = len(text)

    def parse_block(depth: int = 0) -> None:
        nonlocal i
        while i < n:
            c = text[i]
            if c == "'":
                if i + 1 < n and text[i + 1] == "'":
                    i += 2
                    continue
                if i + 1 < n and text[i + 1] in "{}#":
                    i += 2
                    while i < n:
                        if text[i] == "'":
                            if i + 1 < n and text[i + 1] == "'":
                                i += 2
                            else:
                                i += 1
                                break
                        else:
                            i += 1
                    continue
                i += 1
            elif c == "{":
                i += 1
                start = i
                while i < n and text[i] not in ",}":
                    i += 1
                var_name = text[start:i].strip()
                if not var_name:
                    errors.append(f"Empty placeholder at pos {start}")
                if i >= n:
                    errors.append("Unclosed {")
                    return
                if text[i] == "}":
                    i += 1
                    continue
                i += 1
                t_start = i
                while i < n and text[i] not in ",}":
                    i += 1
                fmt_type = text[t_start:i].strip()
                if fmt_type not in ("number", "date", "time", "plural", "select", "selectordinal"):
                    errors.append(f"Invalid ICU format type {fmt_type!r} for {var_name!r}")
                if i >= n:
                    errors.append("Unclosed { after format type")
                    return
                if text[i] == "}":
                    i += 1
                    continue
                i += 1
                if fmt_type in ("plural", "select", "selectordinal"):
                    cases: list[str] = []
                    while i < n:
                        while i < n and text[i].isspace():
                            i += 1
                        if i < n and text[i] == "}":
                            i += 1
                            break
                        c_start = i
                        while i < n and not text[i].isspace() and text[i] not in "{}":
                            i += 1
                        case_key = text[c_start:i]
                        if case_key.startswith("offset:"):
                            continue
                        if not case_key:
                            errors.append(f"Empty case key at pos {i}")
                            i += 1
                            continue
                        cases.append(case_key)
                        while i < n and text[i].isspace():
                            i += 1
                        if i >= n or text[i] != "{":
                            errors.append(f"Expected '{{' after case {case_key!r}")
                            return
                        i += 1
                        parse_block(depth + 1)
                    if "other" not in cases:
                        errors.append(f"Missing 'other' case in {fmt_type} for {var_name!r}")
                else:
                    while i < n and text[i] != "}":
                        i += 1
                    if i < n:
                        i += 1
            elif c == "}":
                if depth > 0:
                    i += 1
                    return
                errors.append(f"Unmatched '}}' at pos {i}")
                i += 1
            else:
                i += 1

    parse_block()
    return errors


def validate_json_assets() -> None:
    zh_data = load_json(RELEASE_ZH)

    raw_bytes = RELEASE_ZH.read_bytes()
    if raw_bytes.startswith(b"\xef\xbb\xbf"):
        fail("dist/zh-CN.json must not contain a UTF-8 BOM")

    chinese_values = sum(1 for value in zh_data.values() if has_cjk(value))
    chinese_ratio = chinese_values / len(zh_data)
    if chinese_ratio < MIN_CHINESE_RATIO:
        fail(f"Chinese-looking value ratio is {chinese_ratio:.2%}, expected at least {MIN_CHINESE_RATIO:.0%}")

    empty_values = [key for key, value in zh_data.items() if isinstance(value, str) and not value.strip()]
    if empty_values:
        sample = ", ".join(empty_values[:10])
        fail(f"translation file contains empty string values: {sample}")

    # Check case-insensitive key collisions (which crash PowerShell 5.1 ConvertFrom-Json)
    lower_map: dict[str, list[str]] = collections.defaultdict(list)
    for k in zh_data:
        lower_map[k.lower()].append(k)
    collisions = [ks for ks in lower_map.values() if len(ks) > 1]
    if collisions:
        fail(f"dist/zh-CN.json contains case-insensitive key collisions: {collisions[:5]}")

    # Check ICU syntax and quality regressions across all keys
    icu_errors: list[tuple[str, list[str]]] = []
    regression_hits: list[tuple[str, str]] = []
    for k, val in zh_data.items():
        if not isinstance(val, str):
            fail(f"non-string value at key {k!r}")
        errs = parse_icu_ast(val)
        if errs:
            icu_errors.append((k, errs))
        cleaned_val = re.sub(r"https?://\S+", "0", re.sub(r"<[^>]*>", "", re.sub(r"\{[^}]*\}", "0", val)))
        for name, pat in REGRESSION_PATTERNS:
            if pat.search(cleaned_val):
                regression_hits.append((name, k))
                break

    if icu_errors:
        fail(f"ICU MessageFormat syntax errors in {len(icu_errors)} keys, sample: {icu_errors[:5]}")
    if regression_hits:
        fail(f"Translation quality regression patterns in {len(regression_hits)} keys, sample: {regression_hits[:5]}")

    print("[OK] JSON assets")
    print(f"     zh-CN release keys:   {len(zh_data)}")
    print(f"     values with Chinese:  {chinese_values} ({chinese_ratio:.2%})")
    print("     ICU AST & quality:    0 syntax errors, 0 regression hits, 0 case collisions")

    ref_candidates = [REFERENCE_EN]
    local_app_en = Path(os.environ.get("LOCALAPPDATA", "")) / "Claude-Chinese-Patch" / "en-US-original.json"
    if local_app_en.is_file():
        ref_candidates.append(local_app_en)

    ref_path = next((p for p in ref_candidates if p.exists()), None)
    if ref_path is not None:
        en_data = load_json(ref_path)
        en_keys = set(en_data)
        zh_keys = set(zh_data)
        matched_keys = en_keys & zh_keys
        extra_keys = zh_keys - en_keys
        missing_keys = en_keys - zh_keys

        coverage = len(matched_keys) / len(en_keys)
        if coverage < MIN_COVERAGE:
            fail(f"translation coverage is {coverage:.2%}, expected at least {MIN_COVERAGE:.0%}")

        print(f"     en-US reference keys: {len(en_data)} ({ref_path.name})")
        print(f"     matched keys:         {len(matched_keys)} ({coverage:.2%})")
        print(f"     missing reference:    {len(missing_keys)}")
        print(f"     extra release keys:   {len(extra_keys)}")
    else:
        print("     en-US reference:      skipped (place a local copy at local/en-US.json for coverage checks)")


def validate_manifest() -> None:
    if not RELEASE_MANIFEST.exists():
        fail("dist/manifest.json is missing; run scripts/build_manifest.py")
    manifest_raw = RELEASE_MANIFEST.read_bytes()
    if manifest_raw.startswith(b"\xef\xbb\xbf"):
        fail("dist/manifest.json must not contain a UTF-8 BOM")
    manifest = load_json(RELEASE_MANIFEST)
    zh_raw = RELEASE_ZH.read_bytes()
    zh_data = load_json(RELEASE_ZH)
    actual_sha = hashlib.sha256(zh_raw).hexdigest().lower()
    if manifest.get("sha256") != actual_sha:
        fail(f"dist/manifest.json sha256 mismatch: {manifest.get('sha256')} != {actual_sha}")
    if manifest.get("key_count") != len(zh_data):
        fail(f"dist/manifest.json key_count mismatch: {manifest.get('key_count')} != {len(zh_data)}")
    print(f"[OK] dist/manifest.json (sha256={actual_sha[:12]}..., keys={len(zh_data)})")


def validate_readme_stats() -> None:
    readme = (ROOT / "README.md").read_text(encoding="utf-8")
    zh_data = load_json(RELEASE_ZH)

    declared_count = re.search(r"dist/zh-CN\.json`\s*\|\s*中文翻译字典\(([\d,]+)\s*条", readme)
    if declared_count:
        count = int(declared_count.group(1).replace(",", ""))
        if count != len(zh_data):
            fail(f"README declares {count} translations, but dist/zh-CN.json has {len(zh_data)}")

    print("[OK] README statistics")


def validate_powershell_syntax() -> None:
    engines: list[tuple[str, str]] = []
    ps5 = shutil.which("powershell")
    ps7 = shutil.which("pwsh")
    if ps5:
        engines.append(("PowerShell 5.1", ps5))
    if ps7 and ps7 != ps5:
        engines.append(("PowerShell 7+", ps7))

    if not engines:
        print("[SKIP] PowerShell syntax check (neither powershell nor pwsh found in PATH)")
        return

    for label, ps_cmd in engines:
        for script in POWERSHELL_SCRIPTS:
            if not script.exists():
                continue
            escaped_path = str(script.resolve()).replace("'", "''")
            cmd = (
                f"$tokens = $null; $errors = $null; "
                f"$null = [System.Management.Automation.Language.Parser]::ParseFile('{escaped_path}', [ref]$tokens, [ref]$errors); "
                f"if ($errors.Count) {{ $errors | ForEach-Object {{ Write-Error (\"Line \" + $_.Extent.StartLineNumber + \": \" + $_.Message) }}; exit 1 }}"
            )
            res = subprocess.run(
                [ps_cmd, "-NoProfile", "-Command", cmd],
                capture_output=True,
                text=True,
                encoding="utf-8",
                errors="replace",
            )
            if res.returncode != 0:
                fail(f"{label} syntax error in {script.relative_to(ROOT)}: {res.stderr}")
            print(f"[OK] {label} syntax: {script.relative_to(ROOT)}")


def validate_bash_syntax() -> None:
    install_sh = ROOT / "install.sh"
    if not install_sh.exists():
        return
    if b"\r\n" in install_sh.read_bytes():
        fail("install.sh contains CRLF line endings; must use LF only")
    bash_cmd = shutil.which("bash")
    # On Windows, System32/bash.exe is the WSL launcher stub which fails if no WSL distro is running
    if os.name == "nt" and bash_cmd and "system32" in bash_cmd.lower():
        git_bash = Path(os.environ.get("ProgramFiles", "")) / "Git" / "bin" / "bash.exe"
        bash_cmd = str(git_bash) if git_bash.exists() else None
    if bash_cmd:
        res = subprocess.run(
            [bash_cmd, "-n", "install.sh"],
            cwd=ROOT,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
        )
        if res.returncode != 0:
            fail(f"Bash syntax error in install.sh: {res.stderr}")
        print("[OK] Bash syntax: install.sh")
    else:
        print("[OK] LF line-ending check: install.sh")


def validate_python_syntax() -> None:
    for script in PYTHON_SCRIPTS:
        if not script.exists():
            continue
        text = script.read_text(encoding="utf-8-sig")
        try:
            ast.parse(text, filename=str(script))
        except SyntaxError as exc:
            fail(f"Python syntax error in {script.relative_to(ROOT)}: {exc}")
        print(f"[OK] Python syntax: {script.relative_to(ROOT)}")


def validate_no_local_absolute_paths() -> None:
    path_patterns = [
        re.compile(r"(?<![A-Za-z0-9_])[A-Za-z]:\\"),
        re.compile(r"\\\\Users\\\\", re.IGNORECASE),
        re.compile(r"AppData\\Local\\Packages\\Claude_", re.IGNORECASE),
    ]
    scanned_suffixes = {".bat", ".md", ".ps1", ".py", ".toml", ".yml"}
    allowed_paths = {
        ROOT / "README.md",
        ROOT / "README.en.md",
        ROOT / "scripts" / "validate.py",
        ROOT / "docs" / "SEO_GEO_INDEX.md",
        ROOT / "PROJECT.md",
        ROOT / "docs" / "PROJECT.md",
        ROOT / ".github" / "pull_request_template.md",
    }

    for path in tracked_text_files():
        if "tests" in path.parts:
            continue
        if path.suffix.lower() not in scanned_suffixes:
            continue
        if path in allowed_paths:
            continue
        text = read_text_or_none(path)
        if text is None:
            continue
        for pattern in path_patterns:
            if pattern.search(text):
                fail(f"local absolute path found in {path.relative_to(ROOT)}")

    print("[OK] local absolute path scan")


def tracked_text_files() -> list[Path]:
    result = subprocess.run(
        ["git", "-c", "core.quotepath=false", "ls-files"],
        cwd=ROOT,
        text=True,
        encoding="utf-8",
        capture_output=True,
        check=True,
    )
    paths: list[Path] = []
    for line in result.stdout.splitlines():
        line = line.strip()
        if not line:
            continue
        path = ROOT / line
        if path.suffix.lower() in {".png", ".pyc"}:
            continue
        paths.append(path)
    return paths


def read_text_or_none(path: Path) -> str | None:
    try:
        return path.read_text(encoding="utf-8-sig")
    except UnicodeDecodeError:
        return None


def validate_no_obvious_secrets() -> None:
    secret_patterns = [
        re.compile(r"ghp_[A-Za-z0-9_]{30,}"),
        re.compile(r"github_pat_[A-Za-z0-9_]{30,}"),
        re.compile(r"sk-[A-Za-z0-9_-]{32,}"),
    ]
    scan_files = [
        path
        for path in ROOT.rglob("*")
        if path.is_file()
        and ".git" not in path.parts
        and "__pycache__" not in path.parts
        and path.suffix.lower() not in {".png", ".pyc"}
    ]

    for path in scan_files:
        try:
            text = path.read_text(encoding="utf-8-sig")
        except UnicodeDecodeError:
            continue
        for pattern in secret_patterns:
            if pattern.search(text):
                fail(f"possible secret found in {path.relative_to(ROOT)}")

    print("[OK] secret pattern scan")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--skip-powershell", action="store_true", help="skip PowerShell parser checks")
    args = parser.parse_args()

    validate_json_assets()
    validate_manifest()
    validate_readme_stats()
    validate_no_obvious_secrets()
    validate_no_local_absolute_paths()
    validate_python_syntax()
    validate_bash_syntax()
    if not args.skip_powershell:
        validate_powershell_syntax()


if __name__ == "__main__":
    main()
