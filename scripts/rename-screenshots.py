#!/usr/bin/env python3
"""Give files from `xcresulttool export attachments` readable, unique names.

Usage: rename-screenshots.py EXPORT_DIR
"""
import json
import re
import sys
from pathlib import Path

# Xcode appends "_<index>_<UUID>" to the attachment name.
SUFFIX = re.compile(r"_\d+_[0-9A-Fa-f]{8}(?:-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}")

folder = Path(sys.argv[1])
attachments = [a for test in json.loads((folder / "manifest.json").read_text()) for a in test["attachments"]]
# Compared without case: the default macOS volume ignores it.
taken = {p.name.lower() for p in folder.iterdir()}
for item in sorted(attachments, key=lambda a: a.get("timestamp", 0)):
    old = folder / item["exportedFileName"]
    ext = old.suffix
    # A dot in the attachment name ("clip-3.20") ends up after the UUID, so keep what follows it.
    name = SUFFIX.sub("", item["suggestedHumanReadableName"]).removesuffix(ext)
    name = re.sub(r"[^A-Za-z0-9._-]+", "-", name).strip(".-") or "screenshot"
    new, n = name + ext, 1
    while new.lower() in taken:
        n += 1
        new = f"{name}-{n}{ext}"
    taken.add(new.lower())
    old.rename(folder / new)
