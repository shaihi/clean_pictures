#!/bin/bash
# Builds "Clean Pictures.app".
#
#   ./build-app.sh             for this Mac: build/, keeps its files in this folder
#   ./build-app.sh --release   to give to others: dist/, for Apple silicon and Intel, as DMG and zip with checksums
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
cp Sources/CleanKit/Web/*.html Resources/AppIcon.icns LICENSE TERMS.md "$app/Contents/Resources/"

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

# The hardened runtime keeps other programs from loading their code into the app and using its Photos permission.
# With it, macOS gives access to Photos only to an app that has the entitlement.
sign=(codesign --force --options runtime --entitlements Resources/CleanPictures.entitlements)

if [ "$folder" = dist ]; then
  # Not signed with a personal certificate, which would show its owner's name.
  "${sign[@]}" --sign - "$app"
  cd dist
  name="Clean-Pictures-$version"
  rm -f "$name".*
  ditto -c -k --keepParent "Clean Pictures.app" "$name.zip"
  disk=$(mktemp -d)
  trap 'rm -rf "$disk"' EXIT
  ditto "Clean Pictures.app" "$disk/Clean Pictures.app"
  ln -s /Applications "$disk/Applications"
  # hdiutil sometimes reports "Resource busy" on a machine that is still indexing the files.
  for attempt in 1 2 3; do
    hdiutil create -quiet -ov -volname "Clean Pictures" -srcfolder "$disk" -fs HFS+ -format UDZO "$name.dmg" && break
    [ "$attempt" = 3 ] && exit 1
    sleep 5
  done
  for file in "$name.dmg" "$name.zip"; do shasum -a 256 "$file" > "$file.sha256"; done
  echo "Built dist/$name.dmg and dist/$name.zip"
else
  /usr/libexec/PlistBuddy -c "Add :CleanProjectDirectory string $PWD" "$plist" >/dev/null
  # Signed the same way every time, so that macOS remembers the Photos permission.
  identity=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
  "${sign[@]}" --sign "${identity:--}" "$app"
  echo "Built $app"
fi
