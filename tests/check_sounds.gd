# tests/check_sounds.gd
# godot --headless --xr-mode off --path . -s res://tests/check_sounds.gd
# The Sounds autoload: music plays, a throw / bullseye / miss each start their sounds,
# hits don't repeat the same clip twice in a row, drops are silent, the PosterPeyman poster
# easter egg works, the music loops with a crossfade.
extends SceneTree

var _fails := 0


func _check(ok: bool, what: String) -> void:
	print(("  PASS  " if ok else "  FAIL  ") + what)
	if not ok:
		_fails += 1


func _initialize() -> void:
	var sounds = root.get_node("Sounds")
	var events = root.get_node("Events")
	var config = root.get_node("Config")
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	print("=== sound checks ===")
	_check(sounds._music[0].playing, "background music plays")
	_check(sounds.MUSIC.get_length() > 250, "music piece is %.0f s long" % sounds.MUSIC.get_length())

	var before: int = sounds.get_child_count()
	events.dart_released.emit(Vector3(0, 1.6, 0), Vector3(0, 1, -8), Vector3(0, 1, -8), Vector3.ZERO, Vector3.ZERO, false)
	await process_frame
	var fly = sounds.get_child(sounds.get_child_count() - 1)
	_check(sounds.get_child_count() == before + 1 and fly.stream == sounds.FLYING, "a throw plays the flying sound")
	_check(fly.pitch_scale > 0.6 and fly.pitch_scale < 1.6, "flying sound stretched to the flight (pitch %.2f)" % fly.pitch_scale)

	before = sounds.get_child_count()
	events.dart_released.emit(Vector3(0, 1.6, 0), Vector3(0, -0.2, 0), Vector3(0, -0.2, 0), Vector3.ZERO, Vector3.ZERO, false)
	await process_frame
	_check(sounds.get_child_count() == before, "a drop makes no flying sound")

	before = sounds.get_child_count()
	events.target_hit.emit(config.target_xform.origin, 0.02, 0, 3)
	await process_frame
	_check(sounds.get_child_count() == before + 2, "bullseye: hit sound + chime")

	before = sounds.get_child_count()
	events.target_hit.emit(config.target_xform.origin, 0.25, 2, 1)
	await process_frame
	_check(sounds.get_child_count() == before + 1, "outer ring: only the hit sound")

	var repeats := 0
	var last = null
	for i in 40:
		var s = sounds._next_hit()
		if s == last:
			repeats += 1
		last = s
	_check(repeats == 0, "hit sounds never repeat twice in a row")

	before = sounds.get_child_count()
	events.dart_missed.emit(Vector3(0, 0, -1), "floor")
	await process_frame
	var thud = sounds.get_child(sounds.get_child_count() - 1)
	_check(sounds.get_child_count() == before + 1 and thud.pitch_scale < 0.75, "a miss plays a lower thud")

	# easter egg: a dart thrown at the PosterPeyman poster sticks in it and Peyman says ouch
	var scorer = main.get_node("TargetScorer")
	var dart: RigidBody3D = main.get_node("PlayerRig/DartSpawner").dart_scene.instantiate()
	main.add_child(dart)
	dart.global_position = Vector3(-0.85, 1.45, 1.6)
	dart.linear_velocity = Vector3(0, 0.6, 8)
	scorer._held = dart
	events.dart_released.emit(dart.global_position, dart.linear_velocity, dart.linear_velocity, Vector3.ZERO, Vector3.ZERO, false)
	var hurt := 0
	for i in 40:
		await physics_frame
		for c in sounds.get_children():
			if c is AudioStreamPlayer3D and c.stream == sounds.HURT:
				hurt = 1
	_check(hurt == 1, "dart in the PosterPeyman poster: Peyman says ouch")
	_check(dart.freeze and dart.global_position.z > 2.7 and dart.global_position.z < 2.96,
			"the dart sticks in the poster (z %.2f)" % dart.global_position.z)

	# near the end of the piece the other player fades in, then takes over
	var first = sounds._current
	sounds._music[first].seek(sounds.MUSIC.get_length() - 4.5)
	var t0 := Time.get_ticks_msec()
	while not sounds._fading and Time.get_ticks_msec() - t0 < 3000:
		await process_frame
	_check(sounds._fading and sounds._music[1 - first].playing, "music crossfades into itself near the end")
	t0 = Time.get_ticks_msec()
	while sounds._fading and Time.get_ticks_msec() - t0 < 8000:
		await process_frame
	_check(sounds._current == 1 - first and not sounds._music[first].playing
			and is_equal_approx(sounds._music[sounds._current].volume_db, sounds.MUSIC_DB), "loop handed over at full volume")

	config.music_on = false
	await process_frame
	_check(not sounds._music[0].playing and not sounds._music[1].playing, "music can be switched off")

	print("=== %s (%d failure%s) ===" % ["ALL PASSED" if _fails == 0 else "FAILED", _fails, "" if _fails == 1 else "s"])
	quit(0 if _fails == 0 else 1)
