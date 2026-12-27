#!/bin/bash
# Builds "build/Clean Pictures.app" and signs it, so macOS remembers the Photos permission.
set -euo pipefail
cd "$(dirname "$0")"
[ -d /Applications/Xcode.app ] && export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer

swift build -c release --product CleanPictures
app="build/Clean Pictures.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/CleanPictures" "$app/Contents/MacOS/"
cp Sources/CleanKit/Web/review.html Resources/AppIcon.icns "$app/Contents/Resources/"

plist="$app/Contents/Info.plist"
/usr/libexec/PlistBuddy \
  -c "Add :CFBundleIdentifier string local.clean-pictures" \
  -c "Add :CFBundleName string Clean Pictures" \
  -c "Add :CFBundleExecutable string CleanPictures" \
  -c "Add :CFBundleIconFile string AppIcon" \
  -c "Add :CFBundlePackageType string APPL" \
  -c "Add :CFBundleShortVersionString string 1.0" \
  -c "Add :LSMinimumSystemVersion string 15.0" \
  -c "Add :NSHighResolutionCapable bool true" \
  -c "Add :NSPhotoLibraryUsageDescription string Clean Pictures makes small previews to find photos you may want to delete. It only deletes what you approve." \
  -c "Add :CleanProjectDirectory string $PWD" "$plist" >/dev/null

identity=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
codesign --force --sign "${identity:--}" "$app"
echo "Built $app"
