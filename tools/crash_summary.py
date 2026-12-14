#!/usr/bin/env python3
"""Prints the reason and the crashed thread of the newest ShahidXR crash report."""
import glob
import json
import os
import sys

folder = os.path.expanduser("~/Library/Logs/DiagnosticReports")
reports = sorted(glob.glob(os.path.join(folder, "**", "*.ips"), recursive=True), key=os.path.getmtime)
reports = [r for r in reports if "ShahidXR" in os.path.basename(r) or "ShahidXR" in open(r, errors="ignore").read(400)]
if not reports:
    print("no crash report found")
    sys.exit(0)
path = reports[-1]
print("report:", os.path.basename(path))
text = open(path, errors="ignore").read()
try:
    header, body = text.split("\n", 1)
    data = json.loads(body)
except ValueError:
    print(text[:3000])
    sys.exit(0)
print("exception:", json.dumps(data.get("exception", {})))
print("termination:", json.dumps(data.get("termination", {}))[:600])
for key in ("asi", "lastExceptionBacktrace"):
    if key in data:
        print(key + ":", json.dumps(data[key])[:1500])
images = data.get("usedImages", [])
for thread in data.get("threads", []):
    if thread.get("triggered"):
        print("crashed thread:", thread.get("name", ""), thread.get("queue", ""))
        for frame in thread.get("frames", [])[:30]:
            image = images[frame["imageIndex"]].get("name", "?") if frame.get("imageIndex", -1) < len(images) else "?"
            print("  ", image, frame.get("symbol", hex(frame.get("imageOffset", 0))), frame.get("symbolLocation", ""),
                  frame.get("sourceFile", ""), frame.get("sourceLine", ""))
