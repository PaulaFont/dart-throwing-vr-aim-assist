# Dart throwing in VR with aim assistance: user study analysis

Replication of R. Boz, "Dart Throwing in Virtual Reality with Aim Assistance," IEEE VR Abstracts and Workshops (VRW) 2026, pp. 1441 to 1442. Godot 4.7, Meta Quest 3 / 3S. Authors of the replication: Paula, Olena, Oliver, Peyman.

Every number in this report is computed by `analyse_study.py` from `study_results/user_study.csv` and `study_results/assist_study.csv`. All values are also in `stats.json`.

## Abstract

Boz (2026) presents an invisible aim assist for VR darts but reports no user evaluation. We rebuilt the game and ran two studies. Study 2 (n = 12, pilot size) tested the assist against no assist with the assist pulling near misses halfway to the board centre. With the assist, players scored a median of 8.5 points per 5 darts, against 7.0 without it (means 8.83 and 5.42). The paired difference was significant by an exact Wilcoxon signed-rank test (p = .0063, rank-biserial r = 0.86). Hits landed 8.35 cm closer to the centre on average (p = .0044). 9 of 12 players preferred the assist, 2 preferred no assist and 1 had no preference. The result holds when the researcher, the repeat participants or the players with a changed throw build are removed one group at a time. It is weaker (n = 6, p = .0625) when all three groups are removed together. The players also rated the help higher with the assist on (p = .0322). This does not establish that they noticed the correction, because the question may have been answered from their better scores. Study 1 (n = 22) compared three aim lines and two throw speed methods with the assist off. It found no difference in score for the aim line (Friedman p = .3958) or the throw speed (p = .3790). The no-line setting felt more natural than the predicted arc (Holm-adjusted p = .0051). The most frequent comments asked for a more consistent throw and a better aim line.

## 1 Introduction

Throwing in VR is less accurate than throwing in real life. Depth cues are weak, the dart has no weight in the hand and the physics differ. Boz (2026) addresses this with an invisible aim assist, sometimes called bullet magnetism. At the moment of release the game predicts where the dart will land. If the landing point is within 0.30 m of the board centre, the dart is re-aimed so that it lands halfway between the predicted point and the centre. The speed is kept. Throws that are further away are not touched. The player never sees the correction.

The paper is a demo paper. It describes the technique but does not measure whether it helps or whether players notice it. The claim that the assist is subtle is therefore untested. We rebuilt the technique in Godot 4.7 for the Meta Quest 3 / 3S and ran a user study to fill this gap.

The evaluation matters for three reasons. First, a technique that changes the physics of a throw should show that it improves scores. Second, it should show that players like it. Third, if the assist is meant to be unnoticed, players should not report that the game helped them. We also added two options of our own, a predicted arc and a peak speed measure, and compared them with the paper's centre guide and average speed.

## 2 Method

### 2.1 Participants

**Table 1.** The two studies. Experience was self-rated from 1 (none) to 10 (a lot) before the grip fitting. Values are median (Q1 to Q3).

|  | Study 1 (main) | Study 2 (aim assist) |
|---|---|---|
| Participants | 22 (P22 to P44; P23 saved no data) | 12 (P49 to P62; P55, P57 did not finish and are not included) |
| Date of sessions | 2026-12-13 to 2026-12-15 | 2026-12-16 |
| Comparisons used here | Aim line (3 settings), throw speed (2 settings) | Aim assist on vs off |
| VR experience | 5.0 (3.0 to 7.0) | 6.0 (4.0 to 8.2) |
| Darts experience | 5.0 (3.0 to 7.0) | 5.0 (3.0 to 6.2) |
| Final questionnaire | Yes (22 of 22 filled in) | No |

Study 1 was designed with three comparisons: aim assist, aim line and throw speed. During Study 1 the assist was misconfigured. The assist centre was left at the default, so the assist pulled the dart towards the spot it was pointing at instead of the board centre, and it rarely acted. The aim assist part of Study 1 does not test the paper's technique. Its data is excluded and is not in the data file. The assist was off in all blocks of the aim line and throw speed comparisons, so those comparisons are not affected. Free-text answers that mention "1.2" or "the aim assist" refer to the excluded part and are not used as evidence about the assist.

Study 2 repeated the aim assist comparison with the assist set correctly (towards the board centre, factor 0.5, cutoff 0.30 m). Three groups of participants are flagged for sensitivity analyses: 1 researcher (P49, a team member); 4 people who also took part in Study 1 (P50, P52, P56, P59); and 3 people (P49, P50, P51) who played a build in which the arm-direction correction of the release velocity was limited to 60 degrees. For the other 9 the build was not logged, most likely without the limit.

### 2.2 Design and procedure

All comparisons are within-subject. A configuration was only shown by its number (for example "Config 2.3"), so participants did not know what changed. The order inside each comparison was counterbalanced. In Study 1 the order of the comparisons was fixed. In each configuration the participant threw 3 practice darts, then 5 counted darts, then answered three questions on a scale from 1 to 5: `aim` ("How well could you hit where you aimed?"), `natural` ("How natural did the throw feel, compared to real darts?") and `help` ("Did the game help you aim better?"). After each comparison the participant answered a preference question. Accidental drops (release slower than 1 m/s) were not counted. Before the comparisons, a grip fitting set the dart grip, which was kept for the whole study. Study 1 ended with an online questionnaire. Study 2 had no questionnaire. All other settings stayed at the baseline: the green guide to the centre, release when the trigger falls below 85 %, peak speed over the last 0.1 s at the dart tip, and assist off (Study 1) or the assist condition under test (Study 2).

The three aim line settings were `no_trajectory`, `centre_guide` (a line to the board centre, as in the paper) and `predicted_arc` (our predicted flight arc, which can be locked on a spot). The two throw speed settings were `peak_velocity` (our fastest 40 ms of the dart tip) and `average_velocity` (the paper's average over about the last 0.1 s).

### 2.3 Measures

Points per 5 counted darts (3, 2 or 1 for the rings of 0.2, 0.4 and 0.6 m diameter, 0 outside, so 0 to 15). Number of board hits among the 5 darts. Mean distance of the board hits from the centre in cm. The three ratings. The preference answers. In Study 2, the number of darts the assist corrected. In Study 1, the final questionnaire (q1 to q6 and q8; q7 is about the excluded assist and is not used) and four free-text answers (q9 to q12).

### 2.4 Analysis

Samples are small, the data are paired and the ratings are ordinal, so we used non-parametric paired tests. **Two conditions:** Wilcoxon signed-rank test, two-sided. The p-value is exact: we enumerate all sign patterns of the tied mid-ranks. Zero differences are dropped. As cross-checks we also give the normal approximation, a paired t-test, an exact sign test and an exact sign-flip permutation test on the mean. **Three conditions:** Friedman test on complete cases (chi-square p-value), then pairwise exact Wilcoxon tests with Holm correction over the three pairs. Kendall's W is the effect size. **Effect size:** matched-pairs rank-biserial correlation r = (W+ minus W-) / (W+ plus W-). It runs from -1 to +1. The sign follows the order in the table (first condition minus second). We report median with Q1 to Q3 (linear interpolation) and mean with SD. **Preferences:** counts, with an exact two-sided binomial test of the two choices (ties excluded) and an exact multinomial test against equal shares for three choices. `trajectory_like_least` is not used for the 5 participants whose answer is flagged unreliable (P31, P32, P36, P41, P44). **Missing values:** `*_mean_dist_cm` is empty when no dart hit the board. It is not zero, so it is not filled in. Distance tests therefore use complete pairs only. A player with no board hit in a configuration has no distance to compare, so that player is left out of the distance tests only. This gives n = 21 for the aim line and n = 21 for the speed comparison (missing: P24 with the centre guide, P31 with average speed). Points and board hits have no missing values and use all 22 players. Distance describes only the darts that hit, so it must be read together with them. In Study 2 no value is missing. **Experience:** Spearman rank correlations with score, per condition and for the on minus off difference. These are exploratory and not corrected for multiple tests. **Free text:** one researcher read q9 to q12 and assigned themes by the rules in Table 13. The coding has not been checked by a second researcher. **Order effects:** in Study 2 from `assist_first`. In Study 1 the configuration number is the position in which the block was played: the study code (`scripts/study/study_controller.gd`, `make_plan`) numbers each configuration `part.position`, so 2.1 was always the first block of part 2, 2.2 the second and 3.1 the first block of part 3. Study 2 is pilot size, so we give effect sizes and do not claim more than the data allow. Random numbers (jitter in figures, bootstrap) use a fixed seed (20261218).

Data checks run by the script: all rows have 5 counted darts (True); rows where empty distance and zero hits disagree, or points exceed 3 times the hits: 0; Study 2 `prefer_config` that disagrees with the configuration numbers: 0.

## 3 Results

### 3.1 Aim assist (Study 2)

Table 2 gives the main outcomes. With the assist on, the median score rose from 7.0 to 8.5 points. The difference was positive for 10 players, negative for 2 and zero for 0. Figure 1 shows each player.

**Table 2.** Study 2: assist off vs assist on. Mean (SD) and median (Q1 to Q3). Difference is on minus off. W+ / W- are the rank sums of positive and negative differences. p is the exact two-sided Wilcoxon test. r is the rank-biserial correlation (positive favours the assist for points and hits; negative means closer for distance).

| Outcome | n | Off mean (SD) | Off median (Q1 to Q3) | On mean (SD) | On median (Q1 to Q3) | Mean diff. | W+ / W- | p | r |
|---|---|---|---|---|---|---|---|---|---|
| Points per 5 darts | 12 | 5.42 (4.19) | 7.0 (1.8 to 8.2) | 8.83 (3.27) | 8.5 (6.0 to 12.0) | +3.42 | 72.5 / 5.5 | .0063 | +0.86 |
| Mean distance of hits (cm) | 12 | 25.90 (11.45) | 24.7 (16.9 to 32.6) | 17.55 (6.36) | 16.6 (13.4 to 21.7) | -8.35 | 5.0 / 73.0 | .0044 | -0.87 |
| Board hits (of 5) | 12 | 4.33 (0.78) | 4.5 (4.0 to 5.0) | 4.50 (0.80) | 5.0 (4.0 to 5.0) | +0.17 | 10.0 / 5.0 | .7500 | +0.33 |

![Figure 1](figures/fig1_points_assist.png)

*Figure 1. Study 2: points per 5 darts for each player with the assist off and on. Each line is one player. The black line joins the medians. Lines are shifted slightly so that equal values stay visible.*

The mean gain was 3.42 points (bootstrap 95 % interval 1.75 to 5.00). The mean score with the assist was 63.1 % higher than without it (ratio of means 1.63). The assist corrected a median of 3.5 of the 5 darts per player (range 1 to 5).

Hits landed on average 8.35 cm closer to the centre with the assist (bootstrap 95 % interval of the difference on minus off: -14.7 to -3.0 cm; Figure 2). The number of board hits did not change (p = .7500; only 5 players differed). So the gain in points comes from darts landing nearer the centre, not from more darts reaching the board. Distance is measured on hits only, so the players with few hits (for example P53 without the assist) contribute a value based on fewer darts.

![Figure 2](figures/fig2_distance_assist.png)

*Figure 2. Study 2: mean distance of board hits from the board centre, assist off and on. Lower is better. Each line is one player.*

The p-value depends on the test. Table 3 gives all of them for the same data.

**Table 3.** Study 2: p-values of different paired tests for the two main outcomes. The exact Wilcoxon test is the primary test of this report.

| Test | Points | Distance |
|---|---|---|
| Exact Wilcoxon signed-rank (primary) | .0063 | .0044 |
| Wilcoxon, normal approximation | .0084 | .0076 |
| Wilcoxon, normal approximation with continuity correction | .0094 | .0085 |
| Exact sign-flip permutation test on the mean | .0063 | .0044 |
| Paired t-test | .0024 | .0219 |
| Exact sign test | .0386 | .0386 |

All tests agree on the direction, and all are below .05. The exact Wilcoxon test and the permutation test give the same p for points (.0063). For distance the normal approximation is less accurate at this sample size (.0085 with continuity correction, against the exact .0044).

**Ratings.** Table 4 and Figure 3 show the three ratings. All three were higher with the assist on.

**Table 4.** Study 2: ratings (1 to 5) with the assist off and on. Median (Q1 to Q3). n used is the number of non-zero differences. Exact two-sided Wilcoxon test. Positive r favours the assist.

| Rating | n | Off | On | n used | W+ / W- | p | r |
|---|---|---|---|---|---|---|---|
| Aim | 12 | 3.0 (2.0 to 3.0) | 4.0 (3.0 to 4.2) | 12 | 67.5 / 10.5 | .0229 | +0.73 |
| Natural | 12 | 3.0 (2.0 to 3.2) | 4.0 (3.0 to 4.2) | 9 | 42.0 / 3.0 | .0234 | +0.87 |
| Help | 12 | 2.0 (1.0 to 3.2) | 4.0 (3.0 to 4.2) | 11 | 57.0 / 9.0 | .0322 | +0.73 |

![Figure 3](figures/fig3_ratings_assist.png)

*Figure 3. Study 2: ratings (1 to 5) with the assist off and on, one panel per question. Each line is one player: blue is higher with the assist, orange is lower and grey is unchanged. The black line joins the medians. Lines are shifted slightly so that equal values stay visible.*

With 3 ratings tested, a Bonferroni limit would be .0167. The aim rating (p = .0229), natural rating (p = .0234) and help rating (p = .0322) do not pass it, so treat the ratings as supporting evidence only.

**Preference.** 9 of 12 players preferred the assist on, 2 (P50, P54) preferred it off and 1 (P62) had no preference (Figure 5). Among the 11 with a preference, an exact binomial test gives p = .0654. The count is clear but the test is not significant at this sample size.

**Sensitivity.** Table 5 repeats the main tests after removing each flagged group. The direction is the same in every subset. The exact p-value stays below .05 when the researcher, the repeat participants or the 60-degree build players are removed one group at a time. When all three groups are removed, 6 players remain (P53, P54, P58, P60, P61, P62). The mean gain is still 3.83 points, but with n = 6 the smallest possible two-sided exact p-value is .0313, and the observed p-value is .0625.

**Table 5.** Study 2: sensitivity analyses. Mean differences are on minus off. p is the exact two-sided Wilcoxon test. Preference is assist on / assist off / no preference.

| Subset | n | Points: mean diff. | Points: p | Points: r | Distance: mean diff. (cm) | Distance: p | Preference |
|---|---|---|---|---|---|---|---|
| All participants | 12 | +3.42 | .0063 | +0.86 | -8.35 | .0044 | 9 / 2 / 1 |
| Without researcher (P49) | 11 | +3.36 | .0127 | +0.83 | -9.00 | .0059 | 8 / 2 / 1 |
| Without repeat participants | 8 | +3.50 | .0234 | +0.92 | -7.74 | .0391 | 6 / 1 / 1 |
| Without 60-degree build (P49 to P51) | 9 | +4.22 | .0078 | +0.96 | -10.73 | .0117 | 7 / 1 / 1 |
| Without all flagged | 6 | +3.83 | .0625 | +0.90 | -9.62 | .0938 | 4 / 1 / 1 |

**Order and learning.** 5 players had the assist first and 7 had it second. Over all 12 players the first block scored a median of 7.5 and the second block 7.5 points (exact Wilcoxon p = .7139, r = +0.13), so we see no sign of learning or tiring across the two blocks. The gain from the assist was a median of 6.0 points for players who had it first and 2.0 for players who had it second. The two groups did not differ clearly (Mann-Whitney p = .2523, n = 5 and 7).

Players also threw some darts the script flags as stray (more than 35 degrees off the board direction): 19 of 418 forward throws in the whole session, 12 of them by P51. These throws include practice and are not part of the scores.

### 3.2 Trajectory (Study 1)

Study 1 compared the three aim line settings with the assist off. Table 6 shows the outcomes and the Friedman tests, and Table 7 the pairwise tests. Figure 4 (left) shows the scores.

**Table 6.** Study 1: aim line settings. Median (Q1 to Q3); mean (SD). Friedman test on complete cases (2 df).

| Outcome | n | No line | Centre guide | Predicted arc | Friedman chi-square | p | Kendall W |
|---|---|---|---|---|---|---|---|
| Points per 5 darts | 22 | 6.5 (5.0 to 8.8); 6.68 (2.83) | 5.0 (3.0 to 9.8); 5.73 (3.77) | 6.5 (4.2 to 8.0); 6.00 (3.15) | 1.85 | .3958 | 0.042 |
| Board hits (of 5) | 22 | 5.0 (4.0 to 5.0); 4.45 (0.74) | 5.0 (3.2 to 5.0); 4.09 (1.48) | 5.0 (4.0 to 5.0); 4.23 (1.19) | 0.12 | .9439 | 0.003 |
| Mean distance of hits (cm) | 21 | 22.8 (17.4 to 25.7); 21.84 (7.24) | 20.7 (16.7 to 30.0); 22.98 (8.85) | 23.3 (17.2 to 24.6); 24.04 (9.79) | 1.81 | .4046 | 0.043 |
| Rating: aim | 22 | 4.0 (3.0 to 4.0); 3.73 (0.98) | 3.0 (3.0 to 4.0); 3.18 (1.10) | 3.0 (3.0 to 4.0); 3.18 (1.01) | 4.41 | .1101 | 0.100 |
| Rating: natural | 22 | 4.0 (3.0 to 4.8); 3.86 (0.89) | 3.0 (3.0 to 4.0); 3.14 (0.89) | 3.0 (2.2 to 3.8); 2.95 (1.00) | 9.39 | .0092 | 0.213 |
| Rating: help | 22 | 3.0 (3.0 to 4.0); 3.23 (1.15) | 3.0 (2.0 to 4.0); 3.09 (1.06) | 3.0 (2.0 to 4.0); 2.91 (1.11) | 1.19 | .5503 | 0.027 |

**Table 7.** Study 1: pairwise exact Wilcoxon tests between aim line settings with Holm correction over the three pairs of each outcome. Positive r means the first setting is higher.

| Outcome | Pair | n | n used | W+ / W- | p | p (Holm) | r |
|---|---|---|---|---|---|---|---|
| Points | No line vs Centre guide | 22 | 20 | 136.0 / 74.0 | .2558 | .7673 | +0.30 |
| Points | No line vs Predicted arc | 22 | 20 | 128.0 / 82.0 | .4019 | .8039 | +0.22 |
| Points | Centre guide vs Predicted arc | 22 | 20 | 95.5 / 114.5 | .7341 | .8039 | -0.09 |
| Board hits | No line vs Centre guide | 22 | 12 | 54.0 / 24.0 | .2471 | .7412 | +0.38 |
| Board hits | No line vs Predicted arc | 22 | 12 | 45.5 / 32.5 | .6460 | 1.0000 | +0.17 |
| Board hits | Centre guide vs Predicted arc | 22 | 13 | 42.0 / 49.0 | .8481 | 1.0000 | -0.08 |
| Distance | No line vs Centre guide | 21 | 21 | 98.0 / 133.0 | .5621 | 1.0000 | -0.15 |
| Distance | No line vs Predicted arc | 21 | 21 | 84.5 / 146.5 | .2916 | .8748 | -0.27 |
| Distance | Centre guide vs Predicted arc | 21 | 21 | 109.5 / 121.5 | .8449 | 1.0000 | -0.05 |
| Aim | No line vs Centre guide | 22 | 15 | 86.0 / 34.0 | .1423 | .2959 | +0.43 |
| Aim | No line vs Predicted arc | 22 | 12 | 61.0 / 17.0 | .0986 | .2959 | +0.56 |
| Aim | Centre guide vs Predicted arc | 22 | 17 | 72.0 / 81.0 | .8575 | .8575 | -0.06 |
| Natural | No line vs Centre guide | 22 | 16 | 109.5 / 26.5 | .0323 | .0646 | +0.61 |
| Natural | No line vs Predicted arc | 22 | 13 | 87.5 / 3.5 | .0017 | .0051 | +0.92 |
| Natural | Centre guide vs Predicted arc | 22 | 15 | 69.0 / 51.0 | .6347 | .6347 | +0.15 |
| Help | No line vs Centre guide | 22 | 19 | 107.0 / 83.0 | .6380 | 1.0000 | +0.13 |
| Help | No line vs Predicted arc | 22 | 14 | 73.0 / 32.0 | .2253 | .6760 | +0.39 |
| Help | Centre guide vs Predicted arc | 22 | 18 | 97.0 / 74.0 | .6471 | 1.0000 | +0.13 |

The score did not differ between the aim lines (Friedman p = .3958, Kendall W = 0.042). Median scores were 6.5 (no line), 5.0 (centre guide) and 6.5 (predicted arc). Board hits and landing distance did not differ either. The spread was large: the centre guide had the widest range of scores (Q1 to Q3 3.0 to 9.8).

Only the `natural` rating differed (Friedman p = .0092, W = 0.213). The no-line setting (median 4.0) felt more natural than the predicted arc (median 3.0; Holm p = .0051, r = +0.92). The difference to the centre guide (median 3.0) did not pass the Holm correction (p = .0646). The aim rating tended in the same direction but was not significant (Friedman p = .1101).

![Figure 4](figures/fig4_points_by_setting.png)

*Figure 4. Points per 5 darts for every setting: the three aim lines and the two release speeds (Study 1) and the aim assist off and on (Study 2). Large dots are means with 95 % bootstrap intervals; small dots are players, and lines join the same player. p: Friedman test (aim line) and exact Wilcoxon test (release speed, aim assist).*

**Order.** By position played (the configuration number, see Section 2.4), scores were a median of 5.5, 6.0 and 7.0 for the first, second and third block (Friedman p = .3724). We see no clear learning effect.

### 3.3 Throw speed (Study 1)

**Table 8.** Study 1: peak speed (ours) vs average speed (the paper). Median (Q1 to Q3); mean (SD). Exact two-sided Wilcoxon test. Positive r means peak speed is higher.

| Outcome | n | Peak speed | Average speed | W+ / W- | p | r |
|---|---|---|---|---|---|---|
| Points per 5 darts | 22 | 5.0 (3.2 to 7.0); 5.45 (3.75) | 7.0 (4.0 to 8.8); 6.23 (3.54) | 81.0 / 129.0 | .3790 | -0.23 |
| Board hits (of 5) | 22 | 4.5 (4.0 to 5.0); 4.18 (1.01) | 5.0 (4.0 to 5.0); 4.27 (1.39) | 47.0 / 58.0 | .7704 | -0.10 |
| Mean distance of hits (cm) | 21 | 23.1 (16.4 to 31.0); 24.63 (10.55) | 21.9 (18.1 to 27.9); 23.39 (9.36) | 137.0 / 94.0 | .4733 | +0.19 |
| Rating: aim | 22 | 3.0 (2.0 to 3.8); 2.77 (1.31) | 3.5 (3.0 to 4.0); 3.50 (1.10) | 26.0 / 94.0 | .0512 | -0.57 |
| Rating: natural | 22 | 3.0 (2.0 to 4.0); 2.91 (1.41) | 4.0 (2.2 to 4.0); 3.50 (1.14) | 32.5 / 87.5 | .1324 | -0.46 |
| Rating: help | 22 | 2.5 (2.0 to 3.8); 2.86 (1.39) | 3.0 (2.0 to 4.0); 3.23 (1.19) | 20.0 / 46.0 | .2998 | -0.39 |

The score did not differ between the two speed settings (p = .3790, r = -0.23; Figure 4, middle). The aim rating was higher with the average speed (median 3.5 vs 3.0), but with p = .0512 this is not significant, and it is one of six tests. Position in the order did not matter either: block 3.1 vs block 3.2, p = .7489.

**Preferences.** For the aim line, 9 of 22 liked no line most, 5 the centre guide and 8 the predicted arc (exact multinomial test against equal shares p = .6401). Among the 17 reliable answers, 4 liked no line least, 6 the centre guide and 7 the predicted arc (p = .7533). For the throw speed, 9 chose the peak speed, 9 the average speed and 4 had no preference (binomial p = 1.0000). There is no clear favourite in either comparison. Figure 5 shows both studies.

![Figure 5](figures/fig5_preferences.png)

*Figure 5. Which setting players preferred. Aim line: liked most (n = 22), exact multinomial test against equal shares. Release speed (n = 22) and aim assist (n = 12): exact binomial test between the two settings, players without a preference excluded.*

### 3.4 Experience

These analyses are exploratory. We ran many correlations without correction, so single small p-values may be chance.

**Table 9.** Study 2 (n = 12): Spearman correlation rho (p-value) between experience and points. Difference is on minus off.

|  | Score, assist off | Score, assist on | Gain with assist |
|---|---|---|---|
| VR experience | +0.27 (.3888) | +0.61 (.0352) | +0.23 (.4746) |
| Darts experience | +0.71 (.0101) | +0.56 (.0605) | -0.39 (.2124) |

Without the assist, players with more darts experience scored more (rho = +0.71, p = .0101). With the assist the link was weaker (rho = +0.56, p = .0605). The gain from the assist was somewhat larger for players with less darts experience (rho = -0.39), but this is not significant (p = .2124). So the pattern "beginners caught up" is present in the direction of the numbers but is not statistically supported. For VR experience, the link with score was positive with the assist on (rho = +0.61, p = .0352) and weaker without it (rho = +0.27, p = .3888). VR and darts experience were not clearly related to each other (rho = +0.40, p = .2011). Figure 6 shows the data.

![Figure 6](figures/fig6_experience_assist.png)

*Figure 6. Study 2: points with the assist off (dark) and on (green) against self-rated darts experience (left) and VR experience (right). Each vertical line joins the two scores of one player; straight lines are least-squares fits for illustration. rho: Spearman correlation (exploratory).*

**Table 10.** Study 1 (n = 22): Spearman correlation rho (p-value) between experience and score, per setting and for the differences between settings.

| Score | VR experience | Darts experience |
|---|---|---|
| Points, no line | -0.11 (.6341) | -0.18 (.4314) |
| Points, centre guide | +0.26 (.2491) | +0.05 (.8294) |
| Points, predicted arc | +0.13 (.5771) | +0.20 (.3611) |
| Points, peak speed | -0.11 (.6319) | -0.18 (.4314) |
| Points, average speed | -0.16 (.4823) | -0.29 (.1896) |
| Centre guide minus no line | +0.35 (.1151) | +0.21 (.3526) |
| Predicted arc minus no line | +0.18 (.4333) | +0.45 (.0335) |
| Peak minus average speed | -0.03 (.9048) | +0.06 (.8051) |

In Study 1 we found 1 of 16 correlations with p below .05 (Predicted arc minus no line with darts experience, rho = +0.45, p = .0335). With 16 uncorrected tests, about one in 20 would be expected by chance, so we do not interpret it. Experience did not predict the score in any single setting.

**Who preferred what.** We split Study 1 at the median VR experience (5.0). "Newcomers" are players at or below the median and "regulars" are above it. Table 11 gives the counts. Newcomers chose the peak speed more often (Fisher exact p = .0152), and this is the only clear link. No line was liked most by 6 of 12 newcomers and 3 of 10 regulars (p = .4149). The claim that regulars liked the guides is only a trend in these counts. With the extreme groups (VR 3 or less vs 7 or more) the pattern is the same and p-values are .1262 (aim line) and .1026 (speed).

**Table 11.** Study 1: preferences by VR experience. Counts of participants.

| Group | n | Most liked: no line | Most liked: centre guide | Most liked: predicted arc | Speed: peak | Speed: average | Speed: none |
|---|---|---|---|---|---|---|---|
| VR at or below median | 12 | 6 | 2 | 4 | 8 | 2 | 2 |
| VR above median | 10 | 3 | 3 | 4 | 1 | 7 | 2 |
| VR 3 or less | 7 | 5 | 0 | 2 | 4 | 2 | 1 |
| VR 7 or more | 9 | 2 | 3 | 4 | 1 | 6 | 2 |

Figure 7 shows the same question with VR experience as a scale instead of two groups. Players who liked no line most had a mean VR experience of 3.8, those who liked the predicted arc 5.6 and those who liked the centre guide 7.6 (Kruskal-Wallis p = .0659). Players who preferred the peak speed had a mean of 3.9 and those who preferred the average speed 6.2 (Mann-Whitney p = .0440). This agrees with the counts in Table 11 and is exploratory.

![Figure 7](figures/fig7_preference_by_vr.png)

*Figure 7. Study 1: self-rated VR experience of the players by the aim line they liked most (left) and the release speed they preferred (right); the number of players is in brackets. Large dots are means with 95 % bootstrap intervals; small dots are players. p: Kruskal-Wallis test (left) and Mann-Whitney test (right), exploratory.*

### 3.5 Questionnaire (Study 1)

**Table 12.** Study 1 final questionnaire, ratings from 1 to 5. Median (Q1 to Q3), mean (SD), counts of ratings 1 / 2 / 3 / 4 / 5, and p against the neutral rating 3 (exact Wilcoxon signed-rank test, Holm-corrected over the six questions). Q7 is not used.

| Question | n | Median (Q1 to Q3) | Mean (SD) | Counts 1 / 2 / 3 / 4 / 5 | p vs 3 (Holm) |
|---|---|---|---|---|---|
| Q1 Liked the room | 22 | 5.0 (4.2 to 5.0) | 4.73 (0.46) | 0 / 0 / 0 / 6 / 16 | .0000 |
| Q2 Bar looked realistic | 22 | 4.0 (4.0 to 5.0) | 4.27 (0.63) | 0 / 0 / 2 / 12 / 8 | .0000 |
| Q3 Immersion | 22 | 4.0 (3.2 to 5.0) | 4.09 (0.81) | 0 / 0 / 6 / 8 / 8 | .0001 |
| Q4 Throwing felt realistic | 22 | 4.0 (3.0 to 4.0) | 3.45 (0.80) | 0 / 3 / 7 / 11 / 1 | .0888 |
| Q5 Close to real darts | 22 | 3.0 (3.0 to 4.0) | 3.18 (0.80) | 0 / 4 / 11 / 6 / 1 | .4316 |
| Q6 Configurations felt different | 22 | 3.0 (3.0 to 4.0) | 3.32 (0.89) | 0 / 4 / 9 / 7 / 2 | .2861 |

![Figure 8](figures/fig8_questionnaire.png)

*Figure 8. Study 1 questionnaire (n = 22): number of participants per rating, the mean rating, and p from an exact Wilcoxon signed-rank test against the neutral rating 3, Holm-corrected over the six questions.*

Table 12 and Figure 8 give the answers. The place was rated high: the room (median 5.0), the look of the bar (median 4.0) and immersion (median 4.0). All three were clearly above the neutral rating (Holm p < .001). The throwing was rated lower and was not clearly different from neutral (Holm p = .0888 for realism, .4316 for closeness to real darts). Realism of throwing had a median of 4.0 and closeness to real darts a median of 3.0. Q6 had a median of 3.0: the configurations felt only moderately different, which fits the comment that they were hard to tell apart. For Q8, 16 participants had played real darts a few times, 6 often and 0 never. Realism and closeness to real darts were not clearly related to darts experience (Q4: rho = -0.04, p = .8748; Q5: rho = -0.04, p = .8473; exploratory).

### 3.6 Participant comments (Study 1)

Free-text answers were coded by reading all four answers of each participant (q9 to q12). A participant counts once per theme. Empty answers (blank or "-"): q9 3, q10 1, q11 4, q12 8 of 22. Table 13 gives the themes, the rule for each and who is in it. Comments about the excluded aim assist are not coded. Some comments could not be assigned: P32: Wrote 'aim assistance sometimes was confusing'. Could mean the line or the excluded assist, so it is not coded. P40: Asked about an 'anti aim assist'. Refers to the excluded part or to the lines, so it is not coded. P30: Mentions 'aim assist' when describing the no-line setting. Only the comment on gravity (T2) is used.

**Table 13.** Coding table for the free-text answers (q9 to q12).

| Code | Theme | Definition | n | Participants |
|---|---|---|---|---|
| T1 | Throw is inconsistent or hard to control | Same movement gives different results, throw hard to control, dart height or speed reacts in an unexpected way, or practice throws felt different from counted throws. Asked for or complained about in any of q9, q11, q12. | 6 | P22, P24, P26, P31, P33, P35 |
| T2 | Physics or gravity not realistic | Comments on gravity, the dart flight or physics (uneven gravity, darts did not follow physics, improve throwing physics). | 3 | P30, P39, P43 |
| T3 | Aim line has problems | The drawn line does not match the real flight, points somewhere else, is jumpy or needs work. Only comments that clearly refer to the line. | 5 | P22, P26, P29, P38, P41 |
| T4 | Aim line helps or is liked | Says the line, the guide or the white arc helped or was liked. | 8 | P26, P28, P35, P36, P37, P38, P42, P43 |
| T5 | Wants practice, calibration or instructions | Asks for more tries before the counted darts, a calibration phase or instructions on how to throw. | 3 | P22, P34, P36 |
| T6 | Settings hard to tell apart or remember | Says the configurations felt alike or were hard to distinguish or remember. | 3 | P31, P38, P40 |
| T7 | Wants real hands or pinch to throw | Asks to see the real hand pose or to throw with a pinch gesture instead of the controller. | 2 | P35, P38 |
| T8 | Liked room, graphics or atmosphere | Positive comment on the bar, the graphics, the atmosphere or immersion. | 6 | P25, P27, P28, P32, P33, P34 |
| T9 | Liked the sounds | Positive comment on the sound effects. | 3 | P22, P25, P26 |
| T10 | Said it was fun or enjoyable | General positive comment such as fun, enjoyable, excellent, interesting, good. | 13 | P22, P26, P29, P30, P31, P34, P35, P37, P38, P39, P40, P41, P43 |
| T11 | Other single requests | P26 more game content (real board, games); P27 music too loud; P37 room too bright; P42 left-handed mode. | 4 | P26, P27, P37, P42 |

The most frequent request concerns the throw itself. 9 participants (P22, P24, P26, P30, P31, P33, P35, P39, P43) commented that the throw is inconsistent or hard to control (T1, n = 6) or that the physics are not realistic (T2, n = 3). 5 participants reported problems with the aim line (T3). One more comment (P32) may also refer to it but is not clear, so it is not coded. 8 participants said the line helped or was liked (T4). Both views exist next to each other. 3 asked for practice, calibration or instructions, 3 said the settings were hard to tell apart, and 2 wanted real hands or a pinch to throw. Positive comments were about the room, graphics or atmosphere (6), the sounds (3) and general fun (13).

## 4 Discussion

### 4.1 Relation to the paper

Boz (2026) proposed the technique but did not test it. In our pilot, our implementation of the assist raised scores and brought the darts closer to the centre. The gain was 3.42 points per 5 darts on average. It came from darts landing nearer the centre, not from more hits on the board. This fits how the technique works. The cutoff of 0.30 m equals the radius of the outer ring, so the assist only changes throws that are predicted to land inside the outer ring, and it moves them towards the centre. Most players (9 of 12) preferred it. This is consistent with the idea of the paper, but it tests our implementation and our configuration, not the original. It does not show that the effect is large for other games, other cutoffs or other players.

Our own additions did not change the score. Neither the predicted arc nor the peak speed scored better than the paper's centre guide or average speed, or than having no line. The no-line setting felt more natural than the predicted arc. Players asked for a better aim line, so the arc needs work.

### 4.2 Is the assist subtle or unnoticed?

The paper claims that the assist goes unnoticed. The `help` rating ("Did the game help you aim better?") was meant to test this. Players rated the help higher with the assist on: the median was 4.0 with the assist and 2.0 without (exact p = .0322, r = +0.73). **This result does not establish that players noticed the correction.** The question asks whether the game helped, not whether the player felt the assist act. Players score more with the assist (Section 3.1), and they may have answered from their own results. Two further points support this reading. The rating did not track how often the assist acted (Spearman rho = +0.11, p = .7309, n = 12). The green centre guide was visible in both blocks, so the rating without the assist is not a clean zero. The data therefore neither confirm nor refute the claim that the assist is unnoticed. A direct test would answer it, for example asking players after each block whether they felt any correction, or asking them to guess which block had the assist.

### 4.3 Limitations

- **Sample size.** Study 2 has 12 players. It is a pilot. Effect sizes are large but their intervals are wide (mean gain interval 1.75 to 5.00 points).
- **Excluded assist part.** The assist comparison of Study 1 used a misconfigured assist and is not in the data. Study 2 replaces it but has fewer players, a different day and no questionnaire. Q7 and the free text about the assist are not used.
- **Outcome.** Only 5 counted darts per configuration. Distance is measured on hits only. Experience is self-rated.
- **Fixed baseline.** In Study 2 the centre guide was on in both blocks. The assist effect without any line was not tested.
- **Multiple tests.** The experience and preference-by-group analyses are exploratory and not corrected. The ratings in Study 1 were tested six times per comparison.
- **Order in Study 1.** The order of the three comparisons was fixed, so position in the session is confounded with the comparison.

## 5 Conclusion

In a pilot with 12 players, our aim assist (our own implementation of the technique, with our own configuration) raised the score from a median of 7.0 to 8.5 points per 5 darts (exact p = .0063) and brought hits 8.35 cm closer to the centre. 9 of 12 players preferred it. The result survives the planned sensitivity checks one at a time. It needs a larger study to be confirmed with all flagged groups removed. Players rated the game as more helpful with the assist, but this may reflect their better scores and does not show that they noticed it. In Study 1 the aim line and the throw speed did not change the score. Players asked most often for a more consistent throw and a better aim line. These are the next things to fix before a larger study of the assist.
