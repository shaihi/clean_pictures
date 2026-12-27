# Clean Pictures

Goes through Apple Photos one year at a time. Opus marks what could be deleted, you review, and only what you approve is deleted.

1. `./build-app.sh`, then open `build/Clean Pictures.app` and allow full access to Photos.
2. **Scan**: saves small previews (1024 px) in `data/<year>/` and groups similar shots. Stops below 8 GB of free disk; scanning again continues.
3. **Filter with Opus**: opens Terminal with an Opus 5.6 session on your Claude subscription. It can only read pictures and save marks. If it stops, **Resume** continues where it was.
4. **Review**: opens a page in your browser. Enter accepts and moves on, Space switches keep/delete, Z enlarges or plays (videos also have a Play button), U undoes. **Type** and **Show** filter the list, for example to reviewed videos. **Approve** saves the list and deletes nothing. Changing any choice later cancels the approval.
5. **Delete approved**: macOS asks for confirmation, once per 500 items. Items stay in Recently Deleted for about 30 days.

Favorites and edited items are never marked or deleted; albums do not protect anything. Items that became a favorite or were edited after the approval are skipped.

`./clean` offers the same steps on the command line. Records stay in `data/<year>/`; `data/lessons.json` tells the next year's session where you disagreed.

Measure: `python3 tools/measure-run.py <year>` gives time, tokens and API-equivalent cost of the scan and the Opus session, per photo and video, and saves `data/<year>/metrics.json`. The icon is drawn by `swift tools/make-icon.swift`.

Tests: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test`

`Sources/PhotoCullCore` comes from shaihi/anotherPhotoCleanerApp.
