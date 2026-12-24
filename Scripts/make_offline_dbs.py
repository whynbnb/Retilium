#!/usr/bin/env python3
"""Builds the compact, memory-mapped offline databases shipped with Retilium.

Inputs (kept under Scripts/ as the editable sources):
  Scripts/oui.json           IEEE MA-L vendor registry (6-hex-digit prefix -> vendor)
  Scripts/apple-models.json  Apple model identifier -> marketing name

Outputs (bundled with the app):
  Retilium/Resources/oui.bin
  Retilium/Resources/apple-models.bin

Binary layout read by CompactStringMap:
  magic "RSM1" (4 bytes)
  record count (UInt32 LE)
  records[count]: keyOffset (UInt32 LE), valueOffset (UInt32 LE)
  key blob length (UInt32 LE)
  key blob: NUL-terminated UTF-8 keys, sorted ascending, concatenated
  value blob: NUL-terminated UTF-8 values (deduplicated), referenced by valueOffset

At runtime each file is mapped read-only and searched with a binary search, so the ~40k
vendor names and Apple model table add no heap objects and need no JSON decoding.
"""
from pathlib import Path
import json
import struct

ROOT = Path(__file__).resolve().parent.parent
RESOURCES = ROOT / "Retilium" / "Resources"

EXACT = {
    "Apple, Inc.": "Apple",
    "Apple Inc.": "Apple",
    "Google, Inc.": "Google",
    "Google LLC": "Google",
    "Microsoft Corporation": "Microsoft",
    "Hewlett Packard": "HP",
    "Hewlett-Packard Company": "HP",
    "Intel Corporate": "Intel",
    "Samsung Electronics Co.,Ltd": "Samsung",
    "Samsung Electronics Co., Ltd.": "Samsung",
    "Xiaomi Communications Co Ltd": "Xiaomi",
    "HUAWEI TECHNOLOGIES CO.,LTD": "Huawei",
    "Hangzhou Hikvision Digital Technology Co.,Ltd.": "Hikvision",
    "Espressif Inc.": "Espressif",
}
SUFFIXES = [
    ", Inc.", " Inc.", ", LLC", " LLC", " Corporation", " Corp.", " Co., Ltd.", " Co.,Ltd.",
    " Co., Ltd", " Co.,Ltd", " LTD.", " Ltd.", " Limited", " GmbH", " S.A.", " S.p.A.",
    " Technologies Co., Ltd.", " Technology Co., Ltd.",
]


def shorten(raw: str) -> str:
    name = raw.strip()
    if name in EXACT:
        return EXACT[name]
    for suffix in SUFFIXES:
        if name.endswith(suffix):
            name = name[: -len(suffix)]
            break
    if len(name) > 42:
        name = name[:40] + "…"
    return name


def write_table(target: Path, entries: dict[str, str]) -> None:
    keys = sorted(entries)
    value_offsets: dict[str, int] = {}
    value_blob = bytearray()
    for key in keys:
        value = entries[key]
        if value not in value_offsets:
            value_offsets[value] = len(value_blob)
            value_blob.extend(value.encode("utf-8"))
            value_blob.append(0)

    key_blob = bytearray()
    records = bytearray()
    for key in keys:
        key_offset = len(key_blob)
        key_blob.extend(key.encode("utf-8"))
        key_blob.append(0)
        records.extend(struct.pack("<II", key_offset, value_offsets[entries[key]]))

    out = bytearray()
    out.extend(b"RSM1")
    out.extend(struct.pack("<I", len(keys)))
    out.extend(records)
    out.extend(struct.pack("<I", len(key_blob)))
    out.extend(key_blob)
    out.extend(value_blob)
    target.write_bytes(out)
    print(f"Wrote {target.relative_to(ROOT)}: {len(keys)} entries, {len(out)} bytes")


def build_oui() -> None:
    raw = json.loads((ROOT / "Scripts" / "oui.json").read_text(encoding="utf-8"))
    entries = {}
    for key, value in raw.items():
        clean_key = key.strip().upper()
        if len(clean_key) != 6 or any(c not in "0123456789ABCDEF" for c in clean_key):
            raise SystemExit(f"Unexpected OUI key: {key!r}")
        entries[clean_key] = shorten(value)
    write_table(RESOURCES / "oui.bin", entries)


def build_apple_models() -> None:
    raw = json.loads((ROOT / "Scripts" / "apple-models.json").read_text(encoding="utf-8"))
    entries = {}
    for key, value in raw.items():
        lower = key.strip().lower()
        if not lower:
            continue
        if lower in entries:
            raise SystemExit(f"Duplicate Apple model identifier: {key!r}")
        entries[lower] = value.strip()
    write_table(RESOURCES / "apple-models.bin", entries)


if __name__ == "__main__":
    build_oui()
    build_apple_models()
