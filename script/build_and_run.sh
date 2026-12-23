#!/bin/zsh
# Builds Edgehop and launches the real app bundle. --release builds the Release configuration.
# Extra arguments go to the app (Debug: -EdgehopFixtures shows sample data, nothing connects).
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG=Debug
if [[ "${1:-}" == "--release" ]]; then CONFIG=Release; shift; fi
DD="$HOME/Library/Developer/Xcode/DerivedData/Edgehop-local"
run() { if [[ -x "$SLOT" ]]; then "$SLOT" Edgehop -- "$@"; else "$@"; fi }
command -v xcodegen >/dev/null && xcodegen generate --quiet
run xcodebuild -project Edgehop.xcodeproj -scheme Edgehop -configuration "$CONFIG" -derivedDataPath "$DD" \
    -skipPackageUpdates -allowProvisioningUpdates build | grep -E "error:|warning: |\*\* BUILD" || true
APP="$DD/Build/Products/$CONFIG/Edgehop.app"
[[ -d "$APP" ]] || { echo "Build failed"; exit 1; }
pkill -x Edgehop 2>/dev/null || true
open "$APP" --args "$@"
echo "Launched $APP"
