#!/usr/bin/env python3
"""Replace temporary external-asset markers with immutable Nexitfy raw URLs."""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RESOURCES = ROOT / "resources"
PENDING = RESOURCES / "frozen-catalog.pending.json"
OUTPUT = RESOURCES / "frozen-catalog.json"
PREFIX = "__NEXITFY_FROZEN_ASSET__:"
BASE = "https://raw.githubusercontent.com/Xslma19A/Nexitfy"
ASSET_DIR = (RESOURCES / "frozen-assets").resolve()


def main() -> None:
    if len(sys.argv) != 2 or not re.fullmatch(r"[0-9a-f]{40}", sys.argv[1]):
        raise SystemExit("Usage: pin-frozen-assets.py <40-character-assets-commit-sha>")
    assets_commit = sys.argv[1]
    data = json.loads(PENDING.read_text(encoding="utf-8"))
    pinned = 0

    def pin(value: str) -> str:
        nonlocal pinned
        if not value.startswith(PREFIX):
            return value
        relative = value[len(PREFIX):].replace("\\", "/")
        path = (RESOURCES / relative).resolve()
        if not path.is_relative_to(ASSET_DIR) or not path.is_file():
            raise RuntimeError(f"Frozen external asset is missing or outside the asset directory: {relative}")
        pinned += 1
        return f"{BASE}/{assets_commit}/Marketplace/source/resources/{relative}"

    for repo in data.get("repositories", {}).values():
        for manifest in repo.get("manifests", []):
            for key in ("main", "usercss", "schemes"):
                value = manifest.get(key)
                if isinstance(value, str):
                    manifest[key] = pin(value)
            includes = manifest.get("include")
            if isinstance(includes, list):
                manifest["include"] = [pin(value) if isinstance(value, str) else value for value in includes]

    data["assets_commit"] = assets_commit
    OUTPUT.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    PENDING.unlink(missing_ok=True)
    print(f"Pinned {pinned} external Marketplace code/style references to commit {assets_commit}")
    print(f"Wrote {OUTPUT} ({OUTPUT.stat().st_size:,} bytes)")


if __name__ == "__main__":
    main()
