# tests/check_user_study.gd
# Runs a whole user study in scenes/user_study.tscn with the XR simulator, no headset:
#   godot --headless --xr-mode off --path . -s res://tests/check_user_study.gd
# Types a name, answers the profile (one answer with the real laser + trigger), fits the
# grip with the stick, throws every block (tries + counted, plus drops), answers every
# panel and checks the saved files.
# Exits 0 if every check passes, 1 otherwise. Removes its own files afterwards.
extends SceneTree

var _fails := 0
var main: Node
var rig: XROrigin3D
var ctl: Node
var panel: Node
var spawner: Node
var Study: GDScript      # study_controller.gd (loaded at runtime: it needs the autoloads)
var Recorder: GDScript   # study_recorder.gd
var config: Node
var hand: XRController3D


func _initialize() -> void:
	config = root.get_node("Config")
	Study = load("res://scripts/study/study_controller.gd")
	Recorder = load("res://scripts/study/study_recorder.gd")
	var counter_before := ""
	if FileAccess.file_exists(Recorder.COUNTER):
		counter_before = FileAccess.get_file_as_string(Recorder.COUNTER)

	main = load("res://scenes/user_study.tscn").instantiate()
	ctl = main.get_node("StudyController")
	ctl.autostart = false
	root.add_child(main)
	rig = main.get_node("PlayerRig")
	panel = main.get_node("StudyPanel")
	spawner = rig.get_node("DartSpawner")
	hand = rig.get_node("RightController")
	hand.position = Vector3(0.25, 1.4, -0.2)
	await _frames(10)

	print("=== user study checks ===")
	_check(config.study_mode and not main.get_node("DebugLabel").visible and not main.has_node("DemoControls"),
			"study mode: debug text hidden, demo buttons removed")
	_check(not main.get_node("DemoHUD/AssistBadge").visible, "scoreboard hides the ASSIST ON/OFF badge")
	_check(_balanced(), "block order is balanced between odd and even participants")
	var only: Array = Study.make_plan(1, "assist")
	_check(only.size() == 1 and only[0].blocks.size() == 2 and not only[0].blocks[0].settings.assist_to_aim,
			"assist-only plan: 2 blocks, assist towards the board centre")

	ctl.run()
	await _until(func(): return panel.visible)
	_check(not spawner.enabled, "no darts while the name keyboard is open")
	for key in ["T", "E", "S", "T", "OK"]:
		panel.press(key)
		await _frames(2)
	_check(ctl.recorder.participant_name == "Test", "name typed on the keyboard: %s" % ctl.recorder.participant_name)

	# profile: VR and darts experience (the first one with the real laser + trigger)
	await _until(func(): return panel.visible and panel.buttons.size() == 10)
	_check(panel.buttons.size() == 10, "experience question has a 1-10 row")
	await _press_with_laser("7")
	await _until(func(): return panel.visible and panel.buttons.size() == 10)
	panel.press("3")
	await _frames(2)

	# grip fitting: throw freely, off-hand stick changes the grip
	panel.press("go")   # welcome
	await _until(func(): return ctl.state == "fitting")
	await _frames(3)
	_check(spawner.enabled and panel.visible and panel.position.x < -0.5,
			"grip fitting: darts allowed, panel moved to the left side")
	_check(config.hold_pitch == 65.0 and config.hold_yaw == -60.0, "grip starts at 65 deg tilt, -60 deg turn")
	_check(main.get_node("StudyPointer").only_hand == "LeftController", "only the off-hand laser works while fitting")
	await _stick(Vector2(0, 1))    # up: tilt 5 deg less
	await _stick(Vector2(-1, 0))   # left: turn 5 deg more to the left
	_check(config.hold_pitch == 60.0 and config.hold_yaw == -65.0,
			"stick changes the grip live (tilt %d, turn %d)" % [config.hold_pitch, config.hold_yaw])
	await _throw()
	await _drop()
	panel.press("done")
	await _frames(3)
	_check(not spawner.enabled and panel.position.x == 0.0, "grip chosen: darts locked, panel back in front")

	var first_test := true
	for comp in ctl.plan:
		for b in comp.blocks:
			await _until(func(): return panel.visible and ctl.state == "panel")
			panel.press("go")   # Ready
			if b.condition == "predicted_arc":
				await _until(func(): return ctl.state == "practice")
				await _frames(3)
				_check(ctl.phase == "practice" and panel.position.x != 0.0 and config.target_lock_enabled
						and config.arc_mode == "touch" and not config.show_fig1_overlay,
						"predicted arc: practice first (help at the side, trigger-touch arc + lock, no assist dots)")
				XRServer.get_tracker("right_hand").set_input("trigger_touch", true)
				await _frames(20)
				_check(spawner.held == null and not spawner.aim.is_empty(), "practice: finger on the trigger shows the white arc")
				await _throw()
				_check(ctl.counted == 0, "practice throws don't count")
				panel.press("ready")
			elif comp.id == "trajectory":
				_check(not config.target_lock_enabled and config.arc_mode == "hold", "%s: no arc lock" % b.condition)
			await _until(func(): return ctl.state == "throwing")
			await _frames(2)
			var ok = config.hold_pitch == 60.0 and config.hold_yaw == -65.0
			for key in b.settings:
				if config.get(key) != b.settings[key]:
					ok = false
			_check(ok, "block %d (%s, %s): settings + chosen grip applied" % [b.block, comp.id, b.condition])
			_check(ctl.phase == "tries" and ctl.status_label.text == "Config %s\nTry 1 / 3" % b.configuration,
					"starts with 3 tries, config number over the board (%s)" % ctl.status_label.text.replace("\n", " | "))
			for i in 3:
				await _throw()
			# no gap: right after the 3rd try's release the next dart already counts
			_check(ctl.phase == "test" and ctl.state == "throwing" and spawner.enabled
					and ctl.status_label.text.ends_with("Dart 1 / 5"),
					"straight on to the 5 that count (%s)" % ctl.status_label.text.replace("
", " | "))
			if first_test:
				# grab the next dart while the last try is still flying: it must survive the clear
				_trigger(1.0)
				await _frames(3)
				var grabbed = spawner.held != null
				await _until(func(): return ctl.scorer.darts.size() <= 1)
				await _frames(2)
				_check(grabbed and spawner.held != null and ctl.scorer.darts.size() == 1,
						"tries' darts cleared after landing, the dart in the hand stays")
				_trigger(0.0)   # let it fall: a drop, doesn't count
				await _frames(3)
			if first_test:
				first_test = false
				await _drop()
				_check(ctl.counted == 0, "an accidental drop does not count")
			for i in 5:
				await _throw()
			for q in Study.QUESTIONS.size():
				await _until(func(): return panel.visible and ctl.state == "panel")
				if b.condition == "predicted_arc" and q == 0:
					await _frames(5)
					_check(spawner.aim.is_empty(), "questions: finger on the trigger shows no arc")
					XRServer.get_tracker("right_hand").set_input("trigger_touch", false)
				panel.press(str(1 + (b.block + q) % 5))
				await _frames(2)
		await _until(func(): return panel.visible and ctl.state == "panel")
		panel.press(comp.blocks[0].configuration)
		await _frames(2)
		if comp.blocks.size() == 3:
			await _until(func(): return panel.visible)
			panel.press(comp.blocks[2].configuration)
			await _frames(2)

	await _until(func(): return ctl.state == "done")
	_check(ctl.state == "done", "study reaches the end screen")
	_check_files()
	var finished_prefix: String = ctl.recorder.prefix
	var number: int = ctl.participant
	panel.press("next")
	await _until(func(): return panel.visible and panel.buttons.any(func(x): return x.id == "OK"))
	_check(ctl.participant == number + 1 and panel.buttons.any(func(x): return x.id == "OK"),
			"'Next participant' starts a new study (participant %d, name keyboard)" % ctl.participant)

	# clean up: our files and the participant counter
	for suffix in ["_session.json", "_answers.csv", "_throws.csv"]:
		DirAccess.remove_absolute(finished_prefix + suffix)
	if counter_before == "":
		DirAccess.remove_absolute(Recorder.COUNTER)
	else:
		var f := FileAccess.open(Recorder.COUNTER, FileAccess.WRITE)
		f.store_string(counter_before)
		f = null
	print("=== %s (%d failure%s) ===" % ["ALL PASSED" if _fails == 0 else "FAILED", _fails, "" if _fails == 1 else "s"])
	quit(0 if _fails == 0 else 1)


func _check_files() -> void:
	var prefix: String = ctl.recorder.prefix
	var answers := FileAccess.get_file_as_string(prefix + "_answers.csv").strip_edges().split("
")
	# 2 profile + 2 grip + 7 blocks x 4 questions + 2 two-way preferences + 2 trajectory preferences
	_check(answers.size() - 1 == 2 + 2 + 7 * Study.QUESTIONS.size() + 2 + 2, "answers file: %d rows (expected 29)" % (answers.size() - 1))
	_check(answers[0] == Recorder.ANSWER_HEADER, "answers file header")
	_check(answers[1].ends_with(",profile,0,-,-,vr_experience,7"), "laser + trigger answer saved: " + answers[1])
	_check(answers[4].ends_with(",grip_yaw,-65"), "chosen grip saved: " + answers[4])
	var most := Array(answers).filter(func(r): return r.contains(",like_most,"))
	_check(most.size() == 1 and most[0].contains(",trajectory,-1,2.1,") and most[0].ends_with(",like_most,2.1")
			and Array(answers).any(func(r): return r.contains(",assist,1,1.1,") or r.contains(",assist,2,1.2,")),
			"configs saved as part.config (1.1, 2.1 ...): " + most[0])
	var throws := FileAccess.get_file_as_string(prefix + "_throws.csv").strip_edges().split("
")
	_check(throws.size() - 1 == 2 + 7 * 8 + 2 + 1, "throws file: %d rows (expected 61: 2 fitting + 7 x (3 + 5) + 2 drops + 1 practice)" % (throws.size() - 1))
	_check(Array(throws).any(func(r): return r.contains(",predicted_arc,practice,0,false,")), "the predicted arc practice throw is logged, not counted")
	_check(throws[0].begins_with(Recorder.THROW_HEADER), "throws file header has the study columns")
	_check(throws[1].contains(",grip_fitting,0,-,fitting,fitting,0,false,60,-65,"), "grip-fitting throws logged (not counted) with the grip")
	_check(throws[3].contains(",tries,1,true,") and throws[6].contains(",test,0,false,") and throws[8].contains(",test,1,true,"),
			"tries and counted darts are told apart in the log:\n" + "\n".join(throws.slice(1, 9)))
	var session: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(prefix + "_session.json"))
	_check(session.completed and session.name == "Test" and session.blocks.size() == 7
			and session.grip.hold_yaw == -65 and session.profile.darts_experience == 3,
			"session file: completed, 7 blocks, grip and profile saved")


# odd and even participants see the two options of each 2-way comparison in opposite order
func _balanced() -> bool:
	var a: Array = Study.make_plan(1)
	var b: Array = Study.make_plan(2)
	for c in a.size():
		if a[c].blocks.size() == 2 and a[c].blocks[0].condition != b[c].blocks[1].condition:
			return false
	var firsts := {}
	for n in range(1, 7):
		firsts[Study.make_plan(n)[1].blocks[0].condition] = true
	return firsts.size() == 3   # every trajectory option comes first for someone


func _throw() -> void:
	hand.position = Vector3(0.25, 1.4, -0.2)
	hand.rotation = Vector3.ZERO
	_trigger(1.0)
	await _frames(3)
	for i in 15:
		hand.position += Vector3(0, 0.01, -0.06)
		await process_frame
	_trigger(0.0)
	await _frames(3)
	hand.position = Vector3(0.25, 1.4, -0.2)


func _stick(v: Vector2) -> void:
	XRServer.get_tracker("left_hand").set_input("primary", v)
	await _frames(3)
	XRServer.get_tracker("left_hand").set_input("primary", Vector2.ZERO)
	await _frames(3)


func _drop() -> void:
	_trigger(1.0)
	await _frames(3)
	_trigger(0.0)
	await _frames(3)


func _press_with_laser(id: String) -> void:
	var rect: Rect2
	for b in panel.buttons:
		if b.id == id:
			rect = b.rect
	hand.look_at(panel.to_global(Vector3(rect.get_center().x, rect.get_center().y, 0)))
	await _frames(2)
	_trigger(1.0)
	await _frames(3)
	_check(spawner.held == null, "trigger on a panel does not grab a dart")
	_trigger(0.0)
	await _frames(3)
	hand.rotation = Vector3.ZERO


func _until(cond: Callable, max_frames := 3000) -> void:
	for i in max_frames:
		if cond.call():
			return
		await process_frame


func _check(ok: bool, what: String) -> void:
	print(("  PASS  " if ok else "  FAIL  ") + what)
	if not ok:
		_fails += 1


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _trigger(value: float) -> void:
	XRServer.get_tracker("right_hand").set_input("trigger", value)
