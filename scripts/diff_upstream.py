#!/usr/bin/env python3
"""Compare an upstream Claude Desktop en-US.json against dist/zh-CN.json and extract missing keys."""

from __future__ import annotations

import argparse
import collections
import json
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
DEFAULT_DICT = ROOT / "dist" / "zh-CN.json"


def load_json(path: Path) -> dict[str, str]:
    with path.open("r", encoding="utf-8-sig") as fh:
        data = json.load(fh)
    if not isinstance(data, dict):
        raise ValueError(f"Expected JSON object in {path}, got {type(data).__name__}")
    return {str(k): str(v) for k, v in data.items()}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("upstream", type=Path, help="Path to official upstream en-US.json")
    parser.add_argument("--dict", dest="dict_path", type=Path, default=DEFAULT_DICT, help="Path to zh-CN.json dictionary")
    parser.add_argument("--out", type=Path, default=None, help="Optional output path for missing keys JSON")
    args = parser.parse_args()

    if not args.upstream.is_file():
        print(f"[ERROR] Upstream file not found: {args.upstream}", file=sys.stderr)
        return 1
    if not args.dict_path.is_file():
        print(f"[ERROR] Dictionary file not found: {args.dict_path}", file=sys.stderr)
        return 1

    en_data = load_json(args.upstream)
    zh_data = load_json(args.dict_path)

    en_keys = set(en_data)
    zh_keys = set(zh_data)
    matched = en_keys & zh_keys
    missing_keys = sorted(en_keys - zh_keys)

    # Detect case-insensitive key collisions between upstream keys and dict keys
    lower_zh = collections.defaultdict(list)
    for k in zh_data:
        lower_zh[k.lower()].append(k)
    case_conflicts = [
        (k, lower_zh[k.lower()])
        for k in missing_keys
        if k.lower() in lower_zh
    ]

    coverage = (len(matched) / len(en_keys)) if en_keys else 1.0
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
