# User study design

Scene: `scenes/user_study.tscn` (built on the testbed scene `scenes/main.tscn`), branch `user_study`.

## 1. Goal

Compare throwing configurations from the participant's point of view: how easy, how realistic, how
much in control, whether they noticed help, and which one they prefer. The most important comparison
is **aim assist on vs off** (the paper's main claim is that the assist is subtle and unnoticeable).

## 2. Flow for one participant

1. **Name.** Typed on a virtual keyboard in VR at the start. It becomes part of the file names.
2. **About you.** Two questions on a 1–10 scale: experience with VR and experience with darts.
3. **Grip fitting.** The participant throws as much as they like with the baseline. Meanwhile, the
   off-hand stick changes how the dart sits in the hand. It starts at the recommended 65° tilt and −60° turn:
   - stick up / down: tilt (5° steps, 5°–85°);
   - stick left / right: turn of the point (5° steps, −80°…80°).

   The panel sits to the side so the board stays free, and only the off-hand laser can press
   "I'm happy with it". The chosen grip is saved and **kept for the rest of the study**.
4. **Comparisons.** Three comparisons, each a group of blocks. One block = one configuration:
   - **3 tries** to get used to it ("Try 1 / 3" over the board). Logged, but not asked about;
   - then, with no pause, **5 darts that count** ("Now 5 that count! Dart 1 / 5"). Darts stay
     available the whole time, so the participant just keeps throwing;
   - then the 3 questions (section 4).

   The tries' darts are cleared as soon as the last one lands (a dart in the hand stays). The 5
   darts are cleared before the questions. A "Ready" card starts each block.
   The **predicted arc** block starts with a **practice** step before the tries: a side panel
   explains the white arc and the trigger-touch lock, and the participant throws freely until they press
   "I'm ready" (off-hand laser). Practice throws are logged with phase `practice`, not counted.
5. **After each comparison:** a preference question (section 5).
6. **End screen.** "Thank you", with the data already saved, and a **Next participant** button
   that starts again from the name (new participant number, new files).

Configurations are only called by a number, **part.config**: 1.1 and 1.2 (part 1), 2.1–2.3 (part 2), 3.1 and 3.2 (part 3), so the participant is never told what changed. The number is on the Ready card, over the board while throwing ("Config 2.3"), in the question titles and on the preference buttons, so participants can refer to it in the final questionnaire. The order is shuffled per participant, so "2.3" is a different setting for different people: the `configuration` and `condition` columns (answers and throws files) and the session file give the mapping.

## 3. Configurations

**Baseline**: what every block uses unless the comparison changes it:

| Setting | Value |
| --- | --- |
| Aim assist | **off** (so it doesn't hide differences in the other comparisons) |
| Trajectory | on: green guide to the centre |
| Release | trigger below **85 %** lets go of the dart |
| Grip | the participant's own, from the grip fitting (dart grip on) |
| Throw speed | peak speed over the last 0.1 s, at the dart tip (wrist gain 2.0), in the direction the arm moves |
| Timing | frame clock (the fix for uneven frame times) |
| Assist strength, when on | factor 0.5, cutoff 0.30 m, speed kept |
| Assist centre, when on | **the board centre**, as in the paper (`Config.assist_to_aim = false`). The throw is pulled towards it if it would land within the cutoff. |

**Comparisons** (one setting changes, the rest stays at the baseline):

| # | Comparison | Configurations | Blocks |
| --- | --- | --- | --- |
| 1 | **Aim assist** (main) | assist on vs off | 2 |
| 2 | Trajectory | none · green guide to the centre · predicted arc (follows the real throw, so it doesn't always point at the centre) | 3 |
| 3 | Throw speed | peak speed vs average speed over the last 0.1 s (the paper's way) | 2 |

A single comparison can be run on its own by setting `only_comparison` on the `StudyController` node
(`"assist"`, `"trajectory"` or `"velocity"`); everything else stays the same.

**As conducted.** In the main study (P22–P44) the aim assist was misconfigured: the assist centre was
left at the spot the dart pointed at instead of the board centre, so comparison 1 did not test the
paper's assist and its data is not used. The aim assist comparison was then run again as a separate
study with `only_comparison = "assist"` and the assist centre set to the board centre (P49–P62), as in
the current code. Data and details: `study_results/README.md`.

Total: 7 blocks × (3 tries + 5 darts) = **56 throws**, plus the grip fitting. About 15–20 min with the questions.

**Order (balanced by participant number):**
- Within each 2-way comparison, odd participants get A first and even participants get B first.
- The 3-way trajectory comparison uses a Latin square (6 orders cycled).
- The order of the three comparisons stays fixed. Aim assist comes first, while the participant is fresh.

Every order used is saved in the file.

## 4. Questions after each block (1–5 scale)

Asked after **every** block, so the questions never hint at which condition was changed. Three
questions, each about something different (the first version had four that felt alike):

| Id | Question | 1 | 5 |
| --- | --- | --- | --- |
| `aim` | How well could you hit where you aimed? | not at all | very well |
| `natural` | How natural did the throw feel, compared to real darts? | not at all | like real darts |
| `help` | Did the game help you aim better? | not at all | a lot |

`help` measures whether the assist is noticeable (the paper's "subtle" claim) and how much the trajectory helps.

**Predicted arc** (trajectory option 3): it shows, in white, where a normal throw would land if
thrown along the dart (6° left and 3° below its axis). The throw speed grows with how far the dart
is pulled back behind the head: 6.5 m/s level with the head, 9.5 m/s at 25 cm behind. The tip a
bit up gives a flat arc to the board. It works with the trigger alone (`Config.arc_mode = "touch"`,
the same as `scenes/arc_test.tscn`): **finger resting on the trigger** (touch sensor, no press) shows
the white arc from the hand; **pressing the trigger** takes the dart and locks the arc's spot, and a
green guide then leads to it, like the centre guide leads to the bull; **letting go** throws, and the
lock ends with that dart. No arc shows while a panel is up. The other configurations work as before
(no lock), and the red/green assist dots are never shown in the study. It ends on whatever it reaches first (board, wall, poster, floor), with a ring there, and it
stays put during the forward swing. It is visible the whole time a dart is
held, so it moves as the participant aims and pulls back. It is a real prediction with gravity, so
it doesn't always point at the centre. The old version used the live hand speed: nearly zero while
aiming, so it pointed at the floor or vanished. That version is still `Config.arc_from_aim = false`.

The overall questions after the study are in `docs/final_questionnaire.md`.

## 5. Preference questions

- **2-way comparisons:** "Which configuration did you prefer?" with Config 1 / Config 2 / No preference.
- **Trajectory:** "Which did you like most?" and "Which did you like least?", picking from the three.

## 6. Data: what is saved and where

On the Quest, in `user://study/`: the app's **private** storage (`/data/data/<package>/files/study/`), so a plain USB file copy can't see it.

| File | Content |
| --- | --- |
| `<name>_<date-time>_session.json` | Participant name and number, start and end time, VR and darts experience, the chosen grip, the order of the blocks and the exact settings of each configuration |
| `<name>_<date-time>_answers.csv` | One row per answer: time, participant, comparison, block, configuration, condition, question id, answer. The experience answers are under comparison `profile`; the chosen grip under `grip_fitting` (`grip_pitch`, `grip_yaw`) |
| `<name>_<date-time>_throws.csv` | The existing throw log (speed, assist, predicted and actual hit, distance, points), with participant, comparison, block, configuration, condition, **phase** (`fitting` / `practice` / `tries` / `test`), dart number, counted, and the grip in front. Also the predicted arc: whether it was on screen (`arc_shown`: white / locked / hidden), where it ended before the swing (`arc_x/y/z`), the locked spot, the pull-back and the speed it assumed, and how far the dart landed from it (`arc_gap_mm`, `arc_gap_right_mm`, `arc_gap_up_mm`): the average right / up gap says how much to turn the arc (`ARC_LEFT_DEG`, `ARC_LIFT_DEG`) |

How the data is kept safe:
- **It is never lost:** every row is written and flushed the moment it happens, so a crash or a removed
  headset loses at most the current throw. Files are never overwritten, because the date-time is in the name.
- **Getting it off the headset:** connect the Quest by USB and run
  `powershell -ExecutionPolicy Bypass -File tools\pull_study_data.ps1`. It copies every study file
  (and the throw logs) into `study_data/` in the project. This works for debug builds, which is what
  the editor deploys. `study_data/` is excluded from git and should be backed up after each session.
- **Personal data:** participant names only appear in the raw files, which stay private
  (`study_data/` is excluded from git). Shared data uses participant numbers instead
  (`tools/anonymise_study_data.py`).

## 7. Study mode: what changes in the scene

- **Hidden:** the debug text, the Fig. 1 overlay, and on the scoreboard the "ASSIST ON/OFF" badge and the
  wrist-gain text. The score, throws and last hit stay visible.
- **Buttons:**
  - All demo buttons and PC keys that change settings are disabled.
  - Recentering (long-press the Meta button) still works. The headset handles it, and the position lock
    recalibrates.
  - Both hands get a laser pointer, used only while a panel is open. During grip fitting, only the off hand's.
  - During grip fitting, the off-hand stick changes the grip. Nowhere else does a button change a setting.
- **No darts while a panel is open,** so answering with the trigger never spawns one.
- **Accidental drops** (release slower than 1 m/s) don't count toward the 3 tries or the 5 darts. They are logged with counted = false.
- **After the 5th dart lands,** the questions appear. After the last answer, the darts are cleared and the next configuration is set.
- **Hidden experimenter keys** (PC only, for testing in the simulator): skip a block, restart.

## 8. How it is built and how to run it

| Piece | File |
| --- | --- |
| Study flow, block order, configurations, questions | `scripts/study/study_controller.gd` (edit `BASELINE`, `GRIP_START`, `TRIES`, `COMPARISONS`, `PROFILE`, `QUESTIONS` there) |
| Panel with big buttons (questions, messages, name keyboard) | `scripts/study/study_panel.gd`: plain 3D meshes and Label3D, no 2D viewport |
| Laser from both controllers, trigger = click | `scripts/study/study_pointer.gd` |
| The three files | `scripts/study/study_recorder.gd` (+ `ThrowLogger` with the study columns in front) |
| Scene | `scenes/user_study.tscn`: the main scene without the demo buttons and the debug text, plus the panel, pointer, "Try 2 / 3" / "Dart 3 / 5" label and controller |

Small switches added for the study (they do nothing in the normal game):
- `Config.show_trajectory`: the "no trajectory" option.
- `Config.study_mode`: the scoreboard hides the assist badge.
- `DartSpawner.enabled`: no darts while a panel is open. After "Ready", darts come back only once the trigger is let go.
- `ThrowLogger.autostart` / `open_file()` / `context`: the study chooses the file and adds its columns.

**Run it:**
- **Headset:** open `scenes/user_study.tscn` in the editor and run it with F6 (Run Current Scene).
  Alternatively, make it the main scene for a study build.
- **Simulator:** the same steps. Hold Q/E for a hand, move the mouse to point, left click = trigger.
  F12 skips the current block (testing only).

**Automatic test:**
```
godot --headless --xr-mode off --path . -s res://tests/check_user_study.gd
```
It runs a whole study (name, experience questions with one answer given by the laser, grip fitting
with the stick, 7 blocks of tries and counted darts with drops, every question) and checks the three files. Then it deletes its files.

The participant number counts up in `user://study/next_participant.txt` on each device. Delete that file
to start again from participant 1.
