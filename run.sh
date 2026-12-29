#!/usr/bin/env bash
# Build and run Ilmateenistus in the iOS Simulator from the terminal.
#
#   ./run.sh            build, boot simulator, install and launch
#   ./run.sh --logs     same, then stream the app's stdout/stderr (Ctrl-C to stop)
#   ./run.sh build      build only
#   ./run.sh test       run unit tests
#   ./run.sh device     build, install and launch on a connected iPhone (USB or paired Wi-Fi)
#
# DEVICE="iPhone 17 Pro Max" ./run.sh   picks another simulator (default: iPhone 17 Pro)
set -euo pipefail
cd "$(dirname "$0")"

DEVICE_NAME="${DEVICE:-iPhone 17 Pro}"
SCHEME="Ilmateenistus"
BUNDLE_ID="com.daum.ilmateenistus"
DERIVED_DATA=".build/DerivedData"
APP_PATH="$DERIVED_DATA/Build/Products/Debug-iphonesimulator/$SCHEME.app"

command="run"
follow_logs=false
for arg in "$@"; do
    case "$arg" in
        run | build | test | device) command="$arg" ;;
        --logs) follow_logs=true ;;
        -h | --help) sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "Unknown argument: $arg" >&2; exit 1 ;;
    esac
done

step() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }

generate_project() {
    if [[ ! -d "$SCHEME.xcodeproj" || project.yml -nt "$SCHEME.xcodeproj/project.pbxproj" ]]; then
        command -v xcodegen >/dev/null || { echo "xcodegen missing: brew install xcodegen" >&2; exit 1; }
        step "Generating Xcode project"
        xcodegen generate --quiet
    fi
}

# Prefers an already booted device with the given name, otherwise the one with the newest iOS runtime.
find_device() {
    xcrun simctl list devices available --json | python3 -c '
import json, re, sys
name = sys.argv[1]
candidates = []
for runtime, devices in json.load(sys.stdin)["devices"].items():
    match = re.search(r"iOS-(\d+)-(\d+)", runtime)
    if not match:
        continue
    version = tuple(map(int, match.groups()))
    for device in devices:
        if device["name"] == name:
            candidates.append((device["state"] == "Booted", version, device["udid"]))
if candidates:
    print(max(candidates)[2])
' "$DEVICE_NAME"
}

open_simulator_ui() {
    local udid="$1"
    local device_hub
    device_hub="$(xcode-select -p)/../Applications/DeviceHub.app"
    if open -a Simulator --args -CurrentDeviceUDID "$udid" 2>/dev/null; then
        return
    elif [[ -d "$device_hub" ]]; then
        open "$device_hub"
    else
        echo "No Simulator/DeviceHub app found; the simulator runs headless." >&2
    fi
}

xcodebuild_quiet() {
    local status=0
    if command -v xcbeautify >/dev/null; then
        xcodebuild "$@" | xcbeautify --quiet || status=$?
    else
        xcodebuild -quiet "$@" 2>&1 \
            | { grep -v -E "appintentsmetadataprocessor|IDERunDestination" || true; } || status=$?
    fi
    return "$status"
}

# Prints "<udid> <ready|not-ready> <name>" of the first paired physical iPhone/iPad.
find_physical_device() {
    local json
    json="$(mktemp)"
    xcrun devicectl list devices --quiet --json-output "$json" >/dev/null 2>&1 || true
    python3 - "$json" <<'PY'
import json, sys
try:
    devices = json.load(open(sys.argv[1]))["result"]["devices"]
except Exception:
    devices = []
for device in devices:
    properties = device.get("properties", {})
    hardware = properties.get("hardware", {})
    if hardware.get("osPlatform") != "iOS" or hardware.get("reality") == "simulated":
        continue
    if properties.get("connection", {}).get("pairingState") != "paired":
        continue
    state = properties.get("state", {})
    developer_mode = device.get("deviceProperties", {}).get("developerModeStatus")
    services_ready = device.get("deviceProperties", {}).get("ddiServicesAvailable", False)
    ready = "ready" if services_ready or developer_mode == "enabled" else "not-ready"
    print(hardware["udid"], ready, state.get("name", "iPhone"))
    break
PY
    rm -f "$json"
}

run_on_device() {
    local device udid readiness name app_path
    device="$(find_physical_device)"
    if [[ -z "$device" ]]; then
        cat >&2 <<'MSG'
No paired iPhone found.
1. Connect the iPhone with a USB cable (a data cable, not charge-only) and unlock it.
2. Tap "Trust This Computer" and enter the passcode.
3. Run ./run.sh device again. The Developer Mode switch only appears in
   Settings → Privacy & Security after this first connection.
MSG
        exit 1
    fi
    read -r udid readiness name <<<"$device"
    if [[ "$readiness" != "ready" ]]; then
        cat >&2 <<MSG
$name is paired but not ready for development (Developer Mode is probably off).
On the iPhone: Settings → Privacy & Security → Developer Mode (at the very bottom) → On → Restart,
then confirm "Turn On" after the restart. Keep the iPhone unlocked and run ./run.sh device again.
If Developer Mode is already on, wait a minute: Xcode is preparing the device.
MSG
        exit 1
    fi
    app_path="$DERIVED_DATA/Build/Products/Debug-iphoneos/$SCHEME.app"

    step "Building $SCHEME for $name"
    xcodebuild_quiet -project "$SCHEME.xcodeproj" -scheme "$SCHEME" -destination "id=$udid" \
        -derivedDataPath "$DERIVED_DATA" -allowProvisioningUpdates build

    step "Installing on $name"
    xcrun devicectl device install app --device "$udid" "$app_path" >/dev/null

    step "Launching $BUNDLE_ID"
    if ! xcrun devicectl device process launch --terminate-existing --device "$udid" "$BUNDLE_ID" >/dev/null 2>&1; then
        cat >&2 <<'MSG'
Installed, but iOS refused to launch it. The first time, trust the developer certificate on the iPhone:
Settings → General → VPN & Device Management → Apple Development: … → Trust. Then open the app.
MSG
    fi
}

generate_project

if [[ "$command" == "device" ]]; then
    run_on_device
    exit 0
fi

udid="$(find_device)"
if [[ -z "$udid" ]]; then
    echo "No available simulator named '$DEVICE_NAME'. Available iPhones:" >&2
    xcrun simctl list devices available | grep -i iphone >&2
    exit 1
fi
destination="platform=iOS Simulator,id=$udid"

case "$command" in
    build)
        step "Building $SCHEME for $DEVICE_NAME"
        xcodebuild_quiet -project "$SCHEME.xcodeproj" -scheme "$SCHEME" -destination "$destination" \
            -derivedDataPath "$DERIVED_DATA" build
        step "Built $APP_PATH"
        ;;
    test)
        step "Testing $SCHEME on $DEVICE_NAME"
        status=0
        xcodebuild -project "$SCHEME.xcodeproj" -scheme "$SCHEME" -destination "$destination" \
            -derivedDataPath "$DERIVED_DATA" test 2>&1 \
            | { grep -E "error:|✘|Test run with|\*\* TEST" || true; } || status=$?
        exit "$status"
        ;;
    run)
        step "Building $SCHEME for $DEVICE_NAME"
        xcodebuild_quiet -project "$SCHEME.xcodeproj" -scheme "$SCHEME" -destination "$destination" \
            -derivedDataPath "$DERIVED_DATA" build

        step "Booting $DEVICE_NAME ($udid)"
        xcrun simctl bootstatus "$udid" -b >/dev/null
        open_simulator_ui "$udid"

        step "Installing and launching $BUNDLE_ID"
        xcrun simctl install "$udid" "$APP_PATH"
        if $follow_logs; then
            exec xcrun simctl launch --console-pty --terminate-running-process "$udid" "$BUNDLE_ID"
        fi
        xcrun simctl launch --terminate-running-process "$udid" "$BUNDLE_ID"
        ;;
esac
