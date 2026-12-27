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

echo "Screen: $(xcrun swift -e 'import CoreGraphics; let b = CGDisplayBounds(CGMainDisplayID()); print(Int(b.width), "×", Int(b.height))' 2>/dev/null)"

# Prints the crash report, if the app left one, for why it stopped.
crash_report() {
  local report
  # Only one written since this launch, not one left from an earlier run.
  report=$(find ~/Library/Logs/DiagnosticReports -name 'VerseComparer*.ips' -newer "$STARTED" 2>/dev/null | head -1)
  if [[ -n "$report" ]]; then
    echo "----- crash report: $report -----"
    grep -E '"(exception|termination|asi|type|signal|codes|indicator|reason)"' "$report" | head -20
    grep -oE "Terminating app due to[^\"]*|reason: '[^']*'" "$report" | head -5
  else
    echo "(no crash report found)"
  fi
  echo "----- app output -----"
  grep -m 3 -E "Terminating app due to|reason:" "$LOG"
  grep -v "linkd.autoShortcut" "$LOG" | tail -60
}

# Opened through Launch Services, as a user opening it would; the executable run straight from a shell
# can't always set up its sandbox.
rm -f "$LOG"
STARTED=$(mktemp)
open -n --stdout "$LOG" --stderr "$LOG" "$APP"
pid=""
for _ in $(seq 1 20); do
  pid=$(pgrep -n -x VerseComparer) && break
  sleep 0.5
done
if [[ -z "$pid" ]]; then
  echo "The app didn't start."
  crash_report
  exit 1
fi
sleep "$WAIT"

if ! kill -0 "$pid" 2>/dev/null; then
  echo "The app quit or crashed within $WAIT seconds of launching."
  grep "DIAG" "$LOG" | uniq -c | head -80
  crash_report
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

echo "The app's windows (width height):"
echo "$windows"
# The main window is at least 900 × 600 points (ContentView's minimum).
if ! awk '$1 >= 900 && $2 >= 600 { found = 1 } END { exit !found }' <<<"$windows"; then
  echo "The app kept running, but its main window didn't appear."
  grep -v "linkd.autoShortcut" "$LOG" | tail -60
  exit 1
fi
echo "The app launched, showed its window and kept running for $WAIT seconds."
# TEMPORARY: the app's layout diagnostics.
echo "----- diagnostics -----"; grep "DIAG" "$LOG" | uniq -c | head -80
