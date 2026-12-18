# tests/check_foundation.gd
# Foundation checks (physics settings, autoloads, dart asset, shared interfaces). Runs without a headset:
#   godot --headless --xr-mode off --path . res://tests/check_foundation.tscn
# Exits with code 0 if every check passes, 1 otherwise.
extends Node

const DROP_TICKS := 25          # 0.5 s of free flight
const DROP_V0 := Vector3(0.3, 3.0, -5.0)
const DROP_P0 := Vector3(0, 2, 0)

var _failures := 0
var _body: RigidBody3D
var _ticks := 0
var _positions: Array[Vector3] = []


func _ready() -> void:
	print("=== Foundation checks ===")
	_check_settings()
	_check_autoloads()
	_check_interfaces()
	_check_dart_prefab()
	_start_drop_test()


func _check(ok: bool, what: String) -> void:
	print(("  PASS  " if ok else "  FAIL  ") + what)
	if not ok:
		_failures += 1


func _check_settings() -> void:
	print("physics / renderer:")
	_check(Engine.physics_ticks_per_second == 50,
			"physics tick = %.4f s" % (1.0 / Engine.physics_ticks_per_second))
	_check(is_equal_approx(Config.gravity(), 9.81), "gravity = %s m/s^2" % Config.gravity())
	_check(ProjectSettings.get_setting("physics/common/physics_interpolation"), "physics interpolation on")
	var engine: String = ProjectSettings.get_setting("physics/3d/physics_engine")
	_check(engine == "Jolt Physics", "physics engine = %s" % engine)
	var renderer: String = ProjectSettings.get_setting("rendering/renderer/rendering_method")
	_check(renderer == "mobile", "renderer = %s" % renderer)
	_check(ProjectSettings.get_setting("xr/openxr/reference_space") == 2, "XR reference space = Local Floor")


func _check_autoloads() -> void:
	print("autoloads:")
	_check(get_node_or_null("/root/Config") != null, "Config autoload present")
	_check(get_node_or_null("/root/Events") != null, "Events autoload present")
	for sig in ["dart_grasped", "dart_released", "target_hit", "dart_missed",
			"assist_toggled", "board_reset_requested"]:
		_check(Events.has_signal(sig), "Events.%s" % sig)
	_check(Config.board_center().is_equal_approx(Vector3(0, 1.73, -2.37)), "board centre = %s" % Config.board_center())
	_check(Config.board_normal().is_equal_approx(Vector3(0, 0, 1)), "board normal faces the player")


func _check_interfaces() -> void:
	print("shared interfaces (signatures):")
	var p0 := Vector3(0.2, 1.6, -0.3)
	var v := Vector3(0, 1.0, -6.0)
	var pred := Ballistics.predict(p0, v, Config.target_xform)
	_check(pred.has_all(["hit", "point", "time", "reason"]), "Ballistics.predict keys")
	_check(Ballistics.sample_path(p0, v, Config.target_xform).size() >= 2, "Ballistics.sample_path returns points")
	_check(Ballistics.to_board_plane(Config.board_center() + Vector3(0.1, -0.05, 0), Config.target_xform)
			.is_equal_approx(Vector2(0.1, -0.05)), "Ballistics.to_board_plane")
	var r := AimAssist.solve(p0, v)
	_check(r.has_all(["v", "p_hit_pred", "p_hit_assisted", "assisted"]), "AimAssist.solve keys")
	var tracker := VelocityTracker.new()
	add_child(tracker)
	var both := tracker.get_release_velocities(Time.get_ticks_usec())
	_check(both.has_all(["a", "b"]), "VelocityTracker.get_release_velocities keys")
	_check(tracker.get_release_velocity(Time.get_ticks_usec()) is Vector3, "VelocityTracker.get_release_velocity")
	tracker.queue_free()


func _check_dart_prefab() -> void:
	print("dart asset:")
	var dart: Dart = load("res://prefabs/dart_projectile.tscn").instantiate()
	add_child(dart)
	var mn := Vector3(INF, INF, INF)
	var mx := -mn
	for mi in dart.find_children("*", "MeshInstance3D", true, false):
		var xf: Transform3D = dart.global_transform.affine_inverse() * mi.global_transform
		var aabb: AABB = xf * mi.mesh.get_aabb()
		mn = mn.min(aabb.position)
		mx = mx.max(aabb.end)
	var length := mx.z - mn.z
	_check(absf(length - Config.DART_LENGTH) < 0.002, "dart length = %.4f m" % length)
	_check(absf(mn.z) < 0.002, "tip at origin (tip z = %.4f)" % mn.z)
	_check(absf((mn.x + mx.x) * 0.5) < 0.005 and absf((mn.y + mx.y) * 0.5) < 0.005,
			"shaft centred on the Z axis")
	_check(dart.linear_damp == 0.0 and dart.angular_damp == 0.0
			and dart.linear_damp_mode == RigidBody3D.DAMP_MODE_REPLACE, "zero drag, damp mode Replace")
	_check(dart.continuous_cd and dart.lock_rotation, "CCD on, rotation locked")
	_check(is_equal_approx(dart.mass, Config.DART_MASS), "mass = %s kg" % dart.mass)
	dart.queue_free()


# Drops a free body and compares it with the stepped formula
# (v.y -= g*dt; p += v*dt) that Ballistics.predict uses.
func _start_drop_test() -> void:
	_body = RigidBody3D.new()
	_body.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	_body.angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	_body.lock_rotation = true
	_body.collision_layer = 0
	_body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.01
	shape.shape = sphere
	_body.add_child(shape)
	add_child(_body)
	_body.global_position = DROP_P0
	_body.linear_velocity = DROP_V0


func _physics_process(_delta: float) -> void:
	if _body == null:
		return
	_positions.append(_body.global_position)
	_ticks += 1
	if _ticks <= DROP_TICKS:
		return
	_finish_drop_test()


func _finish_drop_test() -> void:
	print("Engine vs stepped predictor (%d ticks):" % DROP_TICKS)
	var g := Config.gravity()
	var dt := Config.physics_dt()
	# _positions[i] was read before the i-th physics step of this frame ran,
	# so we try both alignments and keep the better one.
	var best := INF
	for lag: int in [0, 1]:
		var p := DROP_P0
		var v := DROP_V0
		var worst := 0.0
		for i in _positions.size():
			var k := i - lag
			if k >= 0:
				if k > 0:
					v.y -= g * dt
					p += v * dt
				worst = maxf(worst, p.distance_to(_positions[i]))
		best = minf(best, worst)
	var t := DROP_TICKS * dt
	var analytic := DROP_P0 + DROP_V0 * t + Vector3(0, -0.5 * g * t * t, 0)
	var stepped_last := _positions[_positions.size() - 1]
	print("  info  analytic parabola vs engine after %.2f s: %.1f mm" % [t, analytic.distance_to(stepped_last) * 1000.0])
	_check(best < 0.001, "stepped predictor matches engine within 1 mm (max error %.3f mm)" % (best * 1000.0))
	_body.queue_free()
	_body = null
	print("=== %s (%d failure%s) ===" % ["ALL PASSED" if _failures == 0 else "FAILED", _failures, "" if _failures == 1 else "s"])
	get_tree().quit(0 if _failures == 0 else 1)
