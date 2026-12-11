#!/usr/bin/env python3
"""Prints why each test process crashed, from the crash reports the system wrote. For a failed run on a build machine."""
import glob, json, os, sys

for path in sorted(glob.glob(os.path.expanduser("~/Library/Logs/DiagnosticReports/*.ips"))):
    with open(path) as file:
        header, _, body = file.read().partition("\n")
    try:
        report = json.loads(body)
    except ValueError:
        continue
    images = report.get("usedImages", [])
    print(f"== {os.path.basename(path)}: {json.loads(header).get('app_name')}")
    for key in ("exception", "termination", "asi"):
        if key in report:
            print(f"{key}: {json.dumps(report[key])}")
    stacks = [("last exception", report.get("lastExceptionBacktrace", []))]
    stacks += [("crashed thread", t.get("frames", [])) for t in report.get("threads", []) if t.get("triggered")]
    for name, frames in stacks:
        if frames:
            print(f"-- {name}")
        for frame in frames[:40]:
            image = images[frame["imageIndex"]].get("name", "?") if frame.get("imageIndex", -1) < len(images) else "?"
            print(f"  {image}  {frame.get('symbol', hex(frame.get('imageOffset', 0)))}")
sys.stdout.flush()
