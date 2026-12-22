#!/usr/bin/env python3
"""Sample metrics only on the explicitly selected emulator. Start playback before running."""
import csv, subprocess, re, sys, time, os
if not os.environ.get("ANDROID_SERIAL","").startswith("emulator-"):
    raise SystemExit("Select the test emulator via ANDROID_SERIAL")
def adb(*args):
    return subprocess.check_output(["adb","shell",*args],text=True,timeout=15)
pkg="local.hearclip.android"
t0=time.monotonic()
out=csv.writer(sys.stdout)
out.writerow(["seconds","pid","PSS_KiB","RSS_KiB","Java_PSS_KiB","Native_PSS_KiB","projection","media"])
for i in range(21):
    time.sleep(max(0,t0+30*i-time.monotonic()))
    memory=adb("dumpsys","meminfo",pkg)
    row=[round(time.monotonic()-t0,1),adb("pidof",pkg).strip()]
    for tag in ("TOTAL PSS","TOTAL RSS","Java Heap","Native Heap"):
        row.append(int(re.search(tag+r":\s+(\d+)",memory)[1]))
    row.extend([pkg in adb("dumpsys","media_projection"),"state:started attr:AudioAttributes: usage=USAGE_MEDIA" in adb("dumpsys","audio")])
    out.writerow(row)
    sys.stdout.flush()
    if not all(row[-2:]):
        raise SystemExit("Capture or playback stopped early")
