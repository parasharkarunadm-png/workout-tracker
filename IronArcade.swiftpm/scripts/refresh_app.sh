#!/bin/bash
set -euo pipefail

PROJECT_DIR="/Users/karunparashar/Documents/github/workout-tracker/IronArcade.swiftpm"
DEVICE_ID="00008110-001524C83CEA801E"
DERIVED_DATA="/Users/karunparashar/Library/Developer/IronArcadeAutoBuild"
APP_PATH="$DERIVED_DATA/Build/Products/Release-iphoneos/IronArcade.app"
STATE_DIR="$HOME/Library/Application Support/IronArcade"
LAST_REFRESH_FILE="$STATE_DIR/last_refresh_epoch"
LOG_FILE="$HOME/Library/Logs/IronArcadeAutoRefresh.log"

# Refresh every 5 days (432000s) so there's a 2-day buffer before the 7-day expiry
MIN_INTERVAL_SECONDS=432000

mkdir -p "$STATE_DIR" "$(dirname "$LOG_FILE")"

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >> "$LOG_FILE"
}

FORCE=0
if [[ "${1:-}" == "--force" ]]; then
    FORCE=1
fi

NOW=$(date +%s)
if [[ "$FORCE" -eq 0 && -f "$LAST_REFRESH_FILE" ]]; then
    LAST=$(cat "$LAST_REFRESH_FILE" 2>/dev/null || echo 0)
    AGE=$(( NOW - LAST ))
    if (( AGE < MIN_INTERVAL_SECONDS )); then
        exit 0
    fi
fi

log "Checking if iPhone ($DEVICE_ID) is reachable..."
if ! /usr/bin/xcrun devicectl list devices --timeout 8 2>/dev/null | grep -q "$DEVICE_ID"; then
    log "iPhone not reachable right now; will retry on next check."
    exit 0
fi

log "iPhone reachable. Building Release configuration..."
cd "$PROJECT_DIR"
if ! /usr/bin/xcodebuild \
    -scheme IronArcade \
    -configuration Release \
    -destination "platform=iOS,id=$DEVICE_ID" \
    -derivedDataPath "$DERIVED_DATA" \
    -allowProvisioningUpdates \
    build >> "$LOG_FILE" 2>&1; then
    log "ERROR: xcodebuild failed."
    /usr/bin/osascript -e 'display notification "Auto-refresh build failed. Open Xcode once to renew signing." with title "IronArcade"' || true
    exit 1
fi

log "Installing refreshed app wirelessly onto iPhone..."
if ! /usr/bin/xcrun devicectl device install app --device "$DEVICE_ID" "$APP_PATH" >> "$LOG_FILE" 2>&1; then
    log "ERROR: devicectl install failed."
    /usr/bin/osascript -e 'display notification "Could not install refresh onto iPhone. Ensure iPhone is unlocked on Wi-Fi." with title "IronArcade"' || true
    exit 1
fi

date +%s > "$LAST_REFRESH_FILE"
log "SUCCESS: IronArcade refreshed and re-signed on iPhone."
/usr/bin/osascript -e 'display notification "Refreshed & re-signed on your iPhone (7-day timer reset)." with title "IronArcade"' || true
