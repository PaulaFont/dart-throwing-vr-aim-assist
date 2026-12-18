# scripts/dart_spawner.gd  (Paula, dart grip by Olena)
# Child of the PlayerRig. The ONLY place darts are grabbed and thrown. Reads the
# dominant trigger every render frame, spawns a dart in the hand on grasp and
# throws it on release. Scoring is in target_scorer.gd.
#
#   trigger polled in _process, time stamped with tracker.now_usec()
#   dart grip: with Config.use_dart_grip the GripAnchor sits between thumb
#            and index finger (Config.GRIP_POINT, mirrored for the left hand), the
#            dart tilted down by Config.hold_pitch, and the XR Tools glove holds the
#            "Pinch Tight" pose. Without it the tip sits at Config.TIP_OFFSET.
#            Values are tuned in the controller's AIM pose (see player_rig.gd).
#   trigger > GRASP_THRESHOLD and no dart held -> spawn frozen dart under
#            the dominant GripAnchor, emit Events.dart_grasped. Freeze mode is STATIC,
#            not KINEMATIC: with Jolt a kinematic dart trails a moving
#            hand by up to ~20 cm (physics writes its old pose back each tick);
#            a static one follows the anchor exactly.
#   holding and trigger < Config.release_threshold -> t_release, release sequence
#   release sequence, strictly in this order (direct calls, no signals):
#           1) v_raw = tracker.get_release_velocity(t_release)
#           2) r = AimAssist.solve(p0, v_raw)
#           3) reparent the dart to the world, keeping its global transform
#           4) freeze = false          (must come before 5, see _release)
#           5) linear_velocity = r.v
#           6) emit Events.dart_released(...)
#   follows Config.dominant_hand (switches hands when no dart is held)
#   optional CSV log of raw trigger values for the hardware check
class_name DartSpawner
extends Node

## Dart prefab (Oliver).
@export var dart_scene: PackedScene = preload("res://prefabs/dart_projectile.tscn")
## The rig (player_rig.gd). Defaults to the parent.
@export var rig: XROrigin3D
## Velocity tracker (Olena). Defaults to the rig's "VelocityTracker" child.
@export var tracker: VelocityTracker
## write raw trigger values to user://logs/trigger_<date>.csv.
@export var log_trigger := false

## Name of the Marker3D under each controller that holds the dart.
const ANCHOR_NAME := "GripAnchor"
## Releases slower than this are flagged as possible accidental drops (ASSUMPTION).
const DROP_SPEED := 1.0  # m/s
## The aim stops following the dart once the hand moves towards it faster than this
## (the forward swing has started), so the assist and the arc keep what was aimed at.
const AIM_LOCK_SPEED := 0.8  # m/s

var held: Dart = null
## false = no new darts (user study panels). A held dart can still be thrown.
var enabled := true
## AimAssist.solve() result of the last throw (reason, deviation, ...), for debug text.
var last_solve := {}
var controller: XRController3D = null
var anchor: Marker3D = null
## While a dart is held: Ballistics.aim_path() of a normal throw along the dart
## (Config.aim_direction), kept still during the forward swing. TrajectoryPreview draws it,
## AimAssist uses its end point as the centre. Empty when no dart is held.
var aim := {}
## A spot locked as the assist centre (instead of the board centre); the preview shows the
## green guide to it. How it is set depends on Config.arc_mode ("hold": hold GRIP while
## aiming; "grip_first" / "touch": take the dart while the white arc shows).
## {hit, point, normal, locked}. Only when Config.target_lock_enabled.
var locked_target := {}
## The predicted arc at the last release (for the throw log, to tune the arc from real
## throws): {shown: "locked" (green guide) / "white" / "hidden", hit, point, normal, pull, speed}.
## The point is the arc's end from before the swing (the aim stays put during the swing).
var last_aim := {}
## The "show the white arc" input is on right now (and locking allowed): GRIP held, or in
## "touch" mode the finger resting on the trigger.
var grip_held := false
var _aim_dir := Vector3.ZERO
var _prev_tip := Vector3.ZERO

## Last trigger reading and when it was taken.
var trigger_value := 0.0
var trigger_time_usec := 0

# statistics for this session.
var grasp_count := 0
var release_count := 0
var possible_drops := 0
var max_trigger := 0.0

var _log: FileAccess = null
var _last_logged := -1.0


func _ready() -> void:
	if rig == null:
		rig = get_parent() as XROrigin3D
	assert(rig != null and rig.has_method("get_dominant_controller"), "DartSpawner needs the PlayerRig")
	if tracker == null:
		tracker = rig.get_node_or_null("VelocityTracker") as VelocityTracker
	assert(tracker != null, "DartSpawner needs a VelocityTracker")
	_select_hand()
	if log_trigger:
		_open_log()


func _process(_delta: float) -> void:
	if held == null and controller != rig.get_dominant_controller():
		_select_hand()  # Config.dominant_hand changed

	# every render frame, so the release is never a physics tick late.
	trigger_value = controller.get_float(Config.TRIGGER_ACTION)
	# Same clock as the tracker's pose history (frame clock when Config.use_frame_clock),
	# so get_release_velocity() looks up the right samples.
	trigger_time_usec = tracker.now_usec()
	max_trigger = maxf(max_trigger, trigger_value)
	_update_anchor()  # live, so the tilt key (F9 / other-hand grip) works while holding

	_update_target_lock()

	if held == null:
		if enabled and trigger_value > Config.GRASP_THRESHOLD:
			_grasp()
		elif enabled and Config.arc_before_dart() and grip_held:
			_update_aim(_delta)   # aiming before taking a dart: the arc starts at the hand
		elif not aim.is_empty():
			aim = {}
			_aim_dir = Vector3.ZERO
	elif trigger_value < Config.release_threshold:
		_release(trigger_time_usec)
	else:
		_update_aim(_delta)

	if _log:
		_log_trigger()


## attach spawner and tracker to the dominant controller.
func _select_hand() -> void:
	var switched := controller != null
	controller = rig.get_dominant_controller()
	anchor = controller.get_node_or_null(ANCHOR_NAME) as Marker3D
	assert(anchor != null, "%s has no %s" % [controller.name, ANCHOR_NAME])
	_update_anchor()
	tracker.controller = controller
	if switched:
		tracker.clear_history()  # don't mix the old hand's poses into the new hand's throw


## where the dart tip sits in the hand, in controller space.
func grip_transform() -> Transform3D:
	if not Config.use_dart_grip:
		return Transform3D(Basis(), Config.TIP_OFFSET)
	var point := Config.GRIP_POINT
	if controller.tracker == &"left_hand":
		point.x = -point.x
	var b := Basis(Vector3.UP, -deg_to_rad(Config.hold_yaw)) * Basis(Vector3.RIGHT, -deg_to_rad(Config.hold_pitch))
	return Transform3D(b, point + b * Vector3(0, 0, -Config.GRIP_TO_TIP))


func _update_anchor() -> void:
	anchor.transform = grip_transform()


## The glove holds the pinch pose while a dart is in the hand.
func _set_pinch(on: bool) -> void:
	var glove := XRToolsHand.find_instance(controller)
	if glove == null:
		return
	glove.remove_pose_override(self)
	if not on or not Config.use_dart_grip:
		return
	var side := "left" if controller.tracker == &"left_hand" else "right"
	var pose := XRToolsHandPoseSettings.new()
	pose.open_pose = load("res://addons/godot-xr-tools/hands/animations/%s/Pinch Tight.res" % side)
	pose.closed_pose = pose.open_pose
	glove.add_pose_override(self, 20, pose)


## Grab: spawn a frozen dart in the hand.
func _grasp() -> void:
	var dart: Dart = dart_scene.instantiate()
	dart.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC  # see header: KINEMATIC lags the hand
	dart.freeze = true
	anchor.add_child(dart)
	dart.transform = Transform3D.IDENTITY  # tip on the anchor, pointing along its -Z
	held = dart
	# grip_first / touch: taking the dart while the white arc shows locks its spot
	if Config.arc_before_dart() and grip_held and aim.get("hit", false):
		locked_target = {"hit": true, "point": aim.point, "normal": aim.normal, "locked": true}
	aim = {}
	_aim_dir = Vector3.ZERO
	_prev_tip = dart.global_position
	_set_pinch(true)
	grasp_count += 1
	_log_event("grasp")
	Events.dart_grasped.emit(dart)


## Follows where the dart points (smoothed) while the hand is still or pulling back;
## once the hand moves towards the aim faster than AIM_LOCK_SPEED it stays put.
func _update_aim(delta: float) -> void:
	var src: Node3D = held if held != null else anchor   # no dart yet: where its tip will be
	var tip := src.global_position
	var vel := (tip - _prev_tip) / maxf(delta, 0.0001)
	_prev_tip = tip
	var forward := Vector3(_aim_dir.x, 0, _aim_dir.z).normalized()
	if not aim.is_empty() and vel.dot(forward) > AIM_LOCK_SPEED:
		return   # swinging: keep the aim from before the swing
	var dir := Config.aim_direction(src.global_basis)
	if _aim_dir == Vector3.ZERO:
		_aim_dir = dir
	else:
		_aim_dir = _aim_dir.slerp(dir, 1 - exp(-15.0 * delta)).normalized()
	var exclude: Array[RID] = []
	if held != null:
		exclude.append(held.get_rid())
	aim = Ballistics.aim_path(src.get_world_3d(), tip, _aim_dir * Config.aim_speed(pull_back()), exclude)


## How far the held dart is behind the head (m), along the flat view direction.
func pull_back() -> float:
	var head := rig.get_node_or_null("XRCamera3D") as Node3D
	var src: Node3D = held if held != null else anchor
	if head == null or src == null:
		return 0.0
	var forward := -head.global_basis.z
	forward.y = 0
	if forward.length() < 0.01:
		return 0.0
	return (head.global_position - src.global_position).dot(forward.normalized())


## "hold" mode: GRIP down locks the white arc's end point (needs a dart in the hand and an
## aim), GRIP up clears it. "grip_first" / "touch" lock in _grasp() instead.
func _update_target_lock() -> void:
	if Config.arc_mode == "touch":
		# finger on the trigger (touch sensor), or already pressing it a little
		grip_held = Config.target_lock_enabled and (controller.is_button_pressed(&"trigger_touch")
				or trigger_value > 0.05 or Input.is_key_pressed(KEY_G))
	else:
		grip_held = Config.target_lock_enabled and (controller.get_float(&"grip") > 0.6
				or controller.is_button_pressed(&"grip_click") or Input.is_key_pressed(KEY_G))
	if Config.arc_before_dart():
		return
	var grip := grip_held
	if not grip:
		if not locked_target.is_empty():
			locked_target = {}
		return
	if locked_target.is_empty() and held != null and aim.get("hit", false):
		locked_target = {"hit": true, "point": aim.point, "normal": aim.normal, "locked": true}


## Release. The order below is the replication contract; do not reorder.
func _release(t_release_usec: int) -> void:
	var dart := held
	var pull := pull_back()
	held = null
	var p0 := dart.global_position
	last_aim = _arc_record(pull)

	# 1) velocity estimate at the exact release time
	var v_raw := tracker.get_release_velocity(t_release_usec)
	# 2) aim assist (returns v_raw unchanged when not assisting)
	# grip_first / touch without a lock: the arc was not shown, so the assist aims at the board centre
	var centre: Dictionary = locked_target
	if centre.is_empty() and not Config.arc_before_dart():
		centre = aim
	var r := AimAssist.solve(p0, v_raw, centre)
	if Config.arc_before_dart():
		locked_target = {}   # the lock is for this one dart
	aim = {}
	_aim_dir = Vector3.ZERO
	last_solve = r
	_set_pinch(false)
	# 3) into the world, same global transform
	dart.reparent(rig.get_parent(), true)
	dart.reset_physics_interpolation()  # don't interpolate from the in-hand pose
	# 4) + 5) hand the dart to physics with the assisted velocity. Unfreeze FIRST:
	# with Jolt, a velocity set while the body is still frozen (kinematic) is
	# discarded on unfreeze and the dart just drops. Both lines run in the same
	# frame, before any physics step, so the assist is still applied
	# before the dart flies.
	dart.freeze = false
	dart.linear_velocity = r.v
	# 6) notify (HUD, preview, trail, logger). Handlers must not change velocity.
	release_count += 1
	if v_raw.length() < DROP_SPEED:
		possible_drops += 1
	_log_event("release", v_raw.length())
	Events.dart_released.emit(p0, v_raw, r.v, r.p_hit_pred, r.p_hit_assisted, r.assisted)


## What the player saw of the predicted arc just before this release (see last_aim).
func _arc_record(pull: float) -> Dictionary:
	var shown := "hidden"
	if not locked_target.is_empty():
		shown = "locked"
	elif Config.show_trajectory and not Config.use_centre_guide and Config.arc_from_aim \
			and not Config.arc_before_dart() and aim.get("hit", false):
		shown = "white"
	return {"shown": shown, "hit": aim.get("hit", false), "point": aim.get("point", Vector3.ZERO),
			"normal": aim.get("normal", Vector3.BACK), "locked_point": locked_target.get("point", Vector3.ZERO),
			"locked_normal": locked_target.get("normal", Vector3.BACK),
			"pull": pull, "speed": Config.aim_speed(pull)}


# --- Trigger log -------------------------------------------------------------

func _open_log() -> void:
	DirAccess.make_dir_recursive_absolute("user://logs")
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	var path := "user://logs/trigger_%s.csv" % stamp
	_log = FileAccess.open(path, FileAccess.WRITE)
	if _log == null:
		push_warning("DartSpawner: cannot open %s" % path)
		return
	_log.store_line("t_usec,hand,trigger,holding,event,release_speed")
	print("DartSpawner: logging trigger to ", ProjectSettings.globalize_path(path))


func _log_trigger() -> void:
	if is_equal_approx(trigger_value, _last_logged):
		return
	_last_logged = trigger_value
	_log.store_line("%d,%s,%.4f,%d,," % [trigger_time_usec, Config.dominant_hand, trigger_value, int(held != null)])


func _log_event(event: String, release_speed := -1.0) -> void:
	if _log == null:
		return
	_log.store_line("%d,%s,%.4f,%d,%s,%s" % [trigger_time_usec, Config.dominant_hand, trigger_value,
			int(held != null), event, ("%.3f" % release_speed) if release_speed >= 0.0 else ""])
	_log.flush()


## One-line summary for the check.
func trigger_report() -> String:
	return "grasps %d, releases %d, possible drops (< %.1f m/s) %d, max trigger %.3f" % [
			grasp_count, release_count, DROP_SPEED, possible_drops, max_trigger]


func _exit_tree() -> void:
	if _log:
		_log.store_line("# " + trigger_report())
		_log.close()
		_log = null
