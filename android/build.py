#!/usr/bin/env python3
"""Build an Android test APK from this checkout. Standard SDK, JDK 17, Python 3.10+."""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parent
APP = ROOT / "app/src/main"
OUT = ROOT / "build"
PACKAGE = "cn.campus.bitpower"
SDK = Path(os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT") or "android-sdk")
TOOLS = Path(os.environ.get("BIT_TOOLS", SDK / "build-tools/35.0.0")).resolve()
PLATFORM = Path(os.environ.get("BIT_ANDROID", SDK / "platforms/android-35/android.jar")).resolve()
WIN = os.name == "nt"
EXE = ".exe" if WIN else ""


def jdk(tool):
    if os.environ.get("JAVA_HOME"):
        return Path(os.environ["JAVA_HOME"]) / "bin" / (tool + EXE)
    return shutil.which(tool) or tool


def run(*argv):
    subprocess.run(list(map(str, argv)), check=True, cwd=ROOT)


def tests():
    jar = Path(os.environ.get("JSON_JAR", OUT / "json.jar")).resolve()
    if not jar.is_file():
        sys.exit("Set JSON_JAR to a local org.json:json jar for host-side tests.")
    target = OUT / "host"
    target.mkdir(parents=True, exist_ok=True)
    sources = APP / "java" / PACKAGE.replace(".", "/")
    types = ["PhoneInbox", "QuestionGate", "MobileFeishu", "Feed", "Campus", "Jump"]
    run(jdk("javac"), "-encoding", "UTF-8", "-cp", jar, "-d", target,
        *(sources / (name + ".java") for name in types), ROOT / "tests/PhoneTest.java")
    run(jdk("java"), "-ea", "-cp", os.pathsep.join(map(str, (target, jar))), PACKAGE + ".PhoneTest")


def build():
    if not (TOOLS / "lib/d8.jar").is_file() or not PLATFORM.is_file():
        sys.exit("Install Android platform 35 and Build Tools 35.0.0. Set ANDROID_HOME or BIT_ANDROID and BIT_TOOLS.")
    OUT.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=OUT) as tmp:
        work = Path(tmp)
        gen, classes, dex = [work / folder for folder in ("generated", "classes", "dex")]
        for folder in (gen, classes, dex):
            folder.mkdir()
        aapt = TOOLS / ("aapt2" + EXE)
        base = work / "base.apk"
        run(aapt, "compile", "--dir", APP / "res", "-o", work / "resources.zip")
        run(aapt, "link", "-I", PLATFORM, "--custom-package", PACKAGE, "--manifest", APP / "AndroidManifest.xml",
            "--java", gen, "-A", APP / "assets", "-o", base, work / "resources.zip")
        run(jdk("javac"), "-encoding", "UTF-8", "-source", "8", "-target", "8", "-bootclasspath",
            str(TOOLS / "core-lambda-stubs.jar") + os.pathsep + str(PLATFORM), "-d", classes,
            *sorted((APP / "java").rglob("*.java")), *gen.rglob("*.java"))
        run(jdk("jar"), "cf", work / "classes.jar", "-C", classes, ".")
        run(jdk("java"), "-cp", TOOLS / "lib/d8.jar", "com.android.tools.r8.D8",
            "--min-api", "26", "--lib", PLATFORM, "--output", dex, work / "classes.jar")
        with zipfile.ZipFile(base, "a", compression=zipfile.ZIP_DEFLATED) as archive:
            for file in dex.glob("classes*.dex"):
                archive.write(file, file.name)
        aligned = work / "aligned.apk"
        run(TOOLS / ("zipalign" + EXE), "-f", "4", base, aligned)
        # A local development key. It must never be used for production distribution.
        key = OUT / "local-debug.keystore"
        if not key.exists():
            run(jdk("keytool"), "-genkeypair", "-alias", "androiddebugkey", "-keystore", key,
                "-storepass", "android", "-keypass", "android", "-keyalg", "RSA",
                "-keysize", "2048", "-validity", "9000", "-dname", "CN=Android Debug,O=Android,C=US")
        apk = OUT / "bit-charge-debug.apk"
        signer = [jdk("java"), "-jar", TOOLS / "lib/apksigner.jar"]
        run(*signer, "sign", "--ks", key, "--ks-pass", "pass:android", "--ks-key-alias", "androiddebugkey",
            "--v4-signing-enabled", "false", "--out", apk, aligned)
        run(*signer, "verify", "--verbose", apk)
        print("Debug build:", apk)


if __name__ == "__main__":
    if sys.argv[1:] == ["test"]:
        tests()
    elif not sys.argv[1:]:
        build()
    else:
        sys.exit("Usage: python build.py [test]")
