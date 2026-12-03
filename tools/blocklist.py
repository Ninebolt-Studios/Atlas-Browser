#!/usr/bin/env python3
"""Writes tools/blocklist.txt into each Atlas app, between the BLOCKLIST markers."""
import pathlib, re
root = pathlib.Path(__file__).resolve().parent.parent
domains = [l.strip() for l in (root / "tools/blocklist.txt").read_text().splitlines() if l.strip() and not l.startswith("#")]
assert len(domains) == len(set(domains)), "duplicates in blocklist.txt"

def wrap(items, indent, per=4):
    rows = [", ".join(items[i:i + per]) for i in range(0, len(items), per)]
    return (",\n" + indent).join(rows)

targets = {
    "windows/MainWindow.cs": lambda ind: ind + wrap([f'"{d}"' for d in domains], ind),
    "android/app/src/main/java/com/ninebolt/atlas/MainActivity.kt": lambda ind: ind + wrap([f'"{d}"' for d in domains], ind),
    "ios/Atlas.swiftpm/ContentBlocker.swift": lambda ind: ind + wrap([f'"{d}"' for d in domains], ind),
}
for rel, fmt in targets.items():
    p = root / rel
    s = p.read_text()
    m = re.search(r"(\n([ \t]*)// BLOCKLIST START[^\n]*\n)(.*?)(\n[ \t]*// BLOCKLIST END)", s, re.S)
    if not m:
        raise SystemExit(f"markers missing in {rel}")
    s = s[:m.start(3)] + fmt(m.group(2)) + s[m.end(3):]
    p.write_text(s)
    print(f"{rel}: {len(domains)} domains")
