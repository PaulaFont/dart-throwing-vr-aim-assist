class_name AimAssist
extends RefCounted


## aim = {point, normal} of the spot the player aimed at (DartSpawner.aim, locked when the
## swing started). With Config.assist_to_aim that spot is the centre the throw is pulled
## towards, on its own surface (board, wall, poster...). Empty = the board centre (paper).
## A target locked with GRIP (aim.locked) is always used, whatever assist_to_aim says.
static func solve(p0: Vector3, v_raw: Vector3, aim := {}) -> Dictionary:
	var xf := Config.target_xform
	var centre := "board"
	if aim.get("hit", false) and (Config.assist_to_aim or aim.get("locked", false)):
		xf = Ballistics.surface_xform(aim.point, aim.normal)
		centre = "locked" if aim.get("locked", false) else "aim"
	var pred := Ballistics.predict(p0, v_raw, xf)
	var result := {
		"v": v_raw,
		"p_hit_pred": pred.point,
		"p_hit_assisted": pred.point,
		"assisted": false,
		"predicted": pred.hit,
		"deviation": INF,
		"reason": "",
		"iterations": 0,
		"centre": centre,
		"centre_point": xf.origin,
	}

	if not pred.hit:
		result.reason = "no_hit_" + pred.reason
		return result

	var d := Ballistics.to_board_plane(pred.point, xf)
	result.deviation = d.length()

	if not Config.assist_enabled:
		result.reason = "disabled"
		return result
	if d.length() > Config.assist_cutoff_radius:
		result.reason = "outside_cutoff"
		return result

	var target := Ballistics.from_board_plane(d * Config.assist_factor, xf)
	var fix := aim_at(p0, v_raw, target, Config.keep_speed, xf)
	result.iterations = fix.iterations
	if not fix.ok:
		result.reason = "solver_failed"
		return result

	result.v = fix.v
	result.p_hit_assisted = fix.point
	result.assisted = true
	result.reason = "assisted"
	return result


static func aim_at(p0: Vector3, v_guess: Vector3, target: Vector3, keep_speed: bool,
		xf: Transform3D = Config.target_xform) -> Dictionary:
	if keep_speed:
		return _aim_keep_speed(p0, v_guess, target, xf)
	return _aim_keep_time(p0, v_guess, target, xf)


# Normal component of v stays the same, so the flight time does too.
static func _aim_keep_time(p0: Vector3, v_guess: Vector3, target: Vector3, xf: Transform3D) -> Dictionary:
	var normal := xf.basis.z.normalized()
	var v := v_guess
	var out := {"ok": false, "v": v, "point": Vector3.ZERO, "error": INF, "iterations": 0}

	for i in Config.SOLVER_ITERATIONS + 1:
		var pred := Ballistics.predict(p0, v, xf)
		if not pred.hit:
			return out
		var err: Vector3 = target - pred.point
		err -= normal * err.dot(normal)
		out = {"ok": err.length() < Config.SOLVER_TOLERANCE, "v": v, "point": pred.point,
				"error": err.length(), "iterations": i}
		if out.ok:
			return out
		v += err / pred.time
	return out


# Speed stays the same, Newton's method on (yaw, pitch).
static func _aim_keep_speed(p0: Vector3, v_guess: Vector3, target: Vector3, xf: Transform3D) -> Dictionary:
	var h := 0.0001
	var target_2d := Ballistics.to_board_plane(target, xf)
	var speed := v_guess.length()
	var dir := v_guess / speed
	var yaw := atan2(dir.x, -dir.z)
	var pitch := asin(clampf(dir.y, -1, 1))
	var out := {"ok": false, "v": v_guess, "point": Vector3.ZERO, "error": INF, "iterations": 0}

	for i in Config.SOLVER_ITERATIONS + 1:
		var v := _velocity(yaw, pitch, speed)
		var pred := Ballistics.predict(p0, v, xf)
		if not pred.hit:
			return out
		var err := Ballistics.to_board_plane(pred.point, xf) - target_2d
		out = {"ok": err.length() < Config.SOLVER_TOLERANCE, "v": v, "point": pred.point,
				"error": err.length(), "iterations": i}
		if out.ok:
			return out

		var pred_yaw := Ballistics.predict(p0, _velocity(yaw + h, pitch, speed), xf)
		var pred_pitch := Ballistics.predict(p0, _velocity(yaw, pitch + h, speed), xf)
		if not pred_yaw.hit or not pred_pitch.hit:
			return out
		var dyaw := (Ballistics.to_board_plane(pred_yaw.point, xf) - target_2d - err) / h
		var dpitch := (Ballistics.to_board_plane(pred_pitch.point, xf) - target_2d - err) / h

		var det := dyaw.x * dpitch.y - dpitch.x * dyaw.y
		if absf(det) < 1e-9:
			return out
		var step := Vector2(err.y * dpitch.x - err.x * dpitch.y, err.x * dyaw.y - err.y * dyaw.x) / det
		step = step.limit_length(0.1)
		yaw += step.x
		pitch += step.y
	return out


static func _velocity(yaw: float, pitch: float, speed: float) -> Vector3:
	return Vector3(cos(pitch) * sin(yaw), sin(pitch), -cos(pitch) * cos(yaw)) * speed
