# Dart Throwing in VR with Aim Assistance

A from-scratch replication of R. Boz, *"Dart Throwing in Virtual Reality with Aim Assistance"*
(IEEE VR Abstracts and Workshops 2026), built in **Godot 4.7** for the **Meta Quest 3 / 3S**.

The player picks up a dart, throws it at a board 2.37 m away, and an invisible aim assist
("bullet magnetism") bends near misses at the moment of release so that they land 50 % closer
to the centre. Throws far from the board are left alone, so the help stays unnoticed.

VR & AR course project, December 2026 · Paula, Olena, Oliver, Peyman

The repository contains the game and the user study we ran with it:

| Scene | What it is |
|---|---|
| `scenes/game.tscn` | **The game** (main scene: opens with *Play* in the editor and on the headset). |
| `scenes/user_study.tscn` | **The user study**: the game wrapped in the study procedure, see [User study](#user-study). |
| `scenes/main.tscn` | Development testbed: every setting switchable live, debug HUD, throw logger. The study is built on it. |
| `scenes/arc_test.tscn` | Development scene for the predicted-arc mode. |

---

## Requirements

- **Godot 4.7.2** (standard build, not .NET) — <https://godotengine.org/download/archive/4.7.2-stable/>
- **Meta Quest 3 or 3S** in developer mode (Quest 2 / Pro should also work, but were not tested)
- For building to the headset: Android SDK + JDK 17, configured in Godot
  (*Editor → Editor Settings → Export → Android*), see the
  [Godot guide](https://docs.godotengine.org/en/4.7/tutorials/export/exporting_for_android.html)

No other downloads are needed: the [Godot XR Tools](https://github.com/GodotVR/godot-xr-tools)
addon is included in `addons/`.

## Installation

### Option A — play the build that is already on the headset

1. Put on the Quest and open the **App Library**.
2. In the filter at the top right choose **Unknown Sources**.
3. Start **Dart Throwing in VR with Aim Assistance**.

### Option B — build and deploy from source

1. Clone the repository and open `project.godot` in Godot 4.7.2. The first import takes a minute.
2. *Project → Install Android Build Template…* (the export preset uses the Gradle build).
3. Connect the Quest by USB and accept *Allow USB debugging* in the headset.
4. Press the **Remote Deploy** (Android) button at the top right of the editor.
   The `MetaQuest` export preset is included (`export_presets.cfg`); the app is installed as
   `com.vrcourse.dartsaimassist` and appears under *Unknown Sources*.

To produce an APK instead: *Project → Export… → MetaQuest → Export Project…* and install it with
`adb install -r <file>.apk`. A release export needs a keystore under *Keystore → Release*; for
testing, Godot's debug keystore (`androiddebugkey` / `android`) is enough.

### Option C — try it on a PC without a headset

Press **F5** in the editor. With no headset connected the included XR simulator takes over: hold
**Q** (left) or **E** (right) and move the mouse to move that controller; the controller buttons are
mapped to keys listed in `addons/xr-simulator/XRSimulator.gd`. Game shortcuts: Esc = menu,
F1 = aim assist on/off, F4 = restart score. The simulator is meant for checking the scene, not for
throwing well.

## How to play

A *How to play* panel appears at the start; press **Play** with the laser (point + trigger).

| Input | Action |
|---|---|
| **Trigger** (throwing hand) | Squeeze to take a dart, swing, let go to throw |
| **X** (other hand) | Aim assist on / off |
| **Y** (other hand) | Restart the score (also clears the darts) |
| **Stick** (other hand) | Adjust the grip: up/down tilts the dart, left/right turns its point |
| **Menu button** (other hand) | Open / close the menu |

Menu options:

- **Aim assist** on / off.
- **Show assist** on / off — after an assisted throw, a red dot marks where the throw was going and
  a green dot where the assist sent it (the paper's Fig. 1).
- **Aim line** — *Guide*: green curve to the board centre (paper); *Arc*: our predicted arc
  (rest a finger on the trigger to see where the dart will land, press to lock that spot);
  *Off*.
- **Adjust grip**, **Restart score**, **How to play**.

Scoring: the board has three rings of 0.2 / 0.4 / 0.6 m diameter worth 3 / 2 / 1 points.

---

## Implementation

| | Paper (Boz 2026) | This implementation |
|---|---|---|
| Platform | Unity · Meta Quest 2 | Godot 4.7.2 (Jolt Physics, 50 Hz, physics interpolation) · Meta Quest 3 / 3S |
| Board & physics | Rings 0.2 / 0.4 / 0.6 m, centre 1.73 m high, 2.37 m away; g = 9.81 m/s², no drag | Same values |
| Grab & release | Trigger > 0.95 grabs, < 0.90 releases | Same thresholds; the game releases at 0.85 (lighter, preferred in our tests) |
| Aim assist | Landing deviation reduced by 50 % within a "limited distance" | 50 %, only for throws predicted to land within 0.30 m of the centre; re-aims the dart and keeps its speed |
| Release velocity | Average of the controller's last 5 velocity samples, 0.02 s apart (≈ 0.1 s) | Speed of the dart tip, fastest 40 ms window in the last 0.15 s, direction from the arm swing (see below) |
| Trajectory preview | Shown while aiming; method not described | Three modes: off · guide to the centre · predicted arc |

### Throw pipeline

1. **Tracking** (`scripts/velocity_tracker.gd`): every frame the controller pose is stored with a
   steady per-frame timestamp (0.25 s history). Samples are resampled at exact times, so the result
   does not depend on the headset's refresh rate.
2. **Grab / release** (`scripts/dart_spawner.gd`): trigger above 0.95 takes a dart, falling below
   the release threshold throws it.
3. **Release velocity** (`velocity_tracker.gd`). The paper's estimate is implemented as
   `velocity_method` (A: average of 5 runtime velocities; B: position difference over 0.1 s, the
   default). On top of it, each switchable in `scripts/config.gd`:
   - `use_tip_velocity` — measure the dart tip instead of the hand, so a wrist flick adds speed;
   - `use_peak_velocity` — fastest 40 ms window in the last 0.15 s along the throw, because the hand
     already slows down when the trigger is released;
   - `use_arm_direction` — keep that speed, take the direction from the arm swing 0.15–0.05 s before
     release (the wrist snap tips the controller down at release);
   - `use_frame_clock` — one timestamp per frame (CPU-time jitter of ±2 ms moved hits by ~8 cm).
4. **Prediction** (`scripts/ballistics.gd`): the landing point is computed by stepping exactly like
   the physics engine (`v.y -= g·dt; p += v·dt`, dt = 0.02 s) — the closed-form parabola is off by
   about 3 cm at 50 Hz.
5. **Aim assist** (`scripts/aim_assist_solver.gd`): if the predicted landing point lies at distance
   *d* from the centre and *d* ≤ 0.30 m, the target becomes `centre + 0.5·d`. A Newton solver
   (2–4 iterations, 0.1 mm tolerance) finds the launch direction with the same speed that hits that
   target. The corrected velocity is applied to the dart at release.
6. **Scoring & feedback** (`scripts/target_scorer.gd`, `scripts/hit_feedback.gd`, `scripts/sounds.gd`).

## Project structure

```
scenes/                   game.tscn (main scene), user_study.tscn, main.tscn (testbed), arc_test.tscn
Room.tscn, Materials/     the bar room
prefabs/                  player rig (XR origin, hands), dart, HUD
scripts/                  game logic (see "Throw pipeline"); main.gd, demo_controls.gd and
                          throw_logger.gd belong to the testbed
scripts/study/            user study flow and recording; 3D panel and laser pointer (also used by the game menu)
tests/                    headless tests
docs/                     user study design and questionnaire
tools/                    scripts to copy, combine and anonymise the study data
study_data/               raw study data from the headset (not in git: contains names)
study_results/            anonymised study data (one CSV per study), analysis report and script
art/, audio/, fonts/, Assets/   models, textures, sounds, font, third-party asset packs
addons/                   Godot XR Tools, XR simulator
```

## Tests

Run from the project folder (`godot` = the Godot 4.7.2 executable). Each prints PASS/FAIL per
check and exits with 0 when all pass.

```
godot --headless --xr-mode off --path . -s res://tests/check_game.gd        # game flow and menu
godot --headless --xr-mode off --path . res://tests/test_solver.tscn        # aim assist: 1,000 throws land at 0.5·d
godot --headless --xr-mode off --path . res://tests/check_foundation.tscn   # predictor vs physics engine
godot --headless --xr-mode off --path . -s res://tests/check_aim.gd         # aim line, arc and target lock
godot --headless --xr-mode off --path . -s res://tests/check_sounds.gd      # sounds
godot --headless --xr-mode off --path . -s res://tests/check_user_study.gd  # user study flow and data files
```

---

## User study

The paper is a demo paper without an evaluation. We ran a within-subject user study to find out
whether the assist helps and whether players notice it. `scenes/user_study.tscn` runs the full
procedure on the headset: name → experience with VR and darts (1–10) → grip fitting → three
comparisons (aim assist on/off · trajectory none / guide / predicted arc · throw speed peak /
average). Each configuration gets 3 practice and 5 counted darts followed by 3 rating questions;
each comparison ends with a preference question. The order is counterbalanced by participant number.

- **Design and procedure:** [`docs/user_study_design.md`](docs/user_study_design.md)
- **Questionnaire after the VR part:** [`docs/final_questionnaire.md`](docs/final_questionnaire.md)
- **Results:** [`study_results/ANALYSIS.md`](study_results/ANALYSIS.md) (also as PDF), the full analysis with tables and figures.
- **Data (anonymised):** [`study_results/`](study_results/README.md), one CSV per study with every column described.
- **Code:** `scripts/study/study_controller.gd` (flow, configurations, questions),
  `scripts/study/study_recorder.gd` (answers, throws and session files), `scripts/throw_logger.gd`.

To run it on the headset, make it the main scene (*Project → Project Settings → Application → Run →
Main Scene* = `res://scenes/user_study.tscn`, or right-click the scene → *Set as Main Scene*) and
deploy as described in [Installation](#installation). In the editor, open the scene and press **F6**.
The assist in the study uses the same settings as the game (factor 0.5, cutoff 0.30 m, pulled towards
the board centre).

### Data

The headset writes three files per participant to the app's private storage (`user://study/`).
Debug builds can be copied to the PC with

```
powershell -ExecutionPolicy Bypass -File tools\pull_study_data.ps1
```

which saves them in `study_data/`. These raw files contain participant names: `study_data/` is
excluded from git, and its `.gdignore` keeps Godot from packing the CSV files into a build.
`tools/combine_study_data.py` joins the VR data with the questionnaire export, and
`tools/anonymise_study_data.py` replaces names with participant numbers and writes the shareable
copy to `study_results/`.

### Two studies

In the main study (22 participants) the aim assist was misconfigured: it pulled throws towards the
spot the dart pointed at rather than the board centre, so its aim assist comparison did not test the
paper's technique and is excluded. The aim assist comparison was repeated as a separate study
(12 participants) with the assist pulling towards the board centre, as in the paper and in the current
code. The trajectory and throw speed results come from the main study, where the assist was off.
Details in [`study_results/README.md`](study_results/README.md).

---

## Credits and licences

- **Paper:** R. Boz, "Dart Throwing in Virtual Reality with Aim Assistance," *2026 IEEE Conference on
  Virtual Reality and 3D User Interfaces Abstracts and Workshops (VRW)*, Daegu, Korea, 2026,
  pp. 1441–1442. The paper is not included in this repository.
- **Godot XR Tools** — MIT licence, `addons/godot-xr-tools/LICENSE`.
- **Japanese Izakaya** and **Sushi** low-poly asset packs (free samples) — YumeForge,
  <https://yumeforge.itch.io/>. Licence: free for personal and commercial use; the raw assets may
  not be resold or redistributed on their own (see the `README.txt` in each pack).
- **Montserrat** font — SIL Open Font License 1.1, `fonts/LICENSE.txt`.
- **Sound effects** (dart flight, hits) were recorded by the authors.

The source code written for this project (`scripts/`, `scenes/`, `prefabs/`, `tests/`) is released
under the MIT licence, see [LICENSE](LICENSE). Third-party assets keep their own licences.
