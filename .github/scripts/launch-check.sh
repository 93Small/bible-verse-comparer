#!/bin/bash
# Opens the built app as a new user would, with no saved settings so the welcome banner shows, and
# checks that its window appears and the app is still running after a while.
#
# The tests can't check this: while they run, the app shows an empty window. The CI runner's small
# screen (1024×768) is where launch-time layout problems show up, such as the window that crashed with
# "more Update Constraints in Window passes than there are views" before it got a chance to settle.
#
# Only for CI: it deletes the app's saved settings first.
set -uo pipefail
cd "$(dirname "$0")/../.."

if [[ "${GITHUB_ACTIONS:-}" != "true" ]]; then
  echo "This check deletes the app's saved settings, so it only runs on CI."
  exit 1
fi

APP="$PWD/Build/Bible Verse Comparer.app"
LOG="$PWD/Build/launch.log"
WAIT=30

# A first launch: nothing saved from an earlier run on this runner.
defaults delete local.biblequiz.versecomparer >/dev/null 2>&1 || true
rm -rf ~/Library/Containers/local.biblequiz.versecomparer 2>/dev/null || true

echo "Screen:"
system_profiler SPDisplaysDataType | grep -E "Resolution|Looks like" || true

"$APP/Contents/MacOS/VerseComparer" >"$LOG" 2>&1 &
pid=$!
sleep "$WAIT"

if ! kill -0 "$pid" 2>/dev/null; then
  wait "$pid"
  echo "The app quit or crashed within $WAIT seconds of launching (exit status $?):"
  grep -v "linkd.autoShortcut" "$LOG" | tail -60
  exit 1
fi

# The app's windows, as "width height" of each normal window. Window titles would need screen recording
# permission, but owner and size don't.
windows=$(xcrun swift - "$pid" <<'SWIFT'
import CoreGraphics
let pid = Int(CommandLine.arguments[1])!
let list = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]] ?? []
for window in list where (window[kCGWindowOwnerPID as String] as? Int) == pid
    && (window[kCGWindowLayer as String] as? Int) == 0 {
    let bounds = window[kCGWindowBounds as String] as? [String: Double] ?? [:]
    print(Int(bounds["Width"] ?? 0), Int(bounds["Height"] ?? 0))
}
SWIFT
)
kill "$pid" 2>/dev/null
wait "$pid" 2>/dev/null

echo "The app's windows (width height):"
echo "$windows"
# The main window is at least 900 × 600 points (ContentView's minimum).
if ! awk '$1 >= 900 && $2 >= 600 { found = 1 } END { exit !found }' <<<"$windows"; then
  echo "The app kept running, but its main window didn't appear."
  grep -v "linkd.autoShortcut" "$LOG" | tail -60
  exit 1
fi
echo "The app launched, showed its window and kept running for $WAIT seconds."
