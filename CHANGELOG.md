# Changelog

Versions follow [semantic versioning](https://semver.org).

## 0.12.0 - 2026-12-27

- Choose who suggests what to delete: Claude Opus (as before, and still the default), GPT through Codex, or Gemini through the Antigravity CLI. The menu is at the top right. Each uses your own plan, and the app installs the program and opens the sign-in when needed.
- GPT and Gemini cannot run commands, change files or open your other files. They get the pictures of one batch and answer, and the app saves the marks.
- The filter session is no longer saved on your Mac. Claude Code used to keep it for 30 days, with the pictures it had looked at.

## 0.11.2 - 2026-12-27

- Better suggestions for videos. Claude now opens the frames of every video before judging it, and keeps videos with people in them even when they are short, shaky or filmed from behind.

## 0.11.1 - 2026-12-27

- Filtering starts at once. Claude no longer asks in Terminal whether you trust the folder, and Terminal shows how far it is.

## 0.11.0 - 2026-12-27

- The app installs Claude Code with one button when it is missing, and opens the sign-in when you filter without being signed in.
- The release has a DMG: open it and drag the app to Applications.
- Terminal shows how to answer Claude's question about trusting the folder, which it asks once.
- The window shows photos and videos separately, like the Photos app, so the totals are easy to compare.

## 0.10.0 - 2026-12-27

- Work by year or by month. Both use the same record, so a finished month counts for its year.
- New app window: totals for the library, the progress of every year or month, and one button for the next step.
- New review page layout: the filename, reason and date are below each picture instead of on top of it.
- A picture that became a favorite after it was marked no longer waits for a review.

## 0.9.0 - 2026-12-27

First public version.

- Scans one year of Apple Photos, groups similar shots and marks what could be deleted with Claude Opus.
- Review page with keyboard control, filenames, filters, enlarged photos and videos that play in place.
- Fetches the videos of a year in the background when the review opens, so that they are ready to play.
- Deletes only approved items, after macOS asks. Skips items that became a favorite or were edited after the approval.
