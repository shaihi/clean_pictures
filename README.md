<p align="center"><img src="docs/icon.png" width="128" alt=""></p>
<h1 align="center">Clean Pictures</h1>
<p align="center">Clean up Apple Photos one year or one month at a time. Claude, GPT or Gemini suggests what to delete, you decide, and nothing goes without your approval.</p>
<p align="center">
  <a href="https://github.com/shaihi/clean_pictures/releases/latest"><img src="https://img.shields.io/badge/release-v1.3.1-blue" alt="Latest release: 1.3.1"></a>
  <a href="https://github.com/shaihi/clean_pictures/actions/workflows/ci.yml"><img src="https://github.com/shaihi/clean_pictures/actions/workflows/ci.yml/badge.svg" alt="Tests"></a>
  <img src="https://img.shields.io/badge/macOS-15%2B-blue" alt="macOS 15 or later">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="MIT license"></a>
</p>

https://github.com/user-attachments/assets/bda21176-62ad-4316-80c0-1f7630d55481

![The review window: three similar photos of a dog, one to keep and two to delete, with a red halo and a reason](docs/review.jpg)

- **Finds** near-duplicates, blurry shots, old screenshots, receipts and pointless videos, and says why.
- **Keeps the best** of similar shots, judged by faces and expressions.
- **Leaves favorites and edited items alone**, unless you allow them in **Settings**. There you can also protect everything in your albums.
- **Deletes only what you approve.** Items stay in Recently Deleted for about 30 days.

## Install

You need macOS 15 or later and a plan with one of these. No API key.

| Model | Plan |
|---|---|
| **Claude Opus** (default) | paid [Claude plan](https://claude.com/pricing) with Opus, such as Pro or Max |
| GPT | paid [ChatGPT plan](https://learn.chatgpt.com/docs/pricing), such as Plus or Pro |
| Gemini | Google account; [AI Pro and Ultra](https://antigravity.google/docs/plans/) have higher limits |

1. Download the DMG from the [latest release](https://github.com/shaihi/clean_pictures/releases/latest) and drag **Clean Pictures** to Applications.
2. Open it. macOS blocks it, because it is not notarized by Apple. Go to **System Settings > Privacy & Security** and choose **Open Anyway**.
3. Agree to the [Terms of Use](TERMS.md) and allow **full access** to Photos.
4. For GPT or Gemini, choose it at the top right.
5. If the app asks, choose **Install** to add the company's own program (300 to 440 MB).

The app looks for a new version once a day. **Update and Restart** installs it, and macOS then asks for Photos again. You can turn the daily check off in the **Clean Pictures** menu.

## Use

![A year from start to finish: scan, check for private photos, filter, review, delete](docs/tutorial.gif)

Pick a year or a month. A button shows the next step.

1. **Scan** makes small previews and groups similar shots.
2. **Review hidden** shows which private photos the app will hold back. Check both tabs, **Hidden** and **To send**, then press **Send**. Nothing is sent before that.
3. **Filter** lets the model suggest what to delete. Keep the app open. If it stops, press **Resume**.
4. **Review** the suggestions: a red halo means delete, orange means the model is not sure. Then press **Approve**. This deletes nothing yet.
5. **Delete** what you approved. macOS asks you to confirm every 500 items.

| Key in the review | |
|---|---|
| Enter | accept the group |
| ← → | choose a picture |
| Space | keep or delete |
| K / D | keep all / delete all |
| Z | enlarge, or play a video |
| U | undo the last group |
| ↑ ↓ | previous / next group |

| By year | By month |
|---|---|
| ![The app window listing years, each with its progress and next step](docs/years.png) | ![The app window by month: tiles for the months that need something, slim colored strips for the finished ones, and the finished years below](docs/months.png) |

## Which model?

Three models judged the same 1,445 photos, and the owner's own choices were the answer key.

| Model | Found | Wrongly marked | Time for 1,000 photos | Weekly limit for 1,000 photos |
|---|---|---|---|---|
| **Claude Opus 5.6** | 61% | 87 | 10 min | under 1% of Claude Max 20x |
| Gemini 4 Neon | **70%** | 117 | 2 hours | unknown |
| GPT-6.3 Astra | 57% | **83** | 25 min | 11% of ChatGPT Plus |

*Found* is the share of the deleted photos that the model had marked. *Wrongly marked* are photos the owner kept. Times and limits are estimates.

Opus is the default: it is the fastest, and it leaves more doubtful photos for you to decide. The test covers one person's photos, and the owner had seen earlier suggestions from Opus. [All results and limits](docs/models.md)

## Privacy

- **Filter sends** small versions of your photos and video frames, with dates and album names, to Anthropic, OpenAI or Google through your own account.
- **They may train on it**, depending on your account settings. Check those first.
- **Private photos are held back.** Your Mac looks for nudity and similar pictures, because a company can mistake a child in the bath for abuse and block your account. **It can miss one, so look through To send yourself.** It works best on macOS 27 with Apple Intelligence.
- **The model cannot delete anything.** It only suggests.
- **Nothing else leaves your Mac.** No tracking. The app only asks GitHub whether there is a new version.

[Privacy in detail](docs/privacy.md)

## Good to know

- Start with one month, and check Recently Deleted afterwards.
- Deleting also removes the photos from every device that shares your iCloud Photos.
- A year of 2,800 to 4,100 items took 19 minutes to 2 hours to scan, and up to 1 GB of disk.
- For a burst, Photos shows one picture. What happens to the others when you delete it is not tested.
- The Intel version is not tested.

## Build from source

You need Xcode 16 or later.

```sh
git clone https://github.com/shaihi/clean_pictures.git
cd clean_pictures
./build-app.sh
open "build/Clean Pictures.app"
```

See [CONTRIBUTING](CONTRIBUTING.md) for the command line, tests and releases.

## Help

Choose **Report a Problem** in the app, [open an issue](https://github.com/shaihi/clean_pictures/issues/new/choose) or read the [changelog](CHANGELOG.md).

You use Clean Pictures at your own risk: see the [Terms of Use](TERMS.md). The code has the [MIT license](LICENSE). Photos in the screenshots are CC0 ([credits](docs/CREDITS.md)). Not affiliated with Apple, Anthropic, OpenAI or Google.
