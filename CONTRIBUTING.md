# Contributing

Issues and pull requests are welcome. For anything larger than a fix, open an issue first.

## Test

```sh
swift test
```

If only the Command Line Tools are selected, put `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` in front.

## Try it without touching Photos

A folder of pictures can stand in for the Photos library. Nothing in it is ever deleted.

```sh
./build-app.sh
export CLEAN_TRIAL_FOLDER=~/some-pictures CLEAN_DATA=/tmp/clean-trial
./clean scan 2024
./clean filter 2024          # or: ./clean filter 2024 codex
```

A month works too: `./clean scan 2024-03`.

## Where things are

| Folder | |
|---|---|
| `Sources/PhotoCullCore` | groups similar shots and scores them |
| `Sources/CleanKit` | scan, search for private photos, marks, the review pages and their local server, deletion, updates |
| `Sources/CleanPictures` | the app window and the command line |
| `tools/measure-run.py` | time, tokens and API-equivalent cost of a year or month marked by Claude, for a copy built from source |
| `tools/benchmark.py` | scores a model on photos whose owner has already decided. The photos are private and not included; tests: `python3 -m unittest discover -s tools` |
| `tools/release.sh` | publishes a version, see [Release](#release) |
| `tools/make-icon.swift` | draws the icon |
| `tools/video/make.sh` | makes the window pictures, the tutorial GIF and the promo video, with CC0 photos and made-up answers |

## Release

Releases are public and every user is offered the update, so the owner decides when.

1. On a branch, set the number in `VERSION` and in the release badge at the top of `README.md`, and turn `## Unreleased` in `CHANGELOG.md` into `## 1.2.3 - 2026-12-30`. That section becomes the release notes.
2. Run `swift test` and commit.
3. Run `tools/release.sh`. It takes about 7 minutes: it opens the pull request, waits for the tests, merges, pushes the tag, waits until GitHub has built and published the release, and checks the download. After a failure, fix the cause and run it again. `tools/release.sh --check` only checks that everything is ready.

The script stops when the app's windows or pages changed after the pictures and videos in the README were made. Remake them with `tools/video/make.sh`, or add `--media-fine` when nothing in them looks different.

The promo in the README is an upload, because GitHub plays no video from the repo itself. After changing `docs/promo.mp4`, upload it with `gh issue comment 1 --attach docs/promo.mp4` and put the new address in the README.
