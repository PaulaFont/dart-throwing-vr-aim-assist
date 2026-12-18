# User study data (anonymised)

**Analysis report: [`ANALYSIS.md`](ANALYSIS.md)** (also as [`ANALYSIS.pdf`](ANALYSIS.pdf)), with tables and
figures. It is generated from the two data files by [`analyse_study.py`](analyse_study.py), which also
writes every reported value to `stats.json` and the figures to `figures/`:

```
python study_results/analyse_study.py
```

(Python 3 with `numpy`, `scipy` and `matplotlib`.)

## Data files

Two files, one per study. Each row is one participant. Participants are identified only by a
number (`P<n>`). Names typed in VR or in the questionnaire were removed, and names inside free-text
answers were replaced by `[name]`. Free-text comments about a person rather than about the game were
removed (`[removed: …]`).

| File | Study | Participants | Comparisons |
|---|---|---|---|
| [`user_study.csv`](user_study.csv) | Main study, 2026-12-13 to 2026-12-15 | 22 (P22–P44; P23 saved no data) | trajectory, throw speed |
| [`assist_study.csv`](assist_study.csv) | Aim assist study, 2026-12-16 | 12 (P49–P62) | aim assist on / off |

## Why the aim assist was tested separately

The main study was designed with three comparisons: aim assist, trajectory and throw speed
(`docs/user_study_design.md`). During the main study the aim assist was **not configured as in the
paper**: `Config.assist_to_aim` was left at its default, so the assist pulled throws towards the
spot the dart was pointing at when the swing started instead of towards the board centre. In practice
it rarely acted. The aim assist part of the main study (configurations 1.1 / 1.2) therefore does not
test the paper's technique, and **its data is excluded**: the columns of that comparison, its
preference question and the questionnaire question about the assist (q7) were removed from
`user_study.csv`.

The aim assist comparison was then run again as a separate study with the corrected setting (assist
towards the board centre, factor 0.5, cutoff 0.30 m, exactly as in the game and as now set in
`scenes/user_study.tscn`). It is the same procedure as the main study, restricted to the aim assist
comparison (`StudyController.only_comparison = "assist"`): name, experience, grip fitting, then two
configurations (assist on / off) in counterbalanced order, each with 3 practice and 5 counted darts and
the same 3 questions, followed by the preference question. This is `assist_study.csv`.

The trajectory and throw speed comparisons of the main study are not affected: the assist was off in
all of their blocks.

## Shared conventions

- **Configuration numbers.** Participants only saw numbers (e.g. "Config 2.3"), never what changed. The
  order was shuffled per participant, so the same number means different settings for different people.
  `config_<n>` and `<setting>_config` give the mapping for each participant.
  The second digit is also the position in which the configuration was played: 2.1 was the first
  block of part 2, 2.2 the second, and so on (`scripts/study/study_controller.gd`).
- **Ratings** after each configuration, 1–5:
  `aim` = "How well could you hit where you aimed?" (not at all – very well),
  `natural` = "How natural did the throw feel, compared to real darts?" (not at all – like real darts),
  `help` = "Did the game help you aim better?" (not at all – a lot).
- **Counted darts.** Each configuration has 3 practice throws (not included here) followed by 5 counted
  darts. Accidental drops (release slower than 1 m/s) are not counted.
- **Distances** are in the board plane, from the board centre. Points: 3 / 2 / 1 for the rings of
  0.2 / 0.4 / 0.6 m diameter, 0 outside.
- **Experience** questions (1–10) were asked in VR before the grip fitting.
- **Times** are the headset's clock.

## `user_study.csv`

Settings compared: trajectory `no_trajectory` · `centre_guide` (green guide to the centre, paper) ·
`predicted_arc` (our predicted arc); throw speed `peak_velocity` (ours) · `average_velocity` (paper).

| Column | Meaning |
|---|---|
| `participant` | Participant number |
| `started` | Start of the VR session |
| `completed` | The participant finished all blocks |
| `vr_experience`, `darts_experience` | Self-rated experience with VR and with darts, 1 (none) – 10 (a lot) |
| `grip_tilt`, `grip_turn` | Dart grip chosen in the grip fitting and kept for the whole study, degrees (tilt down from the controller ray; turn of the point, + = right) |
| `config_2.1` … `config_3.2` | Setting shown under each configuration number for this participant |
| `<setting>_config` | Configuration number the setting had for this participant |
| `<setting>_aim`, `<setting>_natural`, `<setting>_help` | Ratings after that configuration, 1–5 |
| `<setting>_darts` | Number of counted darts (5) |
| `<setting>_board_hits` | Counted darts that hit the board |
| `<setting>_mean_dist_cm` | Mean distance of the board hits from the centre, cm (empty if none hit) |
| `<setting>_points` | Points of the 5 counted darts |
| `trajectory_like_most`, `trajectory_like_least` | Trajectory setting liked most / least (asked in VR after part 2) |
| `trajectory_like_most_config`, `trajectory_like_least_config` | The configuration number pressed |
| `trajectory_like_least_unreliable` | `True` when the "least" answer came within 1 s of the "most" answer on the same button, i.e. one trigger pull answered both questions; the "least" answer should not be used for these participants |
| `velocity_prefer`, `velocity_prefer_config` | Preferred throw speed setting (or `no preference`) and the number pressed |
| `form_filled`, `form_time` | Questionnaire after the VR part filled in, and when |
| `q1_room_liked` | "How much did you like the room (the bar)?" 1–5 |
| `q2_bar_realistic` | "How realistic did the bar look?" 1–5 |
| `q3_immersion` | "How much did you feel you were really there (immersion)?" 1–5 |
| `q4_throwing_realistic` | "Overall, how realistic did throwing darts feel?" 1–5 |
| `q5_close_to_real_darts` | "How close was it to throwing real darts?" 1–5 |
| `q6_configs_different` | "How different did the configurations feel from each other?" 1–5 |
| `q8_played_real_darts` | "Have you played real darts before?" Never / A few times / Often |
| `q9_best_config_text` | "Which configuration did you like best, and why?" (free text) |
| `q10_liked` | "What did you like about the overall experience or the dart game?" (free text) |
| `q11_disliked` | "What didn't you like?" (free text) |
| `q12_change_or_add` | "What would you change or add?" (free text) |
| `best_config_refs` | Configuration numbers written in `q9`, translated with that participant's own order (e.g. `2.2=no_trajectory`) |

Free-text answers are the participants' own words. Some of them mention configurations 1.1 / 1.2 or
"the aim assist"; these refer to the excluded aim assist part and should not be interpreted.

## `assist_study.csv`

Settings compared: `assist_on`, `assist_off`.

| Column | Meaning |
|---|---|
| `participant`, `started` | Participant number, start of the VR session |
| `researcher` | `True` for a session played by a member of the research team (P49) |
| `also_in_main` | Participant number of the same person in the main study, if they took part in it |
| `throw_code` | `60deg_change`: P49–P51 played a build in which the arm-direction correction of the release velocity was limited to 60°, a change that was removed afterwards; `not_logged`: the build was not recorded (most likely without the limit) |
| `vr_experience`, `darts_experience` | Self-rated experience, 1–10 |
| `grip_tilt`, `grip_turn` | Chosen dart grip, degrees |
| `assist_first` | `True` if the assist-on configuration came first |
| `assist_on_config`, `assist_off_config` | Configuration number (1.1 / 1.2) of each setting for this participant |
| `<setting>_aim`, `<setting>_natural`, `<setting>_help` | Ratings after that configuration, 1–5 |
| `<setting>_darts` | Number of counted darts (5) |
| `<setting>_board_hits` | Counted darts that hit the board |
| `<setting>_assisted` | Counted darts the aim assist corrected (always 0 with the assist off) |
| `<setting>_mean_dist_cm` | Mean distance of the board hits from the centre, cm |
| `<setting>_points` | Points of the 5 counted darts |
| `prefer`, `prefer_config` | Preferred setting (or `no preference`) and the number pressed |
| `forward_throws` | All throws of the session (practice included) faster than 3 m/s and towards the board's side of the room |
| `stray_throws` | Of those, throws leaving more than 35° to the side or up/down from the direction of the board |

No questionnaire was filled in after this study.

## Not included

The raw files recorded by the headset (every answer and every throw) contain participant names and
are kept private (`study_data/`, excluded from git). `user_study.csv` was derived from them with
`tools/combine_study_data.py` and `tools/anonymise_study_data.py`, `assist_study.csv` with an
equivalent script for the assist study.
