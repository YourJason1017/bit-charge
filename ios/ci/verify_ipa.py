"""Verify the shipped device binary as well as Xcode's final, compiled Info.plist."""
from pathlib import Path
import json
import plistlib
import struct
import sys
import zipfile


def check(ok, message):
    if not ok:
        raise ValueError(message)


def verify(path):
    app = "Payload/BitCharge.app/"
    with zipfile.ZipFile(path) as z:
        check(z.testzip() is None, "IPA CRC")
        check(len(z.namelist()) == len(set(z.namelist())), "duplicate entries")
        info = plistlib.loads(z.read(app + "Info.plist"))
        check(info["CFBundleIdentifier"] == "cn.campus.bitpower", "bundle ID")
        check(sorted(info["UIDeviceFamily"]) == [1, 2], "expected iPhone and iPad")
        check(info["MinimumOSVersion"] == "16.0", "minimum iOS/iPadOS version")
        check(info["DTPlatformName"] == "iphoneos", "expected device build")
        check(set(info.get("UIRequiredDeviceCapabilities", [])) <= {"arm64"}, "unexpected hardware restriction")
        check(not info.get("UIRequiresFullScreen"), "iPad multitasking disabled")
        check(set(info["UISupportedInterfaceOrientations~ipad"]) ==
              {"UIInterfaceOrientation" + o for o in ("Portrait", "PortraitUpsideDown", "LandscapeLeft", "LandscapeRight")},
              "missing iPad orientations")
        check(info["BGTaskSchedulerPermittedIdentifiers"] == ["cn.campus.bitpower.refresh"], "refresh ID")
        check("fetch" in info["UIBackgroundModes"], "background refresh")
        check(all("_CodeSignature/" not in f and not f.endswith("embedded.mobileprovision") for f in z.namelist()),
              "expected unsigned IPA")
        for name in ["Assets.car", "Metadata.appintents/extract.actionsdata", "PrivacyInfo.xcprivacy"]:
            check(z.getinfo(app + name).file_size > 0, "missing " + name)
        sites = json.loads(z.read(app + "stations.json"))
        check(sites == json.loads((Path(__file__).resolve().parents[1] / "BitCharge" / "stations.json").read_bytes()),
              "station catalog mismatch")
        binary = z.read(app + info["CFBundleExecutable"])
    magic, cpu, _, kind, count, size = struct.unpack_from("<6I", binary)
    check((magic, cpu, kind) == (0xFEEDFACF, 0x0100000C, 2), "expected arm64 device executable")
    pos = 32
    versions = []
    for _ in range(count):
        cmd, length = struct.unpack_from("<II", binary, pos)
        check(8 <= length <= size + 32 - pos, "invalid load command")
        if cmd == 0x32:
            versions.append(struct.unpack_from("<II", binary, pos+8))
        check(cmd != 0x1D, "unexpected LC_CODE_SIGNATURE")
        pos += length
    check(pos == size + 32 and versions == [(2, 16 << 16)], "expected iOS device, minimum 16.0 in Mach-O")
    print(f"Universal IPA verified: arm64, iPhone + iPad, minimum 16.0, "
          f"{info['CFBundleShortVersionString']} ({info['CFBundleVersion']}), unsigned.")


if __name__ == "__main__":
    verify(Path(sys.argv[1]))
