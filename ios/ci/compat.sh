#!/usr/bin/env bash
# Keep the requested simulator runtime. Never substitute a different model or OS.
set -euo pipefail
cd "$(dirname "$0")/.."
case "$SIM_MAJOR" in
  16) version=16.4 ;;
  17) version=17.5 ;;
  18) version=18.5 ;;
  26) version=26.0 ;;
  *) echo "Unsupported compatibility target"; exit 2 ;;
esac
pattern="^iOS $SIM_MAJOR\."
if [[ -n "${SIM_MINOR:-}" ]]; then
    [[ "$SIM_MINOR" =~ ^[0-9]+$ ]] || exit 2
    version="$SIM_MAJOR.$SIM_MINOR"
    pattern="^iOS $SIM_MAJOR\.$SIM_MINOR "
fi
xcodebuild -version
xcrun simctl list runtimes
if ! xcrun simctl list runtimes available | grep -E "$pattern" >/dev/null; then
    echo "Requesting the official iOS $version simulator runtime from Apple"
    mkdir -p build/logs
    if ! xcodebuild -downloadPlatform iOS -buildVersion "$version" >build/logs/runtime.log 2>&1; then
        tr '\r' '\n' <build/logs/runtime.log | tail -15 | cut -c 1-260
        exit 1
    fi
    xcrun simctl list runtimes
fi
python3 ci/simulator.py
