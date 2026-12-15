#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/output build/logs
root="$PWD/build"
out="$root/output"
sim="$root/dd/Build/Products/Release-iphonesimulator/BitCharge.app"
project=(-project BitCharge.xcodeproj -scheme BitCharge -derivedDataPath "$root/dd")
run_xcode(){
    local phase="$1"
    shift
    if ! xcodebuild "${project[@]}" "$@" >"$root/logs/$phase.log" 2>&1; then
        grep -E 'error:|fatal error|warning:|[Tt]est [Cc]ase|failed|Assertion' "$root/logs/$phase.log" | tail -90 || true
        tail -24 "$root/logs/$phase.log"
        return 1
    fi
    grep -E 'warning:|[Tt]est [Cc]ase|Executed [0-9]+ test|SUCCEEDED' "$root/logs/$phase.log" | tail -35 || true
}

phase="${1:-all}"
case "$phase" in
    all|device|simulator|boot|ui) ;;
    *) echo "Expected device, simulator, boot or ui"; exit 2 ;;
esac

if [[ "$phase" == "all" || "$phase" == "device" ]]; then
    plutil -lint BitCharge/Info.plist BitCharge/PrivacyInfo.xcprivacy
    xcodebuild -list -project BitCharge.xcodeproj
    run_xcode device -configuration Release -destination 'generic/platform=iOS' \
        CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY='' build
    app="$root/dd/Build/Products/Release-iphoneos/BitCharge.app"
    test -x "$app/BitCharge"
    test -f "$app/stations.json"
    test -f "$app/Assets.car"
    test -f "$app/PrivacyInfo.xcprivacy"
    test -s "$app/Metadata.appintents/extract.actionsdata"
    test ! -e "$app/embedded.mobileprovision"
    test ! -e "$app/_CodeSignature"
    xcrun vtool -show-build "$app/BitCharge" | tee "$root/logs/device-platform.txt"
    grep -Eq 'platform +IOS$' "$root/logs/device-platform.txt"
    mkdir -p "$root/ipa/Payload"
    ditto "$app" "$root/ipa/Payload/BitCharge.app"
    (cd "$root/ipa" && ditto -c -k --norsrc --keepParent Payload "$out/BitCharge-iOS-4.6-unsigned.ipa")
    unzip -tq "$out/BitCharge-iOS-4.6-unsigned.ipa"
    python3 ci/verify_ipa.py "$out/BitCharge-iOS-4.6-unsigned.ipa"
fi

if [[ "$phase" == "all" || "$phase" == "simulator" ]]; then
    run_xcode simulator -configuration Release -destination 'generic/platform=iOS Simulator' \
        ONLY_ACTIVE_ARCH=NO 'ARCHS=arm64 x86_64' build

    test -x "$sim/BitCharge"
    xcrun vtool -show-build "$sim/BitCharge" | tee "$root/logs/simulator-platform.txt"
    grep -Eq 'platform +IOSSIMULATOR$' "$root/logs/simulator-platform.txt"
    ditto -c -k --norsrc --keepParent "$sim" "$out/BitCharge-iOS-4.6-simulator.zip"
    (cd "$out" && shopt -s nullglob && shasum -a 256 *.ipa *.zip > SHA256.txt)
    cat "$out/SHA256.txt"
fi

if [[ "$phase" == "all" || "$phase" == "boot" ]]; then
    udid=$(python3 ci/simulator.py)
    echo "Using $udid"
    xcrun simctl boot "$udid" || xcrun simctl list devices booted
    # A fresh simulator may spend several minutes in system migration.
    xcrun simctl bootstatus "$udid" -b | awk '/Finished|Failed|Error|error/ || NR % 120 == 1 {print; fflush()}'
    if xcrun simctl get_app_container "$udid" cn.campus.bitpower app >/dev/null 2>&1; then
        echo "Choose a clean test simulator. An existing installation was left untouched."
        exit 1
    fi
    xcrun simctl ui "$udid" appearance "${SIM_APPEARANCE:-light}"
    if [[ -n "${SIM_TEXT:-}" ]]; then
        xcrun simctl ui "$udid" content_size "$SIM_TEXT"
    fi
    xcrun simctl ui "$udid" appearance
    xcrun simctl ui "$udid" content_size
    # Exercise the exact ZIP given to testers, preserving permissions and the simulator code signature.
    unpacked=$(mktemp -d "$root/installed.XXXXXX")
    ditto -x -k "$out/BitCharge-iOS-4.6-simulator.zip" "$unpacked"
    cmp "$sim/BitCharge" "$unpacked/BitCharge.app/BitCharge"
    codesign --verify "$unpacked/BitCharge.app"
    xcrun simctl install "$udid" "$unpacked/BitCharge.app"
    xcrun simctl get_app_container "$udid" cn.campus.bitpower app
    xcrun simctl launch "$udid" cn.campus.bitpower
    # Fail if the actual packaged Release app crashes during launch, before running Debug-only UI fixtures.
    sleep 5
    xcrun simctl terminate "$udid" cn.campus.bitpower
    echo "Release package launch verified"
    echo "$udid" > "$root/udid"
    xcrun simctl uninstall "$udid" cn.campus.bitpower
fi

if [[ "$phase" == "all" || "$phase" == "ui" ]]; then
    udid=$(cat "$root/udid")
    results="$root/Journey-$(date +%s)"
    run_xcode uitest -configuration Debug -destination "platform=iOS Simulator,id=$udid" \
        -parallel-testing-enabled NO -maximum-concurrent-test-simulator-destinations 1 \
        -resultBundlePath "$results.xcresult" test
    xcrun xcresulttool export attachments --path "$results.xcresult" --output-path "$results-attachments"
    python3 ci/screens.py "$results-attachments"
fi
