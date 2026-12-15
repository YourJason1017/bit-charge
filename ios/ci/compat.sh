#!/usr/bin/env bash
# Use a GitHub-hosted Mac for one requested simulator version; never substitute a different major.
set -euo pipefail
cd "$(dirname "$0")/.."
case "$SIM_MAJOR" in
  16) version=16.4 ;;
  17) version=17.5 ;;
  18) version=18.5 ;;
  *) echo "Unsupported compatibility target"; exit 2 ;;
esac
xcodebuild -version
xcrun simctl list runtimes
if ! xcrun simctl list runtimes available | grep -E "^iOS $SIM_MAJOR\." >/dev/null; then
    echo "Requesting the official iOS $version simulator runtime from Apple"
    mkdir -p build/logs
    if ! xcodebuild -downloadPlatform iOS -buildVersion "$version" >build/logs/runtime.log 2>&1; then
        tr '\r' '\n' <build/logs/runtime.log | tail -15 | cut -c 1-260
        exit 1
    fi
    xcrun simctl list runtimes
fi
python3 ci/simulator.py
