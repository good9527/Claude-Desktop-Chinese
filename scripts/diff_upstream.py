#!/usr/bin/env python3
"""Compare an upstream Claude Desktop en-US.json or ion-dist.asar against dist/zh-CN.json and extract missing keys."""

from __future__ import annotations

import argparse
import collections
import json
import struct
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
DEFAULT_DICT = ROOT / "dist" / "zh-CN.json"
DEFAULT_ASAR_ENTRIES = ("i18n/en-US.json", "resources/i18n/en-US.json")


def read_asar_entry(asar_path: Path, entry_path: str) -> bytes | None:
    """Read an archive entry directly from an Electron ASAR file using Chromium Pickle framing."""
    parts = [p for p in entry_path.replace("\\", "/").strip("/").split("/") if p]
    if not parts:
        return None
    with asar_path.open("rb") as fh:
        raw_hdr = fh.read(16)
        if len(raw_hdr) < 16:
            return None
        size_flag, header_buf_size, _hdr_size, str_len = struct.unpack("<4I", raw_hdr)
        if size_flag != 4 or str_len > 128 * 1024 * 1024:
            raise ValueError(f"Invalid ASAR header in {asar_path}")
        root = json.loads(fh.read(str_len).decode("utf-8"))
        data_start = 8 + header_buf_size
        curr: object = root
        for seg in parts:
            if not isinstance(curr, dict):
                return None
            files = curr.get("files")
            if not isinstance(files, dict) or seg not in files:
                return None
            curr = files[seg]
        if not isinstance(curr, dict) or curr.get("unpacked") or "size" not in curr:
            return None
        offset = int(curr.get("offset", 0))
        size = int(curr["size"])
        fh.seek(data_start + offset)
        return fh.read(size)


def load_upstream_json(path: Path, entry: str | None = None) -> tuple[dict[str, str], bytes, str | None]:
    """Load upstream en-US JSON from either a loose .json file or an .asar archive."""
    if path.suffix.lower() == ".asar":
        candidates = (entry,) if entry else DEFAULT_ASAR_ENTRIES
        for cand in candidates:
            if not cand:
                continue
            raw = read_asar_entry(path, cand)
            if raw is not None:
                data = json.loads(raw.decode("utf-8-sig"))
                if not isinstance(data, dict):
                    raise ValueError(f"Expected JSON object in {path}!/{cand}, got {type(data).__name__}")
                return {str(k): str(v) for k, v in data.items()}, raw, cand
        raise FileNotFoundError(f"Could not find {candidates} inside {path}")

    raw = path.read_bytes()
    data = json.loads(raw.decode("utf-8-sig"))
    if not isinstance(data, dict):
        raise ValueError(f"Expected JSON object in {path}, got {type(data).__name__}")
    return {str(k): str(v) for k, v in data.items()}, raw, None


def load_json(path: Path) -> dict[str, str]:
    with path.open("r", encoding="utf-8-sig") as fh:
        data = json.load(fh)
    if not isinstance(data, dict):
        raise ValueError(f"Expected JSON object in {path}, got {type(data).__name__}")
    return {str(k): str(v) for k, v in data.items()}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("upstream", type=Path, help="Path to official upstream en-US.json or ion-dist.asar")
    parser.add_argument("--entry", default=None, help="Optional entry path when reading from .asar (default: i18n/en-US.json)")
    parser.add_argument("--dict", dest="dict_path", type=Path, default=DEFAULT_DICT, help="Path to zh-CN.json dictionary")
    parser.add_argument("--out", type=Path, default=None, help="Optional output path for missing keys JSON")
    parser.add_argument("--dump-en", type=Path, default=None, help="Optional output path to dump extracted upstream en-US.json")
    args = parser.parse_args()

    if not args.upstream.is_file():
        print(f"[ERROR] Upstream file not found: {args.upstream}", file=sys.stderr)
        return 1
    if not args.dict_path.is_file():
        print(f"[ERROR] Dictionary file not found: {args.dict_path}", file=sys.stderr)
        return 1

    en_data, raw_bytes, resolved_entry = load_upstream_json(args.upstream, args.entry)
    zh_data = load_json(args.dict_path)

    if args.dump_en is not None:
        args.dump_en.parent.mkdir(parents=True, exist_ok=True)
        args.dump_en.write_bytes(raw_bytes.rstrip(b" \t\r\n"))

    en_keys = set(en_data)
    zh_keys = set(zh_data)
    matched = en_keys & zh_keys
    missing_keys = sorted(en_keys - zh_keys)

    lower_zh = collections.defaultdict(list)
    for k in zh_data:
        lower_zh[k.lower()].append(k)
    case_conflicts = [
        (k, lower_zh[k.lower()])
        for k in missing_keys
        if k.lower() in lower_zh
    ]

    coverage = (len(matched) / len(en_keys)) if en_keys else 1.0
    if resolved_entry:
        print(f"ASAR entry    : {resolved_entry}")
    print(f"Upstream keys : {len(en_data)}")
    print(f"Matched keys  : {len(matched)} ({coverage:.2%})")
    print(f"Missing keys  : {len(missing_keys)}")
    if case_conflicts:
        print(f"Case conflicts: {len(case_conflicts)} -> {case_conflicts[:5]}")

    if args.out is not None:
        missing_payload = {k: en_data[k] for k in missing_keys}
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text(
            json.dumps(missing_payload, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
        print(f"Exported missing keys to: {args.out}")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
