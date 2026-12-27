<p align="center"><img src="docs/icon.png" width="128" alt=""></p>
<h1 align="center">Clean Pictures</h1>
<p align="center">Clean up Apple Photos one year or one month at a time. Claude suggests what to delete, you decide, and nothing goes without your approval.</p>
<p align="center">
  <a href="https://github.com/shaihi/clean_pictures/releases/latest"><img src="https://img.shields.io/github/v/release/shaihi/clean_pictures" alt="Latest release"></a>
  <a href="https://github.com/shaihi/clean_pictures/actions/workflows/ci.yml"><img src="https://github.com/shaihi/clean_pictures/actions/workflows/ci.yml/badge.svg" alt="Tests"></a>
  <img src="https://img.shields.io/badge/macOS-15%2B-blue" alt="macOS 15 or later">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="MIT license"></a>
</p>

![The review page: three similar photos of a dog, one marked keep and two marked delete, each with a reason](docs/review.jpg)

- **Finds what you would not miss:** near-duplicates, blurry and accidental shots, old screenshots, receipts and pointless videos. Each suggestion comes with a reason.
- **Keeps the best of similar shots**, judged by faces, eyes and expressions rather than sharpness alone.
- **Leaves favorites and edited items alone**, always.
- **Fast to review:** whole groups side by side, one key to accept, videos play in place.
- **Deletes only what you approved.** macOS asks once more, and items stay in Recently Deleted for about 30 days.

## Install

You need macOS 15 or later and a paid [Claude plan](https://claude.com/pricing) that includes Opus, such as Pro or Max.

1. Download `Clean-Pictures-<version>.dmg` from the [latest release](https://github.com/shaihi/clean_pictures/releases/latest), open it, and drag **Clean Pictures** to Applications.
2. Open the app. macOS blocks it the first time, because it is not notarized by Apple. Go to **System Settings > Privacy & Security**, scroll down and choose **Open Anyway**.
3. Allow **full access** to Photos when asked.
4. If the app says that Claude Code is not installed, choose **Install**. This is Anthropic's program that looks at the photos. It is about 340 MB, goes in your home folder and needs no password.

After an update, macOS asks for steps 2 and 3 again. You can also [build it yourself](#build-from-source).

## Use

| By year | By month |
|---|---|
| ![The app window listing years, each with its progress and next step](docs/years.png) | ![The app window with a tile for every month of a year](docs/months.png) |

Choose **Years** or **Months** at the top. Both work on the same record: a month you finish counts for its year, and you can switch at any time. Each one shows its progress and a button for the next of four steps. The **…** menu has all of them.

1. **Scan** saves small previews and groups similar shots. It stops when less than 8 GB of disk is free; scanning again continues.
2. **Filter with Opus** opens Terminal with a Claude Code session that marks the photos and videos. If you are not signed in to Claude, the app opens the sign-in in your browser first. The first time, Claude also asks whether you trust the folder of this app: press the down arrow to choose **Yes**, then Return. If the session stops, **Resume** continues where it was.
3. **Review** opens a page in your browser. **Approve** saves your list and deletes nothing. Changing a choice later cancels the approval.
4. **Delete** removes the approved items, after macOS asks you to confirm, once per 500 items.

| Key in the review | |
|---|---|
| Enter | accept this group, go to the next |
| ← → | choose a picture |
| Space | switch between keep and delete |
| Z | enlarge, or play a video |
| K / D | keep all / delete all |
| U | undo |
| ↑ ↓ | previous / next without accepting |

**Type** and **Show** filter the list, for example to videos you already reviewed.

**What to expect:** a year with 2,300 photos and videos took 30 minutes to scan, much of it downloading from iCloud, and 21 minutes to mark. It used 460 MB of disk for previews and counted towards the subscription's usage limits.

## Why Opus? A comparison of four models

The app uses Claude Opus. To see whether another model could do the job, four models judged the same 1,621 photos from one real year of family pictures. Their answers were then compared with what the owner of the photos really deleted after reviewing them: 843 of the 1,621.

| Model (thinking effort) | Found | Unsure | Wrongly marked | Correct delete marks |
|---|---|---|---|---|
| **Claude Opus 5.6** (high) | **95%** | 2% | **64** | **93%** |
| Gemini 4 Neon (high) | 71% | 12% | 91 | 87% |
| DeepSeek V4.1 Flash (high) | 69% | 3% | 127 | 82% |
| GPT-6.3 Astra in Codex (medium) | 53% | 12% | 64 | 88% |

- **Found:** of the 843 deleted photos, the share the model had marked "delete". Higher is better.
- **Unsure:** of the same 843, the share it had marked "maybe", which leaves the choice to you.
- **Wrongly marked:** photos the model marked "delete" but the owner kept. Lower is better.
- **Correct delete marks:** of all photos the model marked "delete", the share the owner did delete. Higher is better.

**Result:** Opus found the most and was right most often, so the app uses it. Gemini came second. GPT made as few wrong marks as Opus, but missed almost half of the photos to delete, mostly dull views and pictures of food or parked cars. Most wrong marks, for every model, were similar shots: the owner kept both, or preferred the other one.

**How it was tested:** every model got the same rules and the same groups of about 15 photos, and gave each photo one verdict: keep, delete or maybe. Videos and private photos were left out.

**Limits of this test:**

- It favors Opus. The owner reviewed suggestions from Opus, not from the other models, and may have agreed with some of them only because they were already marked.
- The models did not see the photos in the same way. Gemini and GPT got only sheets of small pictures. Opus got the same sheets and could open larger versions. DeepSeek got each photo separately and larger. The reason is timing: Opus and DeepSeek were tested before the owner deleted the photos, and the app removes the larger previews of deleted photos. When Gemini and GPT were tested, only the sheets were left. Larger pictures might have improved their results.
- It covers one person's photos from one year. DeepSeek ran twice and found 69% the first time and 66% the second, so a difference of a few points means little.

## Privacy

- **Sent to Anthropic:** Claude looks at small versions of your photos and at frames of your videos, with their dates and album names. They go to Anthropic through your own Claude Code account, under its [privacy terms](https://www.anthropic.com/legal/privacy). If you do not want that, do not use the Filter step.
- **Everything else stays on your Mac.** There is no other server, account, tracking or analytics. The review page is served by the app to this Mac only, behind a secret token.
- **The Claude session can only read files and save marks.** It is not allowed any command that deletes.
- Previews and choices are in `~/Library/Application Support/Clean Pictures`. Delete that folder to remove them.

## Good to know

- This is an early version. So far it has cleaned one real year: 943 of 2,342 items deleted, exactly the approved ones. Start with a single month, and check Recently Deleted afterwards.
- Similar shots taken around midnight at the end of a month stay together, in the month of the first one.
- In a burst, Photos shows one picture and hides the rest. What happens to the hidden ones when the visible one is deleted has not been tested.
- Deleting from Photos deletes from every device that shares your iCloud Photos.
- The download also contains an Intel version, which has not been tested.

## Build from source

You need Xcode 16 or later.

```sh
git clone https://github.com/shaihi/clean_pictures.git
cd clean_pictures
./build-app.sh
open "build/Clean Pictures.app"
```

This copy keeps its files in `data/` inside the folder. `./clean` offers the same steps on the command line. See [CONTRIBUTING](CONTRIBUTING.md) for tests, trial runs without touching Photos, and releases.

## Help

[Open an issue](https://github.com/shaihi/clean_pictures/issues/new/choose) for a problem or an idea. Changes are listed in the [changelog](CHANGELOG.md).

## License

[MIT](LICENSE). The photos in the screenshots are CC0, from Wikimedia Commons ([details](docs/CREDITS.md)). Not affiliated with Apple or Anthropic.
