#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/output build/logs
root="$PWD/build"
out="$root/output"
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

plutil -lint BitCharge/Info.plist BitCharge/PrivacyInfo.xcprivacy
xcodebuild -list -project BitCharge.xcodeproj
run_xcode device -configuration Release -destination 'generic/platform=iOS' \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY='' build
app="$root/dd/Build/Products/Release-iphoneos/BitCharge.app"
test -x "$app/BitCharge"
test -f "$app/stations.json"
test -f "$app/Assets.car"
test ! -e "$app/embedded.mobileprovision"
test ! -e "$app/_CodeSignature"
xcrun vtool -show-build "$app/BitCharge" | tee "$root/logs/device-platform.txt"
grep -Eq 'platform +IOS$' "$root/logs/device-platform.txt"
mkdir -p "$root/ipa/Payload"
ditto "$app" "$root/ipa/Payload/BitCharge.app"
(cd "$root/ipa" && ditto -c -k --norsrc --keepParent Payload "$out/BitCharge-iOS-4.6-unsigned.ipa")
unzip -tq "$out/BitCharge-iOS-4.6-unsigned.ipa"

run_xcode simulator -configuration Release -destination 'generic/platform=iOS Simulator' \
    ONLY_ACTIVE_ARCH=NO 'ARCHS=arm64 x86_64' build
sim="$root/dd/Build/Products/Release-iphonesimulator/BitCharge.app"
test -x "$sim/BitCharge"
xcrun vtool -show-build "$sim/BitCharge" | tee "$root/logs/simulator-platform.txt"
grep -Eq 'platform +IOSSIMULATOR$' "$root/logs/simulator-platform.txt"
ditto -c -k --norsrc --keepParent "$sim" "$out/BitCharge-iOS-4.6-simulator.zip"
(cd "$out" && shasum -a 256 *.ipa *.zip > SHA256.txt)
cat "$out/SHA256.txt"

udid=$(python3 ci/simulator.py)
echo "Using $udid"
xcrun simctl boot "$udid" || xcrun simctl list devices booted
xcrun simctl bootstatus "$udid" -b
xcrun simctl ui "$udid" appearance light
xcrun simctl install "$udid" "$sim"
xcrun simctl get_app_container "$udid" cn.campus.bitpower app
xcrun simctl uninstall "$udid" cn.campus.bitpower

run_xcode uitest -configuration Debug -destination "platform=iOS Simulator,id=$udid" \
    -parallel-testing-enabled NO -maximum-concurrent-test-simulator-destinations 1 \
    -resultBundlePath "$root/Journey.xcresult" test
xcrun xcresulttool export attachments --path "$root/Journey.xcresult" --output-path "$root/attachments"
python3 ci/screens.py
