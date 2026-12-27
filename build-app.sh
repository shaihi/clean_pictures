#!/bin/bash
# Builds "Clean Pictures.app".
#
#   ./build-app.sh             for this Mac: build/, keeps its files in this folder
#   ./build-app.sh --release   to give to others: dist/, for Apple silicon and Intel, zipped with a checksum
set -euo pipefail
cd "$(dirname "$0")"
[ -z "${DEVELOPER_DIR:-}" ] && [ -d /Applications/Xcode.app ] && export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer

version=$(cat VERSION)
if [ "${1:-}" = "--release" ]; then
  folder=dist identifier=io.github.shaihi.clean-pictures flags=(--arch arm64 --arch x86_64)
else
  folder=build identifier=local.clean-pictures flags=()
fi

build=(swift build -c release --product CleanPictures ${flags[@]+"${flags[@]}"})
"${build[@]}"
app="$folder/Clean Pictures.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$("${build[@]}" --show-bin-path)/CleanPictures" "$app/Contents/MacOS/"
cp Sources/CleanKit/Web/review.html Resources/AppIcon.icns LICENSE "$app/Contents/Resources/"

plist="$app/Contents/Info.plist"
/usr/libexec/PlistBuddy \
  -c "Add :CFBundleIdentifier string $identifier" \
  -c "Add :CFBundleName string Clean Pictures" \
  -c "Add :CFBundleExecutable string CleanPictures" \
  -c "Add :CFBundleIconFile string AppIcon" \
  -c "Add :CFBundlePackageType string APPL" \
  -c "Add :CFBundleShortVersionString string $version" \
  -c "Add :CFBundleVersion string $version" \
  -c "Add :LSMinimumSystemVersion string 15.0" \
  -c "Add :NSHighResolutionCapable bool true" \
  -c "Add :NSPhotoLibraryUsageDescription string Clean Pictures makes small previews to find photos you may want to delete. It only deletes what you approve." \
  "$plist" >/dev/null

if [ "$folder" = dist ]; then
  # Not signed with a personal certificate, which would show its owner's name.
  codesign --force --sign - "$app"
  zip="Clean-Pictures-$version.zip"
  (cd dist && rm -f "$zip" && ditto -c -k --keepParent "Clean Pictures.app" "$zip" && shasum -a 256 "$zip" > "$zip.sha256")
  echo "Built dist/$zip"
else
  /usr/libexec/PlistBuddy -c "Add :CleanProjectDirectory string $PWD" "$plist" >/dev/null
  # Signed the same way every time, so that macOS remembers the Photos permission.
  identity=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
  codesign --force --sign "${identity:--}" "$app"
  echo "Built $app"
fi
