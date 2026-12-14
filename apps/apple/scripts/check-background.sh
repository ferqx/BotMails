#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

case "$#:${1:-}" in
    1:mac|1:ios|1:all) platform="$1" ;;
    *) echo "Usage: bash scripts/check-background.sh mac|ios|all" >&2; exit 2 ;;
esac

mkdir -p DerivedData/Checks
report=$(mktemp -d "$PWD/DerivedData/Checks/$(date -u '+%Y%m%dT%H%M%SZ').XXXXXX")
echo "Results in $report"
{
    git rev-parse HEAD
    git status --short -- .
    sw_vers
    xcodebuild -version
    swift --version
} > "$report/environment.txt"
find App Sources Tests Tools UITests Package.swift project.yml -type f \
    \( -name '*.swift' -o -name 'project.yml' \) | LC_ALL=C sort | while read -r source; do
    shasum -a 256 "$source"
done > "$report/sources.sha256"

swift test 2>&1 | tee "$report/core.log"
xcodegen generate
if [[ "$platform" != ios ]]; then
    # Do not run the desktop UI test runner on the user's active desktop.
    xcodebuild -quiet -scheme BotMails -destination 'platform=macOS' -derivedDataPath DerivedData/mac \
        CODE_SIGN_IDENTITY=- build-for-testing 2>&1 | tee "$report/mac-build.log"
    # Compile only. A live mail check requires a separate, explicit request.
    xcodebuild -quiet -scheme BotMailsReplyCheck -destination 'platform=macOS' -derivedDataPath DerivedData/mac \
        CODE_SIGN_IDENTITY=- build 2>&1 | tee "$report/mac-reply-check-build.log"
    xcodebuild -quiet -scheme BotMailsOffscreen -destination 'platform=macOS' -derivedDataPath DerivedData/mac \
        CODE_SIGN_IDENTITY=- build 2>&1 | tee "$report/mac-offscreen-build.log"
    BOTMAILS_OFFSCREEN_OUTPUT="$report/MacOffscreen" \
        DerivedData/mac/Build/Products/Debug/BotMailsOffscreen 2>&1 | tee "$report/mac-offscreen.log"
fi

if [[ "$platform" != mac ]]; then
    # Copy only the device type and runtime. The new device starts with no user data.
    pair=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
ios = [key for key in devices if ".iOS-" in key]
for key in sorted(ios, key=lambda k: tuple(map(int, k.split(".iOS-")[1].split("-"))), reverse=True):
    phones = [d for d in devices[key] if d["name"].startswith("iPhone ") and d.get("deviceTypeIdentifier")]
    if phones:
        phone = next((d for d in phones if d["name"] == "iPhone 17e"), phones[0])
        print(key, phone["deviceTypeIdentifier"])
        break
else:
    sys.exit("No available iPhone simulator")
')
    read -r runtime device_type <<< "$pair"
    echo "$pair" >> "$report/environment.txt"
    device=$(xcrun simctl create "BotMails Checks $(uuidgen)" "$device_type" "$runtime")
    cleanup_device() {
        xcrun simctl shutdown "$device" >/dev/null 2>&1 || true
        xcrun simctl delete "$device"
    }
    trap cleanup_device EXIT
    xcrun simctl bootstatus "$device" -b
    result=0
    xcodebuild -scheme BotMails -destination "platform=iOS Simulator,id=$device" \
        -derivedDataPath DerivedData/ios -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO \
        -resultBundlePath "$report/iPhone.xcresult" test 2>&1 | tee "$report/iphone.log" |
        awk '/^Test Case|error:|TEST FAILED|TEST SUCCEEDED/ { print; fflush() }' || result=$?
    if [[ -d "$report/iPhone.xcresult" ]]; then
        xcrun xcresulttool export attachments --path "$report/iPhone.xcresult" --output-path "$report/iPhone" \
            > "$report/attachments.log" || echo "Could not export iPhone screenshots" >&2
    fi
    if (( result != 0 )); then exit "$result"; fi
    xcrun xcresulttool get test-results summary --path "$report/iPhone.xcresult" > "$report/iphone-summary.json"
    python3 -c '
import json, sys
summary = json.load(sys.stdin)
if summary["result"] != "Passed" or not summary["passedTests"] or summary["failedTests"]:
    sys.exit("No successful iPhone test run was recorded")
print("iPhone tests passed", summary["passedTests"], "skipped", summary["skippedTests"])
' < "$report/iphone-summary.json"
    # The exporter also stages a temporary copy in the app sandbox. Only
    # the saved document in this disposable device's Files storage counts.
    xcrun simctl list devices -j | python3 -c '
import hashlib, json, pathlib, sys
device = sys.argv[1]
devices = json.load(sys.stdin)["devices"]
item = next(d for runtime in devices.values() for d in runtime if d["udid"] == device)
root = pathlib.Path(item["dataPath"])
if not item["name"].startswith("BotMails Checks ") or root.name != "data" or root.parent.name != device:
    sys.exit("Unexpected simulator storage")
expected = b"Check the upgrade path.\nVerify the installation guide.\n"
groups = root / "Containers/Shared/AppGroup"
copies = [path for path in groups.glob("*/File Provider Storage/**/Checklist.txt")
          if path.is_file() and not path.is_symlink() and path.resolve().is_relative_to(groups.resolve())]
if len(copies) != 1 or copies[0].stat().st_size != len(expected) or copies[0].read_bytes() != expected:
    sys.exit("Could not verify the saved original in Files")
print("Verified Files export", len(expected), "bytes, SHA-256", hashlib.sha256(expected).hexdigest())
' "$device" | tee "$report/files-export.log"
fi
shasum -a 256 --check --quiet "$report/sources.sha256"
echo "Background checks passed. See $report"
