#!/bin/zsh
# Runs every headless test: the EdgehopKit package (protocol, layout, keyboard, sessions, TLS loopback) and
# the app's unit tests (real macOS keyboard layouts, storage). Nothing here drives the screen.
set -euo pipefail
cd "$(dirname "$0")/.."
DD="$HOME/Library/Developer/Xcode/DerivedData/Edgehop-local"
run() { if [[ -x "$SLOT" ]]; then "$SLOT" Edgehop -- "$@"; else "$@"; fi }
echo "== EdgehopKit"
(cd Packages/EdgehopKit && run swift test --scratch-path "$DD/spm" 2>&1 | grep -E "✘|error|Test run with" )
echo "== App"
# The app's tests are hostless; run the bundle directly with xctest (doesn't depend on testmanagerd, which
# hung when many test runs shared this Mac).
run xcodebuild build-for-testing -project Edgehop.xcodeproj -scheme Edgehop -configuration Debug -derivedDataPath "$DD" \
    -skipPackageUpdates -allowProvisioningUpdates 2>&1 | grep -E "error:|\*\* TEST BUILD FAILED" || true
xcrun xctest "$DD/Build/Products/Debug/EdgehopAppTests.xctest" 2>&1 | grep -E "✘|error|Test run with" 
