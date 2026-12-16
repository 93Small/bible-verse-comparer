#!/bin/bash
# Times the app's heavy work (loading, search, comparing, indexes, Related Verses, exports) in an
# optimized build like the one build.command makes, and prints the memory each loaded part keeps.
# Run it before and after a change to see the difference: Tools/benchmark.sh
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d -t VerseComparerBenchmark)"
trap 'rm -rf "$work"' EXIT
# Every source file but the app's entry point (and its window), with Tools/benchmark.swift as the program.
sources=()
for file in Sources/*.swift; do
  case "$file" in Sources/VerseComparerApp.swift|Sources/ContentView.swift) ;; *) sources+=("$file") ;; esac
done
echo "Building…"
xcrun swiftc -swift-version 6 -O -parse-as-library \
  -target "$(uname -m)-apple-macosx14.0" -module-cache-path "$work/cache" -module-name Benchmark \
  -framework SwiftUI -framework AppKit -framework WebKit -framework PDFKit \
  -framework CoreText -framework CryptoKit -lsqlite3 \
  "${sources[@]}" Tools/benchmark.swift -o "$work/benchmark"
"$work/benchmark" "$PWD/Resources"
