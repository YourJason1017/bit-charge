"""Pick an installed iPhone using the newest available runtime, independent of future runner image names."""
import json, re, subprocess, sys
def list_items(name):
    return json.loads(subprocess.check_output(["xcrun","simctl","list",name,"available","-j"]))[name]
runtimes = list_items("devices")
phones = []
for runtime, devices in runtimes.items():
    match = re.search(r"\.iOS-(\d+)-(\d+)", runtime)
    if not match:
        continue
    version = tuple(int(v) for v in match.groups())
    for device in devices:
        name = device["name"]
        if device.get("isAvailable") and name.startswith("iPhone"):
            priority = int(name.endswith(" Pro")) * 3 + int("Max" not in name and "mini" not in name and "SE" not in name)
            phones.append((version, priority, name, device["udid"]))
if not phones:
    raise SystemExit("No available iPhone Simulator on this image.")
version, _, name, udid = max(phones)
print("Destination:", name, version, file=sys.stderr)
print(udid)
