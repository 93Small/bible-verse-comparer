#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Install Xcode or Apple's Command Line Tools first (xcode-select --install)."
  exit 1
fi
APP="$PWD/Build/Bible Verse Comparer.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
xcrun swiftc -swift-version 6 -O -parse-as-library \
  -target "$(uname -m)-apple-macosx14.0" \
  -framework SwiftUI -framework AppKit -framework PDFKit \
  -framework CoreText -framework CryptoKit -lsqlite3 \
  Sources/*.swift -o "$APP/Contents/MacOS/VerseComparer"
cp Info.plist "$APP/Contents/Info.plist"
# Xcode fills in Info.plist's $(MACOSX_DEPLOYMENT_TARGET); here it's set to the target used above.
plutil -replace LSMinimumSystemVersion -string 14.0 "$APP/Contents/Info.plist"
cp -R Resources/. "$APP/Contents/Resources/"
# The app icon set is compiled into Assets.car (actool comes with Xcode, not the Command Line Tools).
rm -rf "$APP/Contents/Resources/Assets.xcassets"
if xcrun --find actool >/dev/null 2>&1; then
  xcrun actool Resources/Assets.xcassets --compile "$APP/Contents/Resources" --platform macosx \
    --minimum-deployment-target 14.0 --app-icon AppIcon \
    --output-partial-info-plist "$(mktemp -t AppIcon)" >/dev/null
else
  echo "Xcode isn't installed, so the app is built without its icon."
fi
# Same entitlements file as the Xcode target: App Sandbox, user-selected file access,
# printing and the hardened-process options (no network access).
# --options runtime enables the Hardened Runtime, matching ENABLE_HARDENED_RUNTIME in the Xcode target.
codesign --force --deep --sign - --options runtime --entitlements VerseComparer.entitlements "$APP"
if [[ "${1:-}" == "--test" ]]; then
  # The Swift Testing suite runs hosted in the app and needs the full Xcode, not just the Command Line Tools.
  if ! xcodebuild -version >/dev/null 2>&1; then
    echo "Running the tests requires Xcode (the Command Line Tools alone cannot run them)."
    exit 1
  fi
  # Show only the test results; the exit status reports overall success or failure.
  # The full output is kept in Build/test.log for when a run fails without a test result.
  set +e
  xcodebuild test -project VerseComparer.xcodeproj -scheme VerseComparer -destination "platform=macOS,arch=$(uname -m)" 2>&1 \
    | tee Build/test.log | grep -E "✔|✘|Test run with|error:|\*\* TEST"
  status=${PIPESTATUS[0]}
  set -e
  if [[ "$status" != 0 ]]; then
    echo "The full test output is in Build/test.log."
  fi
  exit "$status"
else
  open "$APP"
fi
