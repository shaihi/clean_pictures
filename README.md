<p align="center"><img src="docs/icon.png" width="128" alt=""></p>
<h1 align="center">Clean Pictures</h1>
<p align="center">Clean up Apple Photos one year or one month at a time. Claude, GPT or Gemini suggests what to delete, you decide, and nothing goes without your approval.</p>
<p align="center">
  <a href="https://github.com/shaihi/clean_pictures/releases/latest"><img src="https://img.shields.io/github/v/release/shaihi/clean_pictures" alt="Latest release"></a>
  <a href="https://github.com/shaihi/clean_pictures/actions/workflows/ci.yml"><img src="https://github.com/shaihi/clean_pictures/actions/workflows/ci.yml/badge.svg" alt="Tests"></a>
  <img src="https://img.shields.io/badge/macOS-15%2B-blue" alt="macOS 15 or later">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="MIT license"></a>
</p>

<p align="center"><a href="docs/promo.mp4"><img src="docs/promo.jpg" width="720" alt="Watch the promo, 38 seconds, with sound"></a></p>

![The review page: three similar photos of a dog, one marked keep and two marked delete, each with a reason](docs/review.jpg)

- **Finds what you would not miss:** near-duplicates, blurry and accidental shots, old screenshots, receipts and pointless videos. Each suggestion comes with a reason.
- **Keeps the best of similar shots**, judged by faces, eyes and expressions rather than sharpness alone.
- **Leaves favorites and edited items alone**, always.
- **Fast to review:** whole groups side by side, one key to accept, videos play in place.
- **Deletes only what you approved.** macOS asks again before each group of 500, and items stay in Recently Deleted for about 30 days.

## Install

You need macOS 15 or later and an account with one of these. The app uses your own plan, never an API key.

| Choice | Program | Plan |
|---|---|---|
| **Claude Opus** (default, [found the most](#which-model-a-comparison)) | Claude Code | a paid [Claude plan](https://claude.com/pricing) that includes Opus, such as Pro or Max |
| GPT | Codex | a paid [ChatGPT plan](https://learn.chatgpt.com/docs/pricing), such as Plus or Pro |
| Gemini | Antigravity CLI | a Google account; [Google AI Pro and Ultra](https://antigravity.google/docs/plans/) have higher limits |

1. Download `Clean-Pictures-<version>.dmg` from the [latest release](https://github.com/shaihi/clean_pictures/releases/latest), open it, and drag **Clean Pictures** to Applications.
2. Open the app. macOS blocks it the first time, because it is not notarized by Apple. Go to **System Settings > Privacy & Security**, scroll down and choose **Open Anyway**.
3. Allow **full access** to Photos when asked.
4. To use GPT or Gemini, choose it in the menu at the top right.
5. If the app says that the program is not installed, choose **Install**. It runs the installer of Anthropic, OpenAI or Google, takes 300 to 440 MB in your home folder and needs no password.

After an update, macOS asks for steps 2 and 3 again. You can also [build it yourself](#build-from-source).

## Use

![A year from start to finish: scan, check for private photos, filter, review, delete](docs/tutorial.gif)

| By year | By month |
|---|---|
| ![The app window listing years, each with its progress and next step](docs/years.png) | ![The app window with a tile for every month of a year](docs/months.png) |

Choose **Years** or **Months** at the top. Both work on the same record: a month you finish counts for its year, and you can switch at any time. Each one shows its progress and a button for the next of five steps. The **…** menu has all of them.

1. **Scan** saves small previews and groups similar shots. It stops when less than 8 GB of disk is free or when you quit the app; **Resume scan** continues where it was.
2. **Review hidden** comes first, because it decides what may be sent. If you are not signed in, the app opens the sign-in in your browser. Your Mac then looks for photos with nudity and others that could get your account blocked, which takes about half a second per photo. A page opens in your browser with two tabs, **Hidden** and **To send**. Click photos or drag over them to select, then press the button at the bottom to move them to the other tab. Look through **To send** as well, then press **Send** at the top. Nothing is sent before that.
3. **Filter** starts by itself when you continue. The model (Opus, GPT or Gemini) marks the photos and videos, and the bottom of the window shows what it says and how far it is. Keep the app open until it is done. If it stops early, **Resume** continues where it was, also with another model.
4. **Review** opens a page in your browser. Hidden photos are at the end, without a suggestion. **Approve** saves your list and deletes nothing. Changing a choice later cancels the approval.
5. **Delete** removes the approved items, 500 at a time. macOS asks you to confirm each group, because it does not let an app delete from Photos without asking. For 2,800 items that is six dialogs. If you cancel one, the groups before it stay deleted and the rest stays in Photos.

| Key in the review | |
|---|---|
| Enter | accept this group, go to the next |
| ← → | choose a picture |
| Space | switch between keep and delete |
| Z | enlarge, or play a video |
| K / D | keep all / delete all |
| U | undo the last accepted group; press again for the one before |
| ↑ ↓ | previous / next without accepting |

**Type** and **Show** filter the list, for example to videos you already reviewed.

**What to expect:** six years with 2,800 to 4,100 photos and videos each took 19 minutes to almost 2 hours to scan, depending on how much had to come from iCloud. Their previews use 670 to 970 MB of disk per year. Marking a year of 3,400 with Opus took about 40 minutes.

### Time and plan usage by album size

Filtering counts towards the limits of your plan. These are estimates for the **Filter** step only:

| Photos | Claude Opus: time | Claude Max 20x: weekly limit | GPT: time | ChatGPT Plus: weekly limit | ChatGPT Plus: 5-hour limit | Gemini: time |
|---|---|---|---|---|---|---|
| 500 | 5 min | under 1% | 12 min | 6% | a third | 1 hour |
| 1,000 | 10 min | under 1% | 25 min | 11% | two thirds | 2 hours |
| 4,000 | 40 to 50 min | 1 to 3% | 1.5 hours, plus waiting | 45% | 3 windows | 8 hours |
| 10,000 | 1.5 to 2 hours | 2 to 7% | 4 hours, plus waiting | 110%: over a week | 7 windows | 20 hours |

- **Opus** times come from three whole years in the app, 2,342, 3,427 and 5,297 photos and videos. The low end of the usage comes from the largest one, on the Max plan with 20x usage; the high end from a day with about 11,600 photos and other work on the same plan. Smaller Claude plans have lower limits, so the same photos take a larger share. Those were not measured.
- **GPT** is based on one run of 1,445 photos, which took 16% of the weekly limit and 98% of the 5-hour limit. At a limit the filter stops; choose **Resume** after the reset, or continue with another model.
- **Gemini** is based on the time of the same 1,445 photos. How much of a Google plan that takes is unknown; the run did not reach a limit.
- Other use of the same plan counts too, and videos and long groups change the numbers. Treat them as a rough guide.

## Which model? A comparison

Claude Opus is the default. To see whether another model could do the job, several models judged the same photos from three real years of family pictures. Their answers were then compared with what the owner chose to delete after reviewing the suggestions.

**2020:** 1,621 photos, of which the owner deleted 843.

| Model (thinking effort) | Found | Unsure | Wrongly marked | Correct delete marks | Time per 100 photos* |
|---|---|---|---|---|---|
| **Claude Opus 5.6** (high) | **95%** | 2% | **64** | **93%** | 1 min |
| Gemini 4 Neon (high) | 71% | 12% | 91 | 87% | 9 min |
| DeepSeek V4.1 Flash (high) | 69% | 3% | 127 | 82% | 4 min |
| GPT-6.3 Astra in Codex (medium) | 53% | 12% | **64** | 88% | 2 min |

**2015:** 362 photos, of which the owner chose to delete 125. DeepSeek was not tested on this year.

| Model (thinking effort) | Found | Unsure | Wrongly marked | Correct delete marks | Time per 100 photos* |
|---|---|---|---|---|---|
| **Claude Opus 5.6** (high) | **98%** | 1% | 35 | 78% | 1 min |
| Gemini 4 Neon (high) | 74% | 5% | 41 | 69% | 9 min |
| GPT-6.3 Astra in Codex (medium) | 70% | 2% | **23** | **79%** | 1 min |

**2016:** 1,445 photos, of which the owner deleted 747. This is the fairest of the three tests: every model got the same sheets and could open the same larger versions, one group at a time. DeepSeek was not tested.

Opus is in the table twice. The app first marked 2016 with Opus, and the owner decided what to delete while looking at those marks (last row). For this test Opus then judged the photos again from scratch, like the other two. Only the first three rows can be compared with each other.

| Model (thinking effort) | Found | Unsure | Wrongly marked | Correct delete marks | Same choice | Time per 100 photos* |
|---|---|---|---|---|---|---|
| Gemini 4 Neon (high) | **70%** | 9% | 117 | 82% | **76%** | 12 min |
| Claude Opus 5.6 (high) | 61% | 15% | 87 | **84%** | 74% | **2 min** |
| GPT-6.3 Astra in Codex (medium) | 57% | 4% | **83** | **84%** | 72% | **2 min** |
| *For reference: the original Opus marks, which the owner saw while deciding* | *90%* | *8%* | *88* | *88%* | *89%* | *not measured* |

When all three models said delete (402 photos), the owner had deleted 89%. When none of them did (715 photos), the owner had still deleted 24%.

\* **The times are only an indication. They were not measured under the same conditions:** the runs took place at different times, some with several groups at once, and the models did not get the same pictures. Opus in 2020 is the whole run in the app, with videos; in 2015 it is a later run with only the sheets. In 2016 the three models ran at the same time on one Mac. The times add up the groups as if they ran one after another.

- **Found:** of the photos the owner chose to delete, the share the model had marked "delete". Higher is better.
- **Unsure:** of those same photos, the share it had marked "maybe", which leaves the choice to you.
- **Wrongly marked:** photos the model marked "delete" but the owner kept. Lower is better.
- **Correct delete marks:** of all photos the model marked "delete", the share the owner chose to delete. Higher is better.
- **Same choice** (2016 only): of all photos, the share where model and owner agreed, with "maybe" counted as keep. Marking nothing would score 48%. Higher is better.

**Result:** no model is best at everything. In the runs that the owner reviewed, Opus found by far the most (90 to 98%), but much of that lead comes from the test itself. When Opus judged the photos again under the same conditions as the others, it was about level with GPT in 2016, and Gemini found more. Gemini also made the most wrong marks of the three in every year and took about six times as long as Opus in 2016. GPT made the fewest wrong marks or as few as Opus, but it missed 30 to 47% of the photos to delete. Opus stays the default: it is fast, about as precise as GPT, and leaves more of the doubtful photos to you as "maybe". Most wrong marks were similar shots: the owner kept both, or preferred the other one.

**How it was tested:** every model got the same rules and the same groups of 15 to 20 photos, and gave each photo one verdict: keep, delete or maybe. Videos and private photos were left out.

**Limits of this test:**

- It favors Opus, above all in "Found". The owner reviewed suggestions from Opus, not from the other models, and may have agreed with some of them only because they were already marked.
- A later test on the 2015 photos suggests how much. Opus judged them again under the same conditions as Gemini and GPT: only the sheets, one group at a time. In two runs it found 66% and 69%, with 22% and 19% unsure and 29 wrong marks each time. That is no better than the other two in "Found". Its 98% comes from the run whose suggestions the owner reviewed, which was also one long session with larger views. In 2016 the same happened: 90% in the reviewed run and 61% in a new one. This was not repeated for 2020.
- Videos were in none of the tests. The app also shows them to GPT and Gemini, which has only been tried on 45 items.
- In 2020 and 2015 the models did not see the photos in the same way. Gemini and GPT got only sheets of small pictures. Opus got the same sheets and could open larger versions. DeepSeek got each photo separately and larger. The reason is timing: in 2020, Opus and DeepSeek were tested before the owner deleted the photos, and the app removes the larger previews of deleted photos. When Gemini and GPT were tested, only the sheets were left. The 2015 test worked the same way, to stay comparable. Larger pictures might have improved their results.
- In 2015 the rules for every model also said what the owner had kept in 2020. In 2016 they said it for 2020 and 2015. The 2020 test had no such history.
- It covers one person's photos from three years. 2015 is a small set, and 2016 is a sample of 110 random days without papers and screenshots. DeepSeek ran twice on 2020 and found 69% the first time and 66% the second, so a difference of a few points means little.

## Privacy

- **Sent to the company you choose:** the model looks at small versions of your photos and at frames of your videos, with their dates and album names. They go through your own account to [Anthropic](https://www.anthropic.com/legal/privacy), [OpenAI](https://openai.com/policies/privacy-policy/) or [Google](https://antigravity.google/terms), under the terms of that company. If you do not want that, do not use the Filter step.
- **Training:** on personal plans these companies may use what you send to improve their models, depending on a setting in your account. Check it before you filter.
- **Private photos stay on your Mac, but check them yourself.** Companies check pictures automatically and can mistake a photo of a child in the bath for abuse and block the account. The app therefore hides nudity, underwear, people on a toilet, breastfeeding, sexual pictures and wounds before it sends anything. Swimwear and bare chests are not hidden. It does this on your Mac and changes nothing in your library. In a test with family photos it hid all 22 that an earlier search had called naked, and 1 of 110 ordinary ones. In real use on three whole years, 11,693 photos and videos, it hid 656 (6%). The owner put 584 of those back and found none to add. So most of what it hides is harmless, and it can still miss one: look through **To send** before you press **Send**.
- The search needs macOS 27 with Apple Intelligence turned on. If you build the app yourself, it also needs Xcode 27. Without them it uses simpler picture labels, which find about half as much, and the app says so.
- A model can only open the pictures of the group it is judging, never a hidden one. To keep a photo out of the app altogether, move it to the Hidden album before you scan.
- **Everything else stays on your Mac.** There is no other server, account, tracking or analytics. The review page is served by the app to this Mac only, behind a secret token.
- **The model cannot delete anything.** The Claude session can only read files and save marks. GPT and Gemini get a folder with the pictures of one batch and only answer; the app saves the marks. They cannot run commands, change files or open your other files. Gemini can still search the web, which its program does not let the app turn off.
- Previews and choices are in `~/Library/Application Support/Clean Pictures`. Delete that folder to remove them.
- **No history is kept on your Mac.** Claude Code and Codex run without saving the session. The Antigravity CLI always saves a copy of every batch, which the app deletes after each answer. Filter sessions with Claude from before version 0.12.0 are still in `~/.claude/projects`, with the pictures; Claude Code removes them after 30 days unless you changed that.

## Good to know

- This is an early version. So far it has cleaned four years of one library, two large and two small: 3,877 of 8,241 items deleted, or 47%. Start with a single month, and check Recently Deleted afterwards.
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

[MIT](LICENSE). The photos in the screenshots are CC0, from Wikimedia Commons ([details](docs/CREDITS.md)). Not affiliated with Apple, Anthropic, OpenAI or Google.
