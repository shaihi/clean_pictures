#!/bin/bash
# Compiles the app's own views with app-shots/main.swift and writes a picture of the window for each state.
#   build.sh <work folder> <folder for the pictures>
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); project=$(cd "$here/../../.." && pwd)
mkdir -p "$1" "$2"; work=$(cd "$1" && pwd) out=$(cd "$2" && pwd)
[ -z "${DEVELOPER_DIR:-}" ] && [ -d /Applications/Xcode.app ] && export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
mkdir -p "$work/Sources"
rsync -a --delete "$project/Sources/" "$work/Sources/"
cp "$here/main.swift" "$work/Sources/CleanPictures/main.swift"
grep -v testTarget "$project/Package.swift" > "$work/Package.swift"
# The pictures set the state themselves, and nothing may start by itself.
sed -i '' -e 's/private(set) //' -e 's/^    func start() {$/    func start() { return/' "$work/Sources/CleanPictures/AppModel.swift"
sed -i '' -e 's/^    func check() async {$/    func check() async { return/' "$work/Sources/CleanPictures/AssistantSetup.swift"
sed -i '' -e 's/^    public let period: Period$/&\
    public init(kind: Kind, period: Period) { self.kind = kind; self.period = period }/' "$work/Sources/CleanKit/Engine/Engine.swift"
# Without an app bundle there is no version to show.
sed -i '' -e "s/^    nonisolated static let version = .*/    nonisolated static let version = AppVersion(\"$(cat "$project/VERSION")\")/" "$work/Sources/CleanPictures/Updates.swift"
cd "$work"
swift build --product CleanPictures 2>&1 | grep -E "error|warning: unre|Compiling|Build" | tail -30
rm -f "$out"/*.png
"$(swift build --show-bin-path)/CleanPictures" "$out"
