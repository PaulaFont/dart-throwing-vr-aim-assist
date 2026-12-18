extends Node

# Run: godot --headless --xr-mode off --path . res://tests/test_solver.tscn

const N_THROWS := 1000

var failures := 0
var rng := RandomNumberGenerator.new()
var flights := []   # [body, previous position, expected hit, actual hit or null]
var ticks := 0


func _ready() -> void:
	rng.seed = 12345
	test_tracker()
	test_cutoff()
	test_keep_time()
	await test_frame_clock()
	test_random_throws()


func check(ok: bool, text: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + text)
	if not ok:
		failures += 1


func test_tracker() -> void:
	# the paper's estimate, our peak version is tested in test_peak
	Config.use_peak_velocity = false
	Config.use_arm_direction = false
	var tracker := VelocityTracker.new()
	add_child(tracker)
	var v0 := Vector3(0.1, 0.3, -1.0)
	var acc := Vector3(0.5, 2.0, -30.0)
	var t_rel := 0.3
	var t := 0.0
	while t < t_rel:
		tracker.add_sample(int(t * 1000000), v0 * t + 0.5 * acc * t * t, v0 + acc * t)
		t += rng.randf_range(0.8, 1.2) / 90.0
	tracker.add_sample(int(t_rel * 1000000), v0 * t_rel + 0.5 * acc * t_rel * t_rel, v0 + acc * t_rel)

	var est := tracker.get_release_velocities(int(t_rel * 1000000))
	# average of 5 samples is the velocity 0.04 s before release, position diff 0.05 s
	var err_a := (est.a as Vector3).distance_to(v0 + acc * (t_rel - 0.04))
	var err_b := (est.b as Vector3).distance_to(v0 + acc * (t_rel - 0.05))
	check(err_a < 0.01, "tracker method A, error %.4f m/s" % err_a)
	check(err_b < 0.02, "tracker method B, error %.4f m/s" % err_b)
	tracker.queue_free()
	Config.use_peak_velocity = true
	Config.use_arm_direction = true
	test_peak()
	test_arm_direction()
	test_wrist_flick()


# forward speed of an arm throw: 0 -> 6 m/s, then slows to 3 m/s just before release
func throw_speed(t: float) -> float:
	if t < 0.25:
		return 6.0 * t / 0.25
	return 6.0 - 3.0 * (t - 0.25) / 0.08


func test_peak() -> void:
	var tracker := VelocityTracker.new()
	add_child(tracker)
	var t := 0.0
	var z := 0.0
	var t_rel := 0.33
	var next_sample := 0.0
	while t <= t_rel + 0.00001:
		if t >= next_sample - 0.00001:
			tracker.add_sample(int(t * 1000000), Vector3(0, 1.5, -z), Vector3(0, 0, -throw_speed(t)))
			next_sample += 1.0 / 90.0
		z += throw_speed(t) * 0.0005
		t += 0.0005
	var t_last: int = tracker.history[-1][0]
	var peak: Vector3 = tracker.get_release_velocities(t_last).b
	Config.use_peak_velocity = false
	var paper: Vector3 = tracker.get_release_velocities(t_last).b
	Config.use_peak_velocity = true
	check(peak.length() > 5.5 and peak.length() > paper.length() + 0.5,
			"peak speed %.2f m/s (hand max 6.0), paper average %.2f m/s" % [peak.length(), paper.length()])

	# fast move away from the board, then slowly towards it: must pick the slow forward one
	tracker.clear_history()
	for k in 14:
		var tk := k / 90.0
		var pz := 5.0 * tk if tk < 0.08 else 0.4 - 2.0 * (tk - 0.08)
		tracker.add_sample(int(tk * 1000000), Vector3(0, 1.5, pz), Vector3.ZERO)
	var v: Vector3 = tracker.get_release_velocities(tracker.history[-1][0]).b
	check(v.z < 0, "peak ignores the fast backswing (picked %.2f m/s towards the board)" % -v.z)

	# throws away from the board (short wind-up towards it, then 6 m/s the other way)
	# keep their direction and speed
	for dir in [Vector3.RIGHT, Vector3.BACK, Vector3(-1, 0, 1).normalized()]:
		tracker.clear_history()
		var p := Vector3(0, 1.5, 0)
		for k in 30:
			p += (-dir * 1.0 if k < 22 else dir * 6.0) / 90.0   # 0.09 s flick
			tracker.add_sample(int(k / 90.0 * 1000000), p, Vector3.ZERO)
		var vd: Vector3 = tracker.get_release_velocities(tracker.history[-1][0]).b
		check(vd.length() > 5.5 and rad_to_deg(vd.angle_to(dir)) < 5,
				"throw towards %s keeps it: %.2f m/s, %.0f deg off" % [dir.round(), vd.length(), rad_to_deg(vd.angle_to(dir))])
	tracker.queue_free()


func test_arm_direction() -> void:
	# arm goes forward and a bit up, then the wrist snap swings the controller down
	var tracker := VelocityTracker.new()
	add_child(tracker)
	var pos := Vector3(0, 1.4, 0)
	for k in 31:
		var tk := k / 90.0
		var v := Vector3(0, 1.0, -5.0)
		if tk > 0.28:
			v = Vector3(0, -3.0, -6.0)
		pos += v / 90.0
		tracker.add_sample(int(tk * 1000000), pos, Vector3.ZERO)
	var t_last: int = tracker.history[-1][0]
	var with_arm: Vector3 = tracker.get_release_velocities(t_last).b
	Config.use_arm_direction = false
	var without: Vector3 = tracker.get_release_velocities(t_last).b
	Config.use_arm_direction = true
	var up_arm := rad_to_deg(atan2(with_arm.y, -with_arm.z))
	var up_without := rad_to_deg(atan2(without.y, -without.z))
	check(up_arm > 5 and up_without < 0 and absf(with_arm.length() - without.length()) < 0.01,
			"arm direction %+.0f deg (snap only %+.0f deg), same speed %.2f m/s" % [up_arm, up_without, with_arm.length()])
	tracker.queue_free()


func test_frame_clock() -> void:
	var tracker := VelocityTracker.new()
	add_child(tracker)
	await get_tree().process_frame
	var t1 := tracker.now_usec()
	var t2 := tracker.now_usec()
	await get_tree().process_frame
	var t3 := tracker.now_usec()
	check(t1 == t2 and t3 > t1, "frame clock gives one time per frame (%d us to the next)" % (t3 - t1))
	tracker.queue_free()


func test_wrist_flick() -> void:
	# grip doesn't move, wrist turns forward at 10 rad/s
	var origin := Node3D.new()
	add_child(origin)
	var hand := XRController3D.new()
	origin.add_child(hand)
	var tracker := VelocityTracker.new()
	tracker.controller = hand
	add_child(tracker)
	tracker.set_process(false)
	var t := 0.0
	while t <= 0.3:
		hand.transform = Transform3D(Basis(Vector3.RIGHT, -10 * t), Vector3.ZERO)
		tracker.record_sample(int(t * 1000000))
		t += rng.randf_range(0.8, 1.2) / 90.0
	var t_rel: int = tracker.history[-1][0]
	var expected := 10 * Config.TIP_OFFSET.length() * Config.wrist_gain

	Config.use_tip_velocity = true
	var est := tracker.get_release_velocities(t_rel)
	check(absf((est.a as Vector3).length() - expected) < 0.1 * expected, "flick, tip method A %.2f m/s" % (est.a as Vector3).length())
	check(absf((est.b as Vector3).length() - expected) < 0.1 * expected, "flick, tip method B %.2f m/s" % (est.b as Vector3).length())
	Config.use_tip_velocity = false
	est = tracker.get_release_velocities(t_rel)
	check((est.a as Vector3).length() < 0.001 and (est.b as Vector3).length() < 0.001, "flick, grip sees nothing")
	Config.use_tip_velocity = true
	tracker.queue_free()
	origin.queue_free()


func test_cutoff() -> void:
	var xf := Config.target_xform
	var p0 := Vector3(0.15, 1.6, -0.2)
	var guess := Vector3(0, 1.0, -6.5)

	var inside := AimAssist.aim_at(p0, guess, Ballistics.from_board_plane(Vector2(0.6, 0.8) * 0.29, xf), false)
	var outside := AimAssist.aim_at(p0, guess, Ballistics.from_board_plane(Vector2(0.6, 0.8) * 0.31, xf), false)
	check(AimAssist.solve(p0, inside.v).assisted, "d = 0.29 m is assisted")
	var r := AimAssist.solve(p0, outside.v)
	check(not r.assisted and r.v == outside.v, "d = 0.31 m is not changed")

	Config.assist_enabled = false
	r = AimAssist.solve(p0, inside.v)
	Config.assist_enabled = true
	check(not r.assisted and r.v == inside.v, "assist off does nothing")

	r = AimAssist.solve(p0, Vector3(0, 0, 6))
	check(not r.assisted and not r.predicted, "throw away from the board is not changed")


func test_keep_time() -> void:
	var p0 := Vector3(-0.1, 1.5, 0.0)
	var throw := AimAssist.aim_at(p0, Vector3(0, 1, -6), Ballistics.from_board_plane(Vector2(-0.12, 0.08), Config.target_xform), false)
	Config.keep_speed = false
	var r := AimAssist.solve(p0, throw.v)
	Config.keep_speed = true
	var n := Config.board_normal()
	var d := Ballistics.to_board_plane(r.p_hit_pred, Config.target_xform)
	var d_new := Ballistics.to_board_plane(r.p_hit_assisted, Config.target_xform)
	check(r.assisted and absf(r.v.dot(n) - throw.v.dot(n)) < 0.000001, "keep_speed off keeps the flight time")
	check(d_new.distance_to(d * 0.5) < 0.001, "keep_speed off lands at 0.5 d")


func test_random_throws() -> void:
	var xf := Config.target_xform
	var assisted := 0
	var outside := 0
	var failed := 0
	var worst_err := 0.0
	var worst_angle := 0.0
	var worst_speed := 0.0
	var changed_outside := false

	for i in N_THROWS:
		var p0 := Vector3(rng.randf_range(-0.35, 0.35), rng.randf_range(1.3, 1.9), rng.randf_range(-0.3, 0.2))
		var v := random_throw(p0)
		var r := AimAssist.solve(p0, v)
		if not r.predicted:
			continue
		var d := Ballistics.to_board_plane(r.p_hit_pred, xf)

		if r.assisted:
			assisted += 1
			var d_new := Ballistics.to_board_plane(r.p_hit_assisted, xf)
			worst_err = maxf(worst_err, d_new.distance_to(d * Config.assist_factor))
			if d.length() > 0.05:
				worst_angle = maxf(worst_angle, rad_to_deg(absf(d_new.angle_to(d))))
			worst_speed = maxf(worst_speed, absf(r.v.length() - v.length()) / v.length())
			if i % 5 == 0:
				launch(p0, r.v, r.p_hit_assisted)
		elif r.deviation > Config.assist_cutoff_radius:
			outside += 1
			changed_outside = changed_outside or r.v != v
			if i % 5 == 0:
				launch(p0, r.v, r.p_hit_pred)
		else:
			failed += 1

	print("%d assisted, %d outside cutoff, %d failed" % [assisted, outside, failed])
	check(failed == 0, "solver never fails")
	check(worst_err < 0.001, "lands at 0.5 d, worst error %.3f mm" % (worst_err * 1000))
	check(worst_angle < 0.5, "moves towards the centre, worst angle %.3f deg" % worst_angle)
	check(not changed_outside, "throws outside the cutoff are not changed")
	check(worst_speed < 0.001, "speed is kept, worst change %.5f %%" % (worst_speed * 100))


# aims at a random point up to 0.5 m from the centre
func random_throw(p0: Vector3) -> Vector3:
	var r := sqrt(rng.randf()) * 0.5
	var a := rng.randf() * TAU
	var aim := Ballistics.from_board_plane(Vector2(cos(a), sin(a)) * r, Config.target_xform)
	var diff := aim - p0
	var flat := Vector3(diff.x, 0, diff.z)
	var t := flat.length() / rng.randf_range(4.0, 9.0)
	var v := flat / t
	v.y = (diff.y + 0.5 * Config.gravity() * t * t) / t
	return v


func launch(p0: Vector3, v: Vector3, expected: Vector3) -> void:
	var body := RigidBody3D.new()
	body.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	body.collision_layer = 0
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	shape.shape = SphereShape3D.new()
	body.add_child(shape)
	add_child(body)
	body.global_position = p0
	body.linear_velocity = v
	flights.append([body, p0, expected, null])


# fly the throws in the real physics engine and compare with the prediction
func _physics_process(_delta: float) -> void:
	if flights.is_empty():
		return
	ticks += 1
	var xf := Config.target_xform
	var n := Config.board_normal()
	var flying := 0
	for f in flights:
		if f[3] != null:
			continue
		var pos: Vector3 = f[0].global_position
		var d_prev: float = (f[1] - xf.origin).dot(n)
		var d_now := (pos - xf.origin).dot(n)
		if d_now <= 0:
			f[3] = f[1].lerp(pos, d_prev / (d_prev - d_now))
			f[0].queue_free()
		else:
			f[1] = pos
			flying += 1
	if flying == 0 or ticks > 200:
		finish()


func finish() -> void:
	var worst := 0.0
	var missing := 0
	for f in flights:
		if f[3] == null:
			missing += 1
		else:
			worst = maxf(worst, (f[3] as Vector3).distance_to(f[2]))
	check(missing == 0, "all %d engine throws reached the board" % flights.size())
	check(worst < 0.002, "engine hit vs prediction, worst %.3f mm" % (worst * 1000))
	flights.clear()
	print("ALL PASSED" if failures == 0 else "%d FAILED" % failures)
	get_tree().quit(1 if failures > 0 else 0)
