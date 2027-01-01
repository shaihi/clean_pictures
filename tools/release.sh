#!/bin/bash
# Publishes the version in VERSION from the current branch: pull request, tests, merge, tag, release, check of the download.
# Can be run again after a failure; it continues where it stopped. Before it, see "Release" in CONTRIBUTING.md.
#
#   tools/release.sh           publish
#   tools/release.sh --check   only check that everything is ready
#   --media-fine               with either: the README pictures and videos still match the app, although its windows changed after them
set -euo pipefail
cd "$(dirname "$0")/.."

fail() { echo "Not released: $*" >&2; exit 1; }
only_check=no media_fine=no
for option in "$@"; do
  case $option in
    --check) only_check=yes ;;
    --media-fine) media_fine=yes ;;
    *) fail "unknown option $option" ;;
  esac
done
step() { echo "== $*"; }

# Waits for the run of a workflow that belongs to a commit or tag, and fails when the run fails.
wait_for_run() { # workflow, then the filter for gh run list
  local workflow=$1 run="" attempt; shift
  for attempt in $(seq 30); do
    run=$(gh run list --workflow "$workflow" "$@" --limit 1 --json databaseId --jq '.[0].databaseId // empty')
    [ -n "$run" ] && break
    sleep 4
  done
  [ -n "$run" ] || fail "GitHub started no run of $workflow"
  gh run watch "$run" --exit-status --interval 10 >/dev/null || fail "$workflow failed: gh run view $run --log-failed"
}

version=$(cat VERSION) tag="v$(cat VERSION)" branch=$(git branch --show-current)

step "Checking $version"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "VERSION is not like 1.2.3"
[ -n "$branch" ] && [ "$branch" != main ] || fail "start from a branch, not main"
[ -z "$(git status --porcelain)" ] || fail "commit your changes first"
grep -q "release-v$version-blue" README.md || fail "the badge in README.md has another version"
grep -q "^## $version - " CHANGELOG.md || fail "CHANGELOG.md has no \"## $version - date\""
! grep -q '^## Unreleased' CHANGELOG.md || fail "CHANGELOG.md still has \"Unreleased\""
if [ "$media_fine" = no ]; then
  media=$(git log -1 --format=%H -- docs/tutorial.gif docs/promo.mp4 docs/years.png docs/months.png)
  changed=$(git diff --name-only "$media" HEAD -- Sources/CleanPictures Sources/CleanKit/Web \
    ':!Sources/CleanPictures/AppClient.swift' ':!Sources/CleanPictures/CommandLineTool.swift' ':!Sources/CleanPictures/main.swift')
  [ -z "$changed" ] || fail "the windows changed after the pictures and videos in the README were made. Remake them with tools/video/make.sh, or add --media-fine if they still match. Changed:
$changed"
fi
git fetch --quiet --tags origin
head=$(git rev-parse HEAD)
merged=no
[ "$(gh pr list --head "$branch" --state merged --json headRefOid --jq "any(.[]; .headRefOid == \"$head\")")" = true ] && merged=yes
if [ "$merged" = no ]; then
  [ -z "$(git tag --list "$tag")" ] || fail "$tag exists already; raise VERSION"
  git merge-base --is-ancestor origin/main HEAD || fail "main has newer commits; merge origin/main first"
fi
[ "$only_check" = no ] || { echo "Ready to release $version"; exit 0; }

if [ "$merged" = no ]; then
  step "Pull request and tests"
  git push --quiet -u origin "$branch"
  [ -n "$(gh pr list --head "$branch" --state open --json number --jq '.[].number')" ] || gh pr create --base main --fill
  wait_for_run ci.yml --commit "$head" --event pull_request
  step "Merging"
  gh pr merge "$branch" --merge --match-head-commit "$head"
  git fetch --quiet origin
fi

if [ -z "$(git ls-remote --tags origin "refs/tags/$tag")" ]; then
  step "Tagging $tag"
  [ "$(git show origin/main:VERSION)" = "$version" ] || fail "main has another VERSION"
  [ -n "$(git tag --list "$tag")" ] || git tag "$tag" origin/main
  git push --quiet origin "$tag"
fi
step "Building and publishing on GitHub"
wait_for_run release.yml --branch "$tag"

step "Checking the download"
files=$(mktemp -d)
trap 'rm -rf "$files"' EXIT
gh release download "$tag" --dir "$files"
(cd "$files" && shasum -a 256 -c ./*.sha256)
ditto -x -k "$files/Clean-Pictures-$version.zip" "$files/app"
app="$files/app/Clean Pictures.app"
codesign --verify --strict "$app"
# Not with grep -q, which stops reading early and so can fail the pipe.
codesign -dv "$app" 2>&1 | grep 'flags=.*runtime' >/dev/null || fail "the published app has no hardened runtime"
codesign -d --entitlements - "$app" 2>/dev/null | grep com.apple.security.personal-information.photos-library >/dev/null \
  || fail "the published app may not ask for Photos"
[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")" = "$version" ] || fail "the published app has another version"
[ "$(gh release view --json tagName --jq .tagName)" = "$tag" ] || fail "$tag is not the latest release"

git switch --quiet main && git merge --quiet --ff-only origin/main
echo "Released: $(gh release view "$tag" --json url --jq .url)"
