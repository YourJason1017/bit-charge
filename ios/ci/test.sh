#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
xcodebuild -version
xcrun swiftc -parse-as-library -swift-version 5 \
  BitCharge/{Campus,Monitoring,PrivateSettings,Network,WeChat}.swift Tests/CoreTests.swift \
  -o build/CoreTests
./build/CoreTests
