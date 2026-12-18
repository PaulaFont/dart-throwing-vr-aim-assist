class_name VelocityTracker
extends Node

# Method A = average of the headset velocities, method B = position difference.
# The desktop simulator gives zero velocity, so only B works there.
# Our changes (switches in config.gd): use_tip_velocity, use_frame_clock, use_peak_velocity,
# use_arm_direction.

@export var controller: XRController3D

var last_estimate := {}
var history := []   # [time_usec, grip pos, grip vel, tip pos, tip vel], local, oldest first
var last_arm := Vector3.ZERO
var last_t := 0
var clock := 0.0
var clock_frame := -1


func _process(_delta: float) -> void:
	if controller:
		record_sample(now_usec())


# Time to use for samples and the release. With the frame clock every frame gets
# one time from Godot's steady frame deltas. CPU time in the middle of a frame
# wobbles by a few ms, and that moved identical throws by several cm.
func now_usec() -> int:
	if not Config.use_frame_clock:
		return Time.get_ticks_usec()
	var frame := Engine.get_process_frames()
	if frame != clock_frame:
		clock_frame = frame
		clock += get_process_delta_time()
	return int(clock * 1000000)


func record_sample(t_usec: int) -> void:
	var vel := Vector3.ZERO
	var pose := controller.get_pose()
	if pose:
		vel = pose.linear_velocity
	# local to the XROrigin, so moving the origin doesn't add velocity
	var xf := controller.transform
	# only for use_tip_velocity: the tip also moves when the wrist turns.
	# wrist_gain makes the arm longer only for the velocity, the dart stays where it is
	var arm := xf.basis * Config.TIP_OFFSET * Config.wrist_gain
	var turn := Vector3.ZERO
	if last_t > 0 and t_usec > last_t:
		turn = (arm - last_arm) / ((t_usec - last_t) / 1000000.0)
	last_arm = arm
	last_t = t_usec
	add_sample(t_usec, xf.origin, vel, xf.origin + arm, vel + turn)


func add_sample(t_usec: int, pos: Vector3, vel: Vector3, tip_pos = null, tip_vel = null) -> void:
	if tip_pos == null:
		tip_pos = pos
	if tip_vel == null:
		tip_vel = vel
	# same frame twice (release + our _process): keep one sample
	if not history.is_empty() and history[-1][0] == t_usec:
		history[-1] = [t_usec, pos, vel, tip_pos, tip_vel]
		return
	history.append([t_usec, pos, vel, tip_pos, tip_vel])
	var oldest := t_usec - int(Config.HISTORY_SECONDS * 1000000)
	while history.size() > 2 and history[0][0] < oldest:
		history.pop_front()


func clear_history() -> void:
	history.clear()
	last_t = 0


func get_release_velocity(t_usec: int) -> Vector3:
	var est := get_release_velocities(t_usec)
	if Config.velocity_method == Config.VelocityMethod.POSITION_DIFFERENCE:
		return est.b
	return est.a


func get_release_velocities(t_usec: int) -> Dictionary:
	# the caller can run before our _process this frame, so sample now
	if controller and (history.is_empty() or t_usec > history[-1][0]):
		record_sample(t_usec)

	var basis := Basis()
	if controller and controller.get_parent() is Node3D:
		basis = (controller.get_parent() as Node3D).global_basis
	var grip := _estimate(t_usec, 0, basis)
	var a: Vector3 = grip[0]
	var b: Vector3 = grip[1]
	if Config.use_tip_velocity:
		var tip := _estimate(t_usec, 2, basis)
		a = tip[0]
		b = tip[1]
	last_estimate = {"t_usec": t_usec, "a": a, "b": b, "grip_a": grip[0],
			"grip_b": grip[1], "samples": history.size()}
	return {"a": a, "b": b}


# point 0 = grip, point 2 = tip. Returns [method A, method B] in world space.
func _estimate(t_usec: int, point: int, basis: Basis) -> Array:
	var a := Vector3.ZERO
	var b := Vector3.ZERO
	if history.is_empty():
		return [a, b]
	var step := int(Config.SAMPLE_DT * 1000000)
	for k in Config.N_SAMPLES:
		a += _sample_at(t_usec - k * step)[point + 1]
	a /= Config.N_SAMPLES

	if Config.use_peak_velocity:
		b = _peak(t_usec, point, basis)
	else:
		b = basis * _diff(t_usec, Config.N_SAMPLES * step, point)
	if Config.use_arm_direction:
		b = _arm_direction(t_usec, point, basis, b)
	return [basis * a, b]


# same speed, direction of the arm swing between ARM_FROM and ARM_TO before the release
func _arm_direction(t_usec: int, point: int, basis: Basis, v: Vector3) -> Vector3:
	var t_end := t_usec - int(Config.ARM_TO * 1000000)
	var window := int((Config.ARM_FROM - Config.ARM_TO) * 1000000)
	var arm: Vector3 = basis * _diff(t_end, window, point)
	if arm.length() < 0.5 or arm.dot(-Config.board_normal()) <= 0:
		return v   # arm was not really moving towards the board
	return arm.normalized() * v.length()


# position difference over `window` microseconds before t (local space)
func _diff(t_usec: int, window: int, point: int) -> Vector3:
	var t_new := mini(t_usec, history[-1][0])
	var t_old := maxi(t_usec - window, history[0][0])
	if t_new <= t_old:
		return Vector3.ZERO
	var p_new: Vector3 = _sample_at(t_new)[point]
	var p_old: Vector3 = _sample_at(t_old)[point]
	return (p_new - p_old) / ((t_new - t_old) / 1000000.0)


# The hand is fastest a little before the release, so look back PEAK_WINDOW and
# take the short window with the most speed along the throw (world space).
# "Along the throw" = the way the hand is moving at the release (the last short
# window), so throws to the side or backwards keep their speed and direction, and a
# fast wind-up the other way is still ignored. (Scoring "towards the board" picked the
# forward wind-up of a backward throw: slow darts dropping at the player's feet.)
# Falls back to "towards the board" when the hand barely moves at the release.
func _peak(t_usec: int, point: int, basis: Basis) -> Vector3:
	var forward := -Config.board_normal()
	var window := int(Config.PEAK_DT * 1000000)
	var earliest := t_usec - int(Config.PEAK_WINDOW * 1000000)
	var at_release: Vector3 = basis * _diff(t_usec, window, point)
	if at_release.length() > 0.5:
		forward = at_release.normalized()
	var best := Vector3.ZERO
	var best_score := -INF
	var t := t_usec
	while t >= earliest:
		var v: Vector3 = basis * _diff(t, window, point)
		if v.dot(forward) > best_score:
			best_score = v.dot(forward)
			best = v
		t -= 5000   # every 5 ms
	return best


# returns [grip pos, grip vel, tip pos, tip vel] at that time
func _sample_at(t_usec: int) -> Array:
	if t_usec <= history[0][0]:
		return history[0].slice(1)
	if t_usec >= history[-1][0]:
		return history[-1].slice(1)
	var i := history.size() - 1
	while history[i - 1][0] > t_usec:
		i -= 1
	var s0: Array = history[i - 1]
	var s1: Array = history[i]
	var f: float = float(t_usec - s0[0]) / (s1[0] - s0[0])
	var out := []
	for j in range(1, 5):
		out.append(lerp(s0[j], s1[j], f))
	return out
