#!/usr/bin/env bash
# Only for ephemeral GitHub-hosted Linux x64 runners. No repository token required.
set -euo pipefail
: "${RUNNER_TEMP:?}" "${GITHUB_PATH:?}" "${GITHUB_ENV:?}" "${JAVA_HOME_17_X64:?}"
[[ "$(uname -sm)" == "Linux x86_64" ]]
if ! ldconfig -p | grep -F 'libGL.so.1' >/dev/null; then
  sudo apt-get update -qq
  sudo apt-get install -y --no-install-recommends libgl1
fi

# GitHub mirror of HarmonyOS Command Line Tools. Verify each part against the
# pinned release asset digest before extracting or running any binaries.
version=6.1.1.280
url="https://github.com/ErBWs/ohos-sdk/releases/download/$version"
base=ohos-sdk-linux-amd64.tar.gz
mkdir -p "$RUNNER_TEMP/harmony-cli"
cd "$RUNNER_TEMP/harmony-cli"
for part in aa ab; do
  curl --fail --silent --show-error --location --proto '=https' --retry 4 \
    --connect-timeout 20 --max-time 480 "$url/$base.$part" -o "$base.$part"
done
sha256sum -c - <<'SHA256'
c9bc62586835cb952094349dfd5857a7387d80b34e72562ab8e930aa9bdae02b  ohos-sdk-linux-amd64.tar.gz.aa
fb964dc01cd385abc9f4d19eb96fa69f841e3a64b87ac94508ae48a8268cee06  ohos-sdk-linux-amd64.tar.gz.ab
SHA256
cat "$base.aa" "$base.ab" | tar -xzf - --no-same-owner
cli="$PWD/command-line-tools"
test -x "$cli/bin/hvigorw"
test -x "$cli/bin/ohpm"
test -d "$cli/sdk/default/hms"
jq '.data | { version, apiVersion }' "$cli/sdk/default/sdk-pkg.json"
printf '%s\n' "$cli/bin" "$cli/tool/node/bin" "$JAVA_HOME_17_X64/bin" >> "$GITHUB_PATH"
printf '%s\n' "JAVA_HOME=$JAVA_HOME_17_X64" "DEVECO_SDK_HOME=$cli/sdk" "HOS_SDK_HOME=$cli/sdk" >> "$GITHUB_ENV"
