#!/usr/bin/env bash
# Launches the debug app in each demo state and captures its window to raw/mac/.
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
OUT="$DIR/raw/mac"
"$DIR/build-debug-app.sh"
BIN="$DIR/.build/Tokengochi.app/Contents/MacOS/Tokengochi"
WINDOW_ID="$DIR/.build/window-id"
APP_PID=""
trap '[[ -z "$APP_PID" ]] || kill "$APP_PID" 2>/dev/null || true' EXIT

swiftc -o "$WINDOW_ID" - <<'SWIFT'
import CoreGraphics

let pid = Int(CommandLine.arguments[1])!
let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]]
for window in windows
where window[kCGWindowOwnerPID as String] as? Int == pid && window[kCGWindowLayer as String] as? Int == 0 {
    print(window[kCGWindowNumber as String]!)
    break
}
SWIFT

capture() {
    local screen="$1" skin="$2" id
    "$BIN" -uiScreenshots -uiScreen "$screen" -petSkin "$skin" &
    APP_PID=$!
    sleep 3
    id="$("$WINDOW_ID" "$APP_PID")"
    [[ -n "$id" ]] || { echo "No window for $screen" >&2; exit 1; }
    screencapture -x -o -l"$id" "$OUT/$screen.png"
    kill "$APP_PID"
    wait "$APP_PID" 2>/dev/null || true
    APP_PID=""
    echo "$OUT/$screen.png"
}

mkdir -p "$OUT"
capture healthy classic
capture claude claude
capture pika pika
capture neglected classic
capture help classic
