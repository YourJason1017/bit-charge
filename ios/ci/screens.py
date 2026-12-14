"""Keep only our explicitly named offline screenshots. Never upload the full simulator logs."""
from pathlib import Path
import json, shutil, subprocess
root = Path("build/attachments")
dest = Path("build/output/screenshots")
dest.mkdir(parents=True, exist_ok=True)
manifest = json.loads((root / "manifest.json").read_text())
wanted = {"01-home", "02-finder", "03-settings"}
found = set()
for test in manifest:
    for item in test.get("attachments", []):
        label = item.get("suggestedHumanReadableName","")
        for name in wanted:
            if name not in label:
                continue
            image = root / item["exportedFileName"]
            target = dest / (name + ".png")
            subprocess.run(["sips","-s","format","png",str(image),"--out",str(target)],check=True)
            found.add(name)
if found != wanted:
    print("Screenshot names:",[item.get("suggestedHumanReadableName") for t in manifest for item in t.get("attachments",[])][:15])
    raise RuntimeError("Missing screenshots: " + str(wanted - found))
