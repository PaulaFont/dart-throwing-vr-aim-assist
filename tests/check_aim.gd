# tests/check_aim.gd
# godot --headless --xr-mode off --path . -s res://tests/check_aim.gd
# The predicted arc (a normal throw along the dart that ends on whatever it hits), the aim
# lock during the forward swing, and the aim assist pulling towards the aimed point on
# any surface (board, wall), the GRIP target lock, solid room objects, the arc test scene.
extends SceneTree

var _fails := 0
var config
var main: Node
var world: World3D


func _check(ok: bool, what: String) -> void:
	print(("  PASS  " if ok else "  FAIL  ") + what)
	if not ok:
		_fails += 1


func _initialize() -> void:
	config = root.get_node("Config")
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 10:
		await physics_frame
	world = main.get_viewport().world_3d
	var Ballistics = load("res://scripts/ballistics.gd")
	var Assist = load("res://scripts/aim_assist_solver.gd")
	print("=== aim checks ===")

	# --- the arc ends on what it hits
	var p0 := Vector3(0.15, 1.75, 0.0)   # next to the head
	var centre: Vector3 = config.board_center()
	var to_board := (centre - p0).normalized().rotated(Vector3.RIGHT, deg_to_rad(9))   # point a bit up
	var a: Dictionary = Ballistics.aim_path(world, p0, to_board * config.NORMAL_THROW_SPEED)
	_check(a.hit and a.on_board and a.point.distance_to(centre) < 0.12,
			"dart pointing a bit up from next to the head: arc lands on the board, %.0f mm from the centre" % (a.point.distance_to(centre) * 1000))
	var b: Dictionary = Ballistics.aim_path(world, p0, Vector3(1, 0.15, -0.6).normalized() * config.NORMAL_THROW_SPEED)
	_check(b.hit and not b.on_board and b.point.x > 1.1 and b.point.x < 1.21 and b.normal.dot(Vector3.LEFT) > 0.95,
			"aimed at the right wall: arc ends on the wall or what hangs on it (x %.2f)" % b.point.x)

	# --- aim assist towards the aimed point on the wall
	config.assist_enabled = true
	config.assist_to_aim = true
	var aim := {"hit": true, "point": b.point, "normal": b.normal}
	var near_v := _velocity_to(Ballistics, p0, b.point + Vector3(0, 0.12, 0.1))
	var raw_end: Vector3 = Ballistics.aim_path(world, p0, near_v).point
	var r: Dictionary = Assist.solve(p0, near_v, aim)
	var new_end: Vector3 = Ballistics.aim_path(world, p0, r.v).point
	_check(r.assisted and r.centre == "aim", "throw near the aimed wall spot is assisted (%s)" % r.reason)
	_check(new_end.distance_to(b.point) < raw_end.distance_to(b.point) * 0.7,
			"assist pulls it towards the aimed spot: %.0f -> %.0f mm" % [raw_end.distance_to(b.point) * 1000, new_end.distance_to(b.point) * 1000])
	var far_v := _velocity_to(Ballistics, p0, b.point + Vector3(0, 0.0, 0.6))
	_check(not Assist.solve(p0, far_v, aim).assisted, "a throw far from the aimed spot is not assisted")
	var board_r: Dictionary = Assist.solve(p0, near_v, {})
	_check(board_r.centre == "board", "no aim -> board centre as before")
	config.assist_to_aim = false
	_check(Assist.solve(p0, near_v, aim).centre == "board", "assist_to_aim off -> board centre (paper)")
	config.assist_to_aim = true

	# --- the spawner's aim follows the dart, then stays put in the forward swing
	var spawner = main.get_node("PlayerRig/DartSpawner")
	var hand: XRController3D = main.get_node("PlayerRig/RightController")
	hand.position = Vector3(0.2, 1.6, 0.1)
	XRServer.get_tracker("right_hand").set_input("trigger", 1.0)
	for i in 5:
		await process_frame
	_check(spawner.held != null and not spawner.aim.is_empty(), "holding a dart: there is an aim")
	hand.rotation = Vector3(deg_to_rad(40), 0, 0)
	for i in 30:
		await process_frame
	var aimed: Vector3 = spawner.aim.point
	hand.rotation = Vector3(deg_to_rad(10), 0, 0)
	for i in 30:
		await process_frame
	_check(spawner.aim.point.distance_to(aimed) > 0.05, "turning the hand moves the aim")
	aimed = spawner.aim.point
	for i in 8:   # forward swing: towards the board at ~3 m/s, while the dart tips down
		hand.position += Vector3(0, 0, -0.05)
		hand.rotation.x -= deg_to_rad(6)
		await process_frame
	_check(spawner.aim.point.distance_to(aimed) < 0.01, "during the forward swing the aim stays where it was")
	XRServer.get_tracker("right_hand").set_input("trigger", 0.0)
	await process_frame
	_check(spawner.aim.is_empty() and spawner.last_solve.centre == "aim", "release: the assist used the aimed point")

	# --- the arc sits a bit left and below the dart, and is stronger when pulled further back
	var d0: Vector3 = config.aim_direction(Basis())
	_check(d0.x < -0.03 and d0.y < -0.03, "arc a bit left and below the dart's axis (%.1f deg left, %.1f deg down)" % [rad_to_deg(-d0.x), rad_to_deg(-d0.y)])
	XRServer.get_tracker("right_hand").set_input("trigger", 1.0)
	hand.rotation = Vector3(deg_to_rad(70), 0, 0)
	hand.position = Vector3(0.2, 1.65, -0.1)   # dart about level with the head
	for i in 40:
		await process_frame
	var near_pull: float = spawner.pull_back()
	var near_y: float = spawner.aim.point.y
	hand.position = Vector3(0.2, 1.65, 0.2)    # pulled back behind the head
	for i in 40:
		await process_frame
	_check(spawner.pull_back() > near_pull + 0.2 and spawner.aim.point.y > near_y + 0.1,
			"pulled back %.0f cm more: stronger throw, arc lands %.0f cm higher" % [(spawner.pull_back() - near_pull) * 100, (spawner.aim.point.y - near_y) * 100])
	XRServer.get_tracker("right_hand").set_input("trigger", 0.0)
	await process_frame

	# --- the throw log has where the white arc pointed and how far the dart landed from it
	var logger = main.get_node("ThrowLogger")
	var guide_was: bool = config.use_centre_guide
	config.use_centre_guide = false   # the white arc on screen
	XRServer.get_tracker("right_hand").set_input("trigger", 1.0)
	hand.position = Vector3(0.2, 1.65, 0.15)
	hand.rotation = Vector3(deg_to_rad(70), 0, 0)
	for i in 40:
		await process_frame
	var arc_end: Vector3 = spawner.aim.point
	XRServer.get_tracker("right_hand").set_input("trigger", 0.0)
	await process_frame
	for i in 200:
		if logger.current_row.is_empty():
			break
		await physics_frame
	config.use_centre_guide = guide_was
	var lines := FileAccess.get_file_as_string(logger.path).strip_edges().split("\n")
	var cols := Array(lines[0].split(","))
	var row := lines[lines.size() - 1].split(",")
	var cell := func(name: String) -> String: return row[cols.find(name)]
	var landed := Vector3(float(cell.call("hit_x")), float(cell.call("hit_y")), float(cell.call("hit_z")))
	_check(row.size() == cols.size() and cell.call("arc_shown") == "white" and absf(float(cell.call("arc_x")) - arc_end.x) < 0.001
			and absf(float(cell.call("arc_y")) - arc_end.y) < 0.001 and float(cell.call("arc_speed")) > 6.0
			and cell.call("hold_pitch") == str(config.hold_pitch),
			"throw log: arc end, speed and grip written (%d/%d columns, %s, arc %s,%s vs %s, speed %s, pitch %s)" % [row.size(), cols.size(),
			cell.call("arc_shown"), cell.call("arc_x"), cell.call("arc_y"), arc_end, cell.call("arc_speed"), cell.call("hold_pitch")])
	_check(absf(float(cell.call("arc_gap_right_mm")) - 1000 * (landed.x - arc_end.x)) < 1
			and absf(float(cell.call("arc_gap_up_mm")) - 1000 * (landed.y - arc_end.y)) < 1,
			"throw log: landing right / up of the arc end (%s mm right, %s mm up)" % [cell.call("arc_gap_right_mm"), cell.call("arc_gap_up_mm")])

	# --- hold GRIP: lock the white arc's spot, green guide to it, assist to it; let go: back
	var tracker := XRServer.get_tracker("right_hand")
	var preview = main.get_node("TrajectoryPreview")
	XRServer.get_tracker("right_hand").set_input("trigger", 1.0)
	hand.position = Vector3(0.2, 1.6, 0.1)
	hand.rotation = Vector3(deg_to_rad(40), deg_to_rad(-30), 0)
	for i in 30:
		await process_frame
	var spot: Vector3 = spawner.aim.point
	tracker.set_input("grip", 1.0)
	for i in 3:
		await process_frame
	var lock: Dictionary = spawner.locked_target
	_check(lock.get("locked", false) and lock.point.distance_to(spot) < 0.05, "GRIP down: the white arc's spot is locked")
	var guide: PackedVector3Array = preview.guide_points(lock.point)
	_check(guide[guide.size() - 1].distance_to(lock.point) < 0.001, "while GRIP is held the green guide ends on the locked spot")
	hand.rotation = Vector3(deg_to_rad(10), 0, 0)   # aim somewhere else, GRIP still held
	for i in 30:
		await process_frame
	_check(spawner.locked_target.point.distance_to(lock.point) < 0.001, "the lock stays put while GRIP is held")
	XRServer.get_tracker("right_hand").set_input("trigger", 0.0)
	await process_frame
	_check(spawner.last_solve.centre == "locked" and spawner.last_solve.centre_point.distance_to(lock.point) < 0.001,
			"a throw with GRIP held uses the locked spot as the assist centre")
	tracker.set_input("grip", 0.0)
	await process_frame
	_check(spawner.locked_target.is_empty(), "GRIP up: lock cleared, back to the white arc")
	config.target_lock_enabled = false
	XRServer.get_tracker("right_hand").set_input("trigger", 1.0)
	tracker.set_input("grip", 1.0)
	for i in 10:
		await process_frame
	_check(spawner.locked_target.is_empty(), "no locking when target_lock_enabled is off (study, other configurations)")
	config.target_lock_enabled = true
	tracker.set_input("grip", 0.0)
	XRServer.get_tracker("right_hand").set_input("trigger", 0.0)
	await process_frame

	# --- grip_first (arc test scene): nothing, GRIP = white arc from the hand, trigger = lock
	config.arc_mode = "grip_first"
	hand.position = Vector3(0.2, 1.6, 0.1)
	hand.rotation = Vector3(deg_to_rad(40), deg_to_rad(-30), 0)
	for i in 10:
		await process_frame
	_check(spawner.aim.is_empty() and spawner.held == null, "grip_first: no GRIP, no dart -> no arc")
	tracker.set_input("grip", 1.0)
	for i in 30:
		await process_frame
	var gf_spot: Vector3 = spawner.aim.get("point", Vector3.ZERO)
	_check(spawner.held == null and spawner.aim.get("hit", false), "grip_first: GRIP held -> white arc from the hand, no dart yet")
	tracker.set_input("trigger", 1.0)
	await process_frame
	_check(spawner.held != null and spawner.locked_target.get("locked", false) and spawner.locked_target.point.distance_to(gf_spot) < 0.05,
			"grip_first: trigger -> dart taken, the arc's spot locked")
	tracker.set_input("grip", 0.0)
	for i in 5:
		await process_frame
	_check(not spawner.locked_target.is_empty(), "grip_first: the lock stays after letting go of GRIP")
	tracker.set_input("trigger", 0.0)
	await process_frame
	_check(spawner.last_solve.centre == "locked" and spawner.locked_target.is_empty(), "grip_first: the throw uses the lock, then it is cleared")
	tracker.set_input("trigger", 1.0)
	for i in 5:
		await process_frame
	tracker.set_input("trigger", 0.0)
	await process_frame
	_check(spawner.last_solve.centre == "board", "grip_first: a dart taken without GRIP aims at the board centre")

	# --- touch (arc test scene): finger on the trigger = white arc, full press = dart + lock
	config.arc_mode = "touch"
	for i in 5:
		await process_frame
	_check(spawner.aim.is_empty() and spawner.held == null, "touch: finger off the trigger -> no arc")
	tracker.set_input("trigger_touch", true)
	for i in 30:
		await process_frame
	var t_spot: Vector3 = spawner.aim.get("point", Vector3.ZERO)
	_check(spawner.held == null and spawner.aim.get("hit", false), "touch: finger resting on the trigger -> white arc, no dart yet")
	tracker.set_input("trigger", 0.5)
	for i in 3:
		await process_frame
	_check(spawner.held == null, "touch: half press -> still aiming, no dart")
	tracker.set_input("trigger", 1.0)
	await process_frame
	_check(spawner.held != null and spawner.locked_target.get("locked", false) and spawner.locked_target.point.distance_to(t_spot) < 0.05,
			"touch: full press -> dart taken, the arc's spot locked (green)")
	tracker.set_input("trigger", 0.0)
	await process_frame
	_check(spawner.last_solve.centre == "locked" and spawner.locked_target.is_empty(), "touch: letting go throws towards the lock, then it is cleared")
	for i in 5:
		await process_frame
	_check(spawner.aim.get("hit", false), "touch: finger still on the trigger -> white arc again for the next dart")
	tracker.set_input("trigger_touch", false)
	for i in 3:
		await process_frame
	_check(spawner.aim.is_empty(), "touch: finger off -> arc gone")
	config.arc_mode = "hold"

	# --- room objects are solid: the arc ends on the front lamp
	var lamp: Node3D = main.get_node("Room/LightBox3")
	var to_lamp: Dictionary = Ballistics.aim_path(world, p0, _velocity_to(Ballistics, p0, lamp.global_position + Vector3(0, 0.5, 0.1)))
	_check(to_lamp.hit and to_lamp.point.distance_to(lamp.global_position + Vector3(0, 0.5, 0.1)) < 0.15,
			"room objects are solid: the arc ends on the front lamp")

	# --- the arc test scene
	main.queue_free()
	await process_frame
	var arc_scene: Node = load("res://scenes/arc_test.tscn").instantiate()
	root.add_child(arc_scene)
	for i in 10:
		await physics_frame
	var boards: Array = arc_scene.get_node("ArcTestSetup").find_children("*", "StaticBody3D", false, false)
	_check(boards.size() == 5 and config.show_fig1_overlay and config.assist_enabled and not config.use_centre_guide
			and config.hold_pitch == 65.0 and config.hold_yaw == -50.0,
			"arc test scene: 5 extra boards, arc + assist + overlay on, grip tilt 65 turn -50")
	var left_board: Vector3 = boards[0].global_position
	var to_left: Dictionary = Ballistics.aim_path(arc_scene.get_viewport().world_3d, p0, _velocity_to(Ballistics, p0, left_board))
	_check(to_left.hit and to_left.point.distance_to(left_board) < 0.05, "the arc ends on an extra board (%.0f mm off)" % (to_left.point.distance_to(left_board) * 1000))

	print("=== %s (%d failure%s) ===" % ["ALL PASSED" if _fails == 0 else "FAILED", _fails, "" if _fails == 1 else "s"])
	quit(0 if _fails == 0 else 1)


## A velocity at normal throw speed from p0 that ends at `target` (solved, for the tests).
func _velocity_to(Ballistics, p0: Vector3, target: Vector3) -> Vector3:
	var v: Vector3 = (target - p0).normalized() * config.NORMAL_THROW_SPEED
	for i in 30:
		var end: Vector3 = Ballistics.aim_path(world, p0, v).point
		v += (target - end) * 2.0
		v = v.normalized() * config.NORMAL_THROW_SPEED
	return v
