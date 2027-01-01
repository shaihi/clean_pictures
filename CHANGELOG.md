# Changelog

Versions follow [semantic versioning](https://semver.org).

## 1.3.1 - 2027-01-02

Security fixes. None of them is known to have been used against anyone.

- A filter session with Claude no longer starts when a setting on your Mac would send your photos and sign-in to another address. Such settings are also ignored for GPT and Gemini.
- Claude runs in a folder that holds only its command, so it cannot read other files of the app.
- Other programs on your Mac can no longer load their code into the app. macOS may ask for access to Photos again after this update.
- The app's data folder is closed to other users of the Mac.
- A malformed request can no longer crash the app, and two choices for one item in one request are refused.
- Notes and album names are shortened and cleaned before a model sees them, and text of a model cannot control Terminal.

## 1.3.0 - 2026-12-30

- **Settings** (Command-comma, or the gear in the toolbar) decides whether favorites, edited items and items in your albums may be suggested for deletion. As before, only those in albums may, until you change it. An item that becomes a favorite or is edited after you approved it is still not deleted. For an edited item, any later change counts, because Photos does not tell what changed. Scanning again makes a new preview of an item that was edited since, and asks for a new choice about it. A finished year or month whose previews are removed stays finished; scan it again to include it.

## 1.2.0 - 2026-12-30

- **Well done!** shows how much space you saved, for photos and videos apart, in total and for every year. Point at a finished month to see it there. The movie of a Live Photo counts as a part of the photo. Sizes are read when you delete, so items deleted with an earlier version are not counted, and the total then says "at least". macOS frees the space when the items leave Recently Deleted, after about 30 days.
- In **Months**, a month that gets done flies to the finished months, with a little confetti. A year that gets done there is celebrated too. With Reduce Motion on in macOS, nothing flies.
- **About Clean Pictures** says who developed the app and links to its code.

## 1.1.0 - 2026-12-30

- **Report a Problem** in the main window and the Help menu opens the form on GitHub with your versions and model filled in. **Report** on the orange error bar adds the message and the step. No photos or descriptions of them are filled in, and nothing is posted until you send it.
- **Months** has the **Well done!** stack too: finished years are at the bottom, one row each, and open into their months. In the other years, finished months shrink to slim colored strips below the months that still need you.
- A scan no longer hangs on Macs with few processor cores.

## 1.0.0 - 2026-12-30

- **Updates from inside the app.** Once a day it asks GitHub for a new version and offers **Update and Restart**. It checks that the download is the file that was released before it replaces anything. Look yourself with **Check for Updates** in the app menu, where you can also turn the daily check off. This version still has to be installed by hand; the next ones do not.
- The version number is in the main window.
- **Review hidden** and **Review** open in windows of the app instead of in your browser. They close by themselves when you press Send, or Approve with nothing left to review, and the main window comes back with the next step. Your photos no longer end up in the history or cache of your browser.
- A calmer review. A photo to delete has a red halo and a small bin in its corner, a photo to decide about has an orange halo, and a photo to keep has none. The reason is below it. The main button says what Enter will do, such as "Keep 1, delete 2". Undo, Keep all and Delete all are buttons too, the other keys are under **?**, and one menu holds what to show, the album and the type.
- **Terms of Use**: you use the app at your own risk. It asks you to agree once, before it opens your library. Read them again under **Help**.
- New **File** menu: Reload Library (⌘R) and Close (⌘W).
- The **Review** button in the main window is a ring that fills up and shows the percentage you have reviewed. It turns from orange to green as you get further. Point at it to see how many are left.
- Finished years are in a colorful **Well done!** stack at the bottom. A year that gets done flies there, with confetti. With Reduce Motion on in macOS, nothing flies.
- When you keep everything, the review ends with **Done**. Before, it told you to press Approve, but the button did not work.
- **Approve** tells you when you changed a photo without accepting it, also one that was suggested to stay.

## 0.13.0 - 2026-12-29

- Changing your mind in the review no longer means going through everything again. **Undo** takes back the groups you accepted, one by one, also after the page was closed. **Reviewed** lists the latest first, and the arrows go round from the last group to the first and back.
- **Review hidden** is a new stage between Scan and Filter. Before anything is sent, the app looks on your Mac for nudity and other photos that could get your account blocked. A page then shows what is hidden and what will be sent. Click photos or drag over them to select, move them to the other side with one button, and undo with ⌘Z. Nothing is sent until you press Send. Hidden photos get no suggestion, and you decide about them in the review.
- A simpler window: every year is one row with five icons and one button. Years that are done or not started take less room, and what waits for you comes first.
- Claude can only open the pictures of the group it is judging, as was already so for GPT and Gemini.
- Filtering runs inside the app instead of in a Terminal window. The bottom of the window shows what the model says, which photos it looks at and how far it is, with a Stop button.
- While a year or month is being filtered, its button says so instead of offering Resume, and a second filter can't start by accident. Quitting during a scan, filter or deletion asks first.
- A scan that was stopped shows how far it came and offers **Resume scan**. Before, the year looked as if it was never scanned.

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
