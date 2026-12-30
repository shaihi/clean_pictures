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
| `tools/make-icon.swift` | draws the icon |
| `tools/video/make.sh` | makes the window pictures, the tutorial GIF and the promo video, with CC0 photos and made-up answers |

## Release

1. Set the number in `VERSION` and in the release badge at the top of `README.md` (a test compares them), and describe the changes in `CHANGELOG.md`.
2. Push to `main`, then push a tag: `git tag v$(cat VERSION) && git push origin v$(cat VERSION)`.

GitHub then runs the tests, builds the app and publishes the release.

The promo in the README is an upload, because GitHub plays no video from the repo itself. After changing `docs/promo.mp4`, upload it with `gh issue comment 1 --attach docs/promo.mp4` and put the new address in the README.
