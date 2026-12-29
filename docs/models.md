# Models: time, plan usage and comparison

The short version is in the [README](../README.md#which-model).

## Time and plan usage by album size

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

## Comparison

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
