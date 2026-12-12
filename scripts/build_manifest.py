#!/usr/bin/env python3
"""Generate dist/manifest.json with SHA256 integrity metadata for dist/zh-CN.json."""

from __future__ import annotations

import hashlib
import json
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
DICT_PATH = ROOT / "dist" / "zh-CN.json"
MANIFEST_PATH = ROOT / "dist" / "manifest.json"
VERSION = "2.1.0"


def main() -> int:
    raw = DICT_PATH.read_bytes()
    if raw.startswith(b"\xef\xbb\xbf"):
        raise ValueError("dist/zh-CN.json must not contain a UTF-8 BOM")

    data = json.loads(raw.decode("utf-8"))
    if not isinstance(data, dict):
        raise ValueError("dist/zh-CN.json must contain a JSON object")

    cjk_count = sum(
        1
        for val in data.values()
        if isinstance(val, str) and any("\u4e00" <= ch <= "\u9fff" for ch in val)
    )
    sha256_hex = hashlib.sha256(raw).hexdigest().lower()

    manifest = {
        "project": "Claude-Desktop-Chinese",
        "version": VERSION,
        "file": "dist/zh-CN.json",
        "sha256": sha256_hex,
        "bytes": len(raw),
        "key_count": len(data),
        "cjk_count": cjk_count,
        "cjk_ratio": round(cjk_count / len(data), 4) if data else 0.0,
    }
    MANIFEST_PATH.write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    print(f"[OK] Generated {MANIFEST_PATH} (keys={len(data)}, sha256={sha256_hex[:12]}...)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
