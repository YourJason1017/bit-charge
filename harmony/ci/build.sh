#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
java -version
node -v
ohpm -v
hvigorw -v
ohpm install --all
hvigorw assembleHap --mode module -p product=default -p module=entry@default \
  -p buildMode=release --no-daemon --stacktrace
