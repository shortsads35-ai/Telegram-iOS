#!/bin/bash
# Builds the app for the iOS Simulator on a personal Mac: no certificates, no keychain changes.
# Run from anywhere; everything is kept in ~/tt-messenger.
set -euo pipefail

BASE="$HOME/tt-messenger"
REPO="$BASE/telegram-ios"
CONFIG="$BASE/configuration.json"
LOG="$BASE/build.log"
BRANCH="claude/baseline-build"
export GIT_TERMINAL_PROMPT=0

mkdir -p "$BASE"

echo "== 1/3 Source code"
if [ ! -d "$REPO/.git" ]; then
    git clone --depth 1 --branch "$BRANCH" https://github.com/shortsads35-ai/Telegram-iOS.git "$REPO"
else
    git -C "$REPO" pull --ff-only
fi
cd "$REPO"
git submodule update --init --recursive --depth 1 --jobs 4

echo "== 2/3 Settings"
if [ ! -f "$CONFIG" ]; then
    read -r -p "api_id (my.telegram.org/apps): " API_ID
    read -r -s -p "api_hash (hidden while typing): " API_HASH
    echo
    [[ "$API_ID" =~ ^[0-9]+$ ]] || { echo "api_id must be a number"; exit 1; }
    [[ "$API_HASH" =~ ^[0-9a-f]{32}$ ]] || { echo "api_hash must be 32 characters, 0-9 and a-f"; exit 1; }
    (umask 077; API_ID="$API_ID" API_HASH="$API_HASH" python3 - "$CONFIG" <<'PY'
import json, os, sys
config = json.load(open('build-system/appstore-configuration.json'))
config['api_id'], config['api_hash'] = os.environ['API_ID'], os.environ['API_HASH']
json.dump(config, open(sys.argv[1], 'w'))
PY
    )
fi
# The repository's placeholder provisioning profiles expired in October 2026; the simulator needs none.
echo "build --//Telegram:disableProvisioningProfiles" > local.bazelrc
# Fewer parallel compilers on Macs with little memory.
MEMORY="$(sysctl -n hw.memsize)"
if [ "$MEMORY" -le 8589934592 ]; then
    echo "build --jobs=2" >> local.bazelrc
elif [ "$MEMORY" -le 17179869184 ]; then
    echo "build --jobs=3" >> local.bazelrc
fi
# Xcode ships without the Metal compiler; it is a separate download.
if ! xcrun metal --version >/dev/null 2>&1; then
    echo "The Metal compiler is missing. Run: xcodebuild -downloadComponent MetalToolchain"
    exit 1
fi

echo "== 3/3 Build (hours the first time; log: $LOG)"
# caffeinate keeps the Mac awake while the build runs.
if caffeinate -ims python3 -u build-system/Make/Make.py --overrideXcodeVersion \
    --cacheDir="$BASE/cache" \
    build \
    --configurationPath="$CONFIG" \
    --codesigningInformationPath=build-system/fake-codesigning \
    --configuration=debug_sim_arm64 \
    --continueOnError \
    --buildNumber=100001 2>&1 | tee "$LOG"; then
    echo "== DONE: $REPO/bazel-bin/Telegram/Telegram.ipa"
else
    echo "== FAILED. Errors:"
    grep -E "error:|ERROR:|FATAL" "$LOG" | tail -30 || true
    exit 1
fi
