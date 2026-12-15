"""Choose a device on an installed runtime, or create one after a runtime import."""
import json
import os
import re
import subprocess
import sys

family = os.environ.get("SIM_DEVICE", "iPhone")
major = os.environ.get("SIM_MAJOR", "")
if family not in ("iPhone", "iPad") or (major and not major.isdigit()):
    raise SystemExit("Expected iPhone or iPad, optionally with a numeric OS major")


def versions():
    listing = subprocess.check_output(["xcrun", "simctl", "list", "runtimes", "-j"])
    result = []
    for item in json.loads(listing)["runtimes"]:
        name = item["identifier"]
        version = re.search(r"\.iOS-(\d+)-(\d+)", name)
        if not version or not item.get("isAvailable"):
            continue
        if major and version[1] != major:
            continue
        result.append(((int(version[1]), int(version[2])), name))
    return sorted(result, reverse=True)


runtimes = versions()
if not runtimes:
    raise SystemExit("No available iOS " + major + " simulator runtime on this image.")
devices = json.loads(subprocess.check_output(["xcrun","simctl","list","devices","available","-j"]))["devices"]
version, runtime = runtimes[0]
candidates = []
for device in devices.get(runtime, []):
    name = device["name"]
    if device.get("isAvailable") and name.startswith(family):
        if family == "iPhone":
            priority = 3 * int(name.endswith(" Pro")) + int(not any(x in name for x in ["Max", "mini", "SE"]))
        else:
            priority = 4 * int("11-inch" in name) + 2 * int("Air" in name) + int("mini" not in name)
        candidates.append((priority, name, device["udid"]))
if candidates:
    _, name, udid = max(candidates)
else:
    name = "BitCharge " + family
    kind = "iPad-Air-5th-generation" if family == "iPad" else "iPhone-13"
    udid = subprocess.check_output(["xcrun","simctl","create",name,
                                    "com.apple.CoreSimulator.SimDeviceType." + kind,runtime], text=True).strip()
if not re.fullmatch(r"[0-9a-fA-F-]{36}", udid):
    raise SystemExit("Invalid simulator identifier")
print("Destination:", name, version, file=sys.stderr)
print(udid)
