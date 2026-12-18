# scripts/config.gd  (Autoload "Config")
# Every number in the project lives here, once. Paper values are marked "paper",
# our own choices are marked "ASSUMPTION" (not specified in the paper).
extends Node

# --- Arena geometry (paper Fig. 3) -------------------------------------------
const THROW_LINE_Z := 0.0               # toe line on the floor
const BOARD_DISTANCE := 2.37            # board face to toe line, m (paper)
const BOARD_CENTER_Y := 1.73            # m above real floor (paper)
const BOARD_SIZE := Vector3(1.0, 1.0, 0.05)  # backing board, m (ASSUMPTION)
const ZONE_RADII := [0.10, 0.20, 0.30]  # inner, middle, outer (paper diameters 0.2/0.4/0.6)
const ZONE_POINTS := [3, 2, 1]          # ASSUMPTION, not in paper

# --- Input (paper) -----------------------------------------------------------
const GRASP_THRESHOLD := 0.95
var release_threshold := 0.90          # paper 0.90, can be lowered to 0.75 (other hand trigger / F10)
const RELEASE_OPTIONS := [0.90, 0.85, 0.80, 0.75]
const TRIGGER_ACTION := &"trigger"      # OpenXR action map float action

# --- Velocity estimate (paper) -----------------------------------------------
const SAMPLE_DT := 0.02                 # s
const N_SAMPLES := 5                    # velocity vectors averaged
const HISTORY_SECONDS := 0.25           # pose history kept by VelocityTracker
enum VelocityMethod { RUNTIME_AVERAGE, POSITION_DIFFERENCE }  # method A / B
var velocity_method := VelocityMethod.POSITION_DIFFERENCE  # B, chosen on the Quest (A is only logged)
# Our changes to the velocity. Each one is a switch, set it back to revert.
# tip velocity: the dart tip moves faster than the hand when the wrist flicks,
# so small throws get enough speed. false = hand velocity only
var use_tip_velocity := true
const TIP_OFFSET := Vector3(0, 0, -0.12)  # m, dart tip in front of the controller (controller space)
var wrist_gain := 2.0                   # only used with use_tip_velocity; 1.5-2.0 felt best on the Quest with the 55-65 deg grip (was 2.5)
# dart grip: pinch pose on the glove, dart between thumb and index finger and tilted
# down a bit. false = old (fist, dart straight along the controller ray)
var use_dart_grip := true
const GRIP_POINT := Vector3(-0.062, 0.03, -0.047)  # m, between thumb and index tip (right hand)
const GRIP_TO_TIP := 0.045              # m, from the fingers to the dart tip
var hold_pitch := 60.0                  # deg, dart tilted down from the controller ray (5-85); 55-65 felt best on the Quest
var hold_yaw := 0.0                     # deg, dart point turned right (+) or left (-) around the fingers (-90..90, was -50..50)
const TURN_LIMIT := 90.0                # deg, how far the dart can be turned left / right
# frame clock: one time per frame instead of CPU time mid-frame (+-2 ms moved hits by 8 cm). false = old
var use_frame_clock := true
# peak velocity: fastest short window towards the board instead of the paper's 0.1 s average,
# which was too slow for arm throws. false = paper
var use_peak_velocity := true
const PEAK_WINDOW := 0.15               # s, how far back from the release to look
const PEAK_DT := 0.04                   # s, length of each short window
# arm direction: keep the speed, but take the direction from the arm swing before the
# wrist snap. The snap at release swings the controller down. false = direction of the speed
var use_arm_direction := true
const ARM_FROM := 0.15                  # s before the release
const ARM_TO := 0.05                    # s before the release

# --- Aim assist --------------------------------------------------------------
var assist_factor := 0.5                # paper
var assist_cutoff_radius := 0.30        # ASSUMPTION (paper: "limited distance")
const CUTOFF_OPTIONS := [0.20, 0.30, 0.40]  # debug cycle
var keep_speed := true                  # true = rotate direction only
var assist_enabled := true
const SOLVER_ITERATIONS := 20          # max; Newton usually converges in 2-4
const SOLVER_TOLERANCE := 0.0001        # m, well below the 2 mm accuracy checked in tests/test_solver.gd

# --- Ballistics --------------------------------------------------------------
const PREDICT_MAX_TIME := 3.0           # s, give up after this
const FLOOR_Y := 0.0                    # real floor (Local Floor reference space)

# --- Logging -----------------------------------------------------------------
const LOG_DIR := "user://logs"

# --- Dart (ASSUMPTION) -------------------------------------------------------
const DART_MASS := 0.025                # kg; no effect, velocity is set directly
const DART_LENGTH := 0.15               # m, origin at the tip, pointing -Z
const MAX_DARTS := 30
const KILL_Y := -1.0
const KILL_Z := -4.0

# --- Player ------------------------------------------------------------------
var dominant_hand := "right"
const LEAN_ALLOWANCE := 0.30            # m, position lock
const CALIBRATION_DELAY := 0.5          # s of stable head tracking before calibrating (ASSUMPTION)
const TARGET_REFRESH_RATE := 90.0       # Hz

# --- Feedback (ASSUMPTION) ---------------------------------------------------
const TRAIL_FADE_TIME := 0.4            # s
const POPUP_TIME := 1.2                 # s
const MARKER_OFFSET := 0.005            # m in front of the board
const POPUP_RISE := 0.15                # m
var show_hud := true                    # off to hide the score
var show_fig1_overlay := false          # debug
# aim guide like the paper's demo video: green curve from the dart tip to the board
# centre, leaving the dart the way it points. false = our predicted arc + ring
var use_centre_guide := true
var sound_on := true                    # dart sounds (scripts/sounds.gd)
var music_on := true                    # background music
var show_trajectory := true             # false = no aim line at all (user study)
# predicted arc (when the centre guide is off): true = where a normal throw (aim_speed: harder
# the further the dart is pulled back) along the dart would land (board, wall, poster, anything solid), shown the whole time a dart is
# held and kept still during the forward swing; false = from the live hand velocity (old: only
# while swinging, often pointed at the floor)
var arc_from_aim := true
const NORMAL_THROW_SPEED := 8.0         # m/s, median of real throws on the Quest (2026-12-09)
# arc power from the pull-back: how far the dart is behind the head (along the view, flat)
const ARC_SPEED_MIN := 6.5              # m/s, dart level with the head or in front of it
const ARC_SPEED_MAX := 9.5              # m/s, dart ARC_PULL_FULL or more behind the head
const ARC_PULL_FULL := 0.25             # m
const ARC_LIFT_DEG := -3.0              # deg, arc this much above (+) / below (-) the dart's own axis
const ARC_LEFT_DEG := 6.0               # deg, arc this much left (+) / right (-) of the dart's axis
# aim assist centre: true = the point the arc was aimed at (any surface) when the swing started;
# false = always the board centre (paper)
var assist_to_aim := true
# how the white arc and the GRIP lock work:
#   "hold"       white arc whenever a dart is held; hold GRIP to lock its spot (green guide
#                to it, assist towards it), let go of GRIP to aim again (main scene, study)
#   "grip_first" nothing shown; hold GRIP: white arc from the hand (no dart yet); pull the
#                trigger: grab the dart and lock the spot (green guide), released with the
#                throw
#   "touch"      like grip_first, but with the trigger alone: finger resting on the trigger
#                (capacitive touch, no press) shows the white arc; pressing it fully grabs the
#                dart and locks the spot (green guide); letting go throws (scenes/arc_test.tscn)
var arc_mode := "hold"


## Modes where the white arc shows before a dart is taken and the lock happens at the grab.
func arc_before_dart() -> bool:
	return arc_mode == "grip_first" or arc_mode == "touch"
var target_lock_enabled := true         # GRIP can lock a spot at all (the study turns it on per block)


## Direction of the "normal throw" for a held dart: along the dart (its -Z, tail to tip),
## turned by ARC_LIFT_DEG (up) and ARC_LEFT_DEG (left).
func aim_direction(dart_basis: Basis) -> Vector3:
	var dir := -dart_basis.z.normalized()
	var side := dir.cross(Vector3.UP)
	if ARC_LIFT_DEG != 0.0 and side.length() > 0.01:
		dir = dir.rotated(side.normalized(), deg_to_rad(ARC_LIFT_DEG))
	if ARC_LEFT_DEG != 0.0:
		dir = dir.rotated(Vector3.UP, deg_to_rad(ARC_LEFT_DEG))
	return dir


## Speed of the "normal throw": stronger the further the dart is pulled back behind the head.
## pull = metres behind the head along the (flat) view direction.
func aim_speed(pull: float) -> float:
	return lerpf(ARC_SPEED_MIN, ARC_SPEED_MAX, clampf(pull / ARC_PULL_FULL, 0.0, 1.0))
var study_mode := false                 # user study: hide anything that tells the condition

# --- Physics layers (match [layer_names] in project.godot) -------------------
const LAYER_WORLD := 1 << 0
const LAYER_BOARD := 1 << 1
const LAYER_DART := 1 << 2

# --- Target ------------------------------------------------------------------
# origin = board centre on the board face; basis.z = face normal, pointing at the player.
var target_xform := Transform3D(Basis(), Vector3(0, BOARD_CENTER_Y, THROW_LINE_Z - BOARD_DISTANCE))


func gravity() -> float:
	return ProjectSettings.get_setting("physics/3d/default_gravity")


func physics_dt() -> float:
	return 1.0 / Engine.physics_ticks_per_second


func board_center() -> Vector3:
	return target_xform.origin


func board_normal() -> Vector3:
	return target_xform.basis.z


# right B button cycles 1.0 -> 1.5 -> ... -> 3.0 -> 1.0
func next_wrist_gain() -> void:
	wrist_gain += 0.5
	if wrist_gain > 3.0:
		wrist_gain = 1.0
	print("wrist gain = ", wrist_gain)


# other hand stick left / right, or , and . on the PC: turn the dart point 5 deg
func turn_dart(direction: int) -> void:
	hold_yaw = clampf(hold_yaw + direction * 5.0, -TURN_LIMIT, TURN_LIMIT)
	print("dart turn = ", hold_yaw)


# other hand stick up / down, or ] and [ on the PC: dart point up / down 5 deg
func tilt_dart(direction: int) -> void:
	hold_pitch = clampf(hold_pitch - direction * 5.0, -30.0, 90.0)
	print("hold pitch = ", hold_pitch)


func next_release_threshold() -> void:
	var i := RELEASE_OPTIONS.find(release_threshold)
	release_threshold = RELEASE_OPTIONS[(i + 1) % RELEASE_OPTIONS.size()]
	print("release threshold = ", release_threshold)


func next_hold_pitch() -> void:
	hold_pitch += 10.0
	if hold_pitch > 85.0:
		hold_pitch = 5.0
	print("hold pitch = ", hold_pitch)
