# scripts/study/study_controller.gd
# Runs the user study (design: docs/user_study_design.md):
#   name (VR keyboard) -> VR and darts experience (1-10) -> grip fitting (throw freely,
#   off-hand stick changes the dart's tilt and turn, kept for the whole study) ->
#   3 comparisons. Each configuration: 3 tries to get used to it, then straight on to
#   5 darts that count, then 3 questions (1-5). Each comparison ends with a preference
#   question. Darts are cleared after the tries and after each block. The end screen has
#   a "Next participant" button that starts again from the name.
# Order is balanced by participant number (odd/even for 2 options, Latin square for 3).
# Data: StudyRecorder (user://study/). PC key F12 skips the current series (testing only).
class_name StudyController
extends Node

@export var rig: XROrigin3D
@export var spawner: DartSpawner
@export var scorer: TargetScorer
@export var logger: ThrowLogger
@export var panel: StudyPanel
@export var pointer: StudyPointer
@export var status_label: Label3D
## false = don't start by itself (tests call run()).
@export var autostart := true
## Only this comparison ("assist", "trajectory" or "velocity"), "" = all three.
@export var only_comparison := ""

const TRIES := 3                 # warm-up throws per configuration, not asked about
const THROWS_PER_BLOCK := 5      # throws that count
const PAUSE_AFTER_SERIES := 1.2  # s, to see where the last dart landed
const CLEAR_TRIES_AFTER := 0.4   # s after the last try lands

## Grip fitting starts here (recommended); the participant changes it with the stick.
const GRIP_START := {"hold_pitch": 65.0, "hold_yaw": -60.0}
const GRIP_STEP := 5.0           # deg per stick push
const PITCH_RANGE := Vector2(5, 85)
const YAW_RANGE := Vector2(-80, 80)

## Every block starts from this; a comparison changes one thing. The grip (hold_pitch,
## hold_yaw) is the participant's own, chosen in the grip fitting.
const BASELINE := {
	"assist_enabled": false,
	"assist_to_aim": false,          # assist towards the board centre (paper)
	"assist_factor": 0.5,
	"assist_cutoff_radius": 0.30,
	"keep_speed": true,
	"release_threshold": 0.85,
	"use_tip_velocity": true,
	"wrist_gain": 2.0,
	"use_peak_velocity": true,
	"use_arm_direction": true,
	"use_frame_clock": true,
	"use_dart_grip": true,
	"show_trajectory": true,
	"use_centre_guide": true,
	"arc_mode": "hold",
	"target_lock_enabled": false,
}

const COMPARISONS := [
	{"id": "assist", "options": [
		{"condition": "assist_on", "set": {"assist_enabled": true}},
		{"condition": "assist_off", "set": {"assist_enabled": false}}]},
	{"id": "trajectory", "options": [
		{"condition": "no_trajectory", "set": {"show_trajectory": false}},
		{"condition": "centre_guide", "set": {"use_centre_guide": true}},
		{"condition": "predicted_arc", "set": {"use_centre_guide": false, "target_lock_enabled": true, "arc_mode": "touch"}}]},
	{"id": "velocity", "options": [
		{"condition": "peak_velocity", "set": {"use_peak_velocity": true}},
		{"condition": "average_velocity", "set": {"use_peak_velocity": false}}]},
]

const PROFILE := [
	["vr_experience", "How much experience do you have with virtual reality?", "none", "a lot"],
	["darts_experience", "How much experience do you have with darts?", "none", "a lot"],
]

const QUESTIONS := [
	["aim", "How well could you hit where you aimed?", "not at all", "very well"],
	["natural", "How natural did the throw feel, compared to real darts?", "not at all", "like real darts"],
	["help", "Did the game help you aim better?", "not at all", "a lot"],
]

## Shown (with free throwing) before the tries of the predicted arc configuration.
const ARC_HELP := "Finger on the trigger, no press:\nWHITE line = where the dart lands.\nPull back more = longer throw.\nPress: take the dart, the spot locks (GREEN).\nLet go to throw."

const LATIN_3 := [[0, 1, 2], [1, 2, 0], [2, 0, 1], [0, 2, 1], [2, 1, 0], [1, 0, 2]]

signal series_done

var recorder := StudyRecorder.new()
var participant := 0
var plan: Array = []          # comparisons in order, each {id, blocks: [...]}
var block := {}               # the block being thrown
var grip := GRIP_START.duplicate()
var state := "idle"           # idle, panel, fitting, practice, throwing, waiting, done
var phase := "-"              # fitting, practice, tries, test
var goal := 0                 # throws to count in this series
var counted := 0              # throws that count (drops don't)
var _enable_when_let_go := false
var _stick_held := false


func _ready() -> void:
	Config.study_mode = true
	Config.show_fig1_overlay = false
	spawner.enabled = false
	status_label.text = ""
	Events.dart_released.connect(_on_dart_released)
	logger.context = _throw_cells
	if autostart:
		run.call_deferred()


## Blocks for this participant, balanced by participant number.
static func make_plan(number: int, only := "") -> Array:
	var out := []
	var n := 1
	for ci in COMPARISONS.size():
		var comp: Dictionary = COMPARISONS[ci]
		if only != "" and comp.id != only:
			continue
		var options: Array = comp.options
		var order: Array
		if options.size() == 2:
			order = [0, 1] if number % 2 == 1 else [1, 0]
		else:
			order = LATIN_3[(number - 1) % LATIN_3.size()]
		var blocks := []
		for k in order.size():
			var opt: Dictionary = options[order[k]]
			var settings := BASELINE.duplicate()
			settings.merge(opt.set, true)
			# "part.config" (1.1, 1.2, 2.1 ...): shown on every screen and over the board, so
			# participants can name it in the final questionnaire. Which setting it was
			# (shuffled per participant) is in the session file and every log row.
			blocks.append({"comparison": comp.id, "block": n, "configuration": "%d.%d" % [ci + 1, k + 1],
					"condition": opt.condition, "settings": settings})
			n += 1
		out.append({"id": comp.id, "blocks": blocks})
	return out


func run() -> void:
	participant = StudyRecorder.next_number()
	plan = make_plan(participant, only_comparison)
	var name := await ask_name()
	var flat := []
	for comp in plan:
		flat.append_array(comp.blocks)
	recorder.start(participant, name, flat, logger)
	recorder.session.tries_per_block = TRIES
	recorder.session.throws_per_block = THROWS_PER_BLOCK
	recorder.session.study = "only_" + only_comparison if only_comparison != "" else "main"

	recorder.session.profile = {}
	for q in PROFILE:
		var answer := await ask("About you", q[1], [_scale_row(10, 0.085)], [q[2], q[3]])
		recorder.answer("profile", 0, "-", "-", q[0], answer)
		recorder.session.profile[q[0]] = answer.to_int()
	recorder.save_session()

	await ask("Welcome, %s!" % name,
			"Pull the trigger to grab a dart, swing your arm and let go of the trigger to throw.\n\nFirst, let's find the way you like to hold the dart.",
			[[["go", "Start", 0.3]]])
	await fit_grip()

	for c in plan.size():
		var comp: Dictionary = plan[c]
		for b in comp.blocks:
			var first := "First practise with it as long as you like, then %d tries" % TRIES \
					if b.condition == "predicted_arc" else "%d tries to get used to it" % TRIES
			await ask("Part %d of %d  -  Config %s" % [c + 1, plan.size(), b.configuration],
					"Config %s  (%d of %d in this part)\nRemember the number: the questionnaire at the end asks about it.\n\n%s, then %d darts that count." % [
						b.configuration, comp.blocks.find(b) + 1, comp.blocks.size(), first, THROWS_PER_BLOCK],
					[[["go", "Ready", 0.3]]])
			await play_block(b)
			for q in QUESTIONS.size():
				var question: Array = QUESTIONS[q]
				var answer := await ask("Config %s  -  question %d of %d" % [b.configuration, q + 1, QUESTIONS.size()],
						question[1], [_scale_row(5, 0.16)], [question[2], question[3]])
				recorder.answer(comp.id, b.block, b.configuration, b.condition, question[0], answer)
		await ask_preference(comp)

	recorder.finish()
	state = "done"
	panel.show_screen("All done", "Thank you for taking part!\nYou can take off the headset now.",
			[[["next", "Next participant", 0.5]]])
	await panel.pressed
	recorder = StudyRecorder.new()
	run()


## Free throwing while the off-hand stick changes the grip. Ends with "I'm happy with it"
## (off-hand laser only, so the click can't grab a dart).
func fit_grip() -> void:
	block = {"comparison": "grip_fitting", "block": 0, "configuration": "-", "condition": "fitting"}
	for key in BASELINE:
		Config.set(key, BASELINE[key])
	grip = GRIP_START.duplicate()
	_apply_grip()
	Events.board_reset_requested.emit()
	panel.place_side(Config.dominant_hand == "right")
	pointer.only_hand = _off_hand().name
	_show_grip_panel()
	phase = "fitting"
	state = "fitting"
	_enable_when_let_go = true
	await panel.pressed
	spawner.enabled = false
	pointer.only_hand = ""
	panel.place_front()
	recorder.answer("grip_fitting", 0, "-", "-", "grip_pitch", str(int(grip.hold_pitch)))
	recorder.answer("grip_fitting", 0, "-", "-", "grip_yaw", str(int(grip.hold_yaw)))
	recorder.session.grip = grip.duplicate()
	recorder.save_session()
	Events.board_reset_requested.emit()


func _show_grip_panel() -> void:
	panel.show_screen("Find your grip",
			"Throw as much as you like.\nLeft stick up / down: tilt the dart.\nLeft stick left / right: turn its point.\n\nTilt %d°   turn %+d°" % [grip.hold_pitch, grip.hold_yaw],
			[[["done", "I'm happy with it", 0.5]]])


func _apply_grip() -> void:
	Config.hold_pitch = grip.hold_pitch
	Config.hold_yaw = grip.hold_yaw


## One configuration: TRIES warm-up throws, then straight on to THROWS_PER_BLOCK that count
## (darts stay available all the time; the tries' darts are cleared once the last one has
## landed). Returns once the last counted dart has landed.
func play_block(b: Dictionary) -> void:
	block = b
	for key in b.settings:
		Config.set(key, b.settings[key])
	_apply_grip()
	Events.board_reset_requested.emit()
	if b.condition == "predicted_arc":
		await practice_arc()
	panel.hide()
	phase = "tries"
	goal = TRIES
	counted = 0
	_update_status()
	state = "throwing"
	_enable_when_let_go = true   # no dart from the trigger pull that pressed "Ready"
	await series_done
	await get_tree().create_timer(PAUSE_AFTER_SERIES).timeout
	status_label.text = ""
	Events.board_reset_requested.emit()


## Tries done: the next dart already counts. Clear the tries' darts once they have landed.
func _start_counted_darts() -> void:
	phase = "test"
	goal = THROWS_PER_BLOCK
	counted = 0
	_update_status()
	while state == "throwing" and not scorer.flying.is_empty():
		await get_tree().process_frame
	await get_tree().create_timer(CLEAR_TRIES_AFTER).timeout
	# only if no counted dart has been thrown yet (a reset keeps the dart in the hand)
	if state == "throwing" and counted == 0 and scorer.flying.is_empty():
		Events.board_reset_requested.emit()


## Before the predicted arc tries: how the arc and the GRIP lock work, with free throwing
## (nothing logged as counted). Ends with "I'm ready" (off-hand laser only).
func practice_arc() -> void:
	phase = "practice"
	state = "practice"
	counted = 0
	panel.place_side(Config.dominant_hand == "right")
	pointer.only_hand = _off_hand().name
	panel.show_screen("The predicted arc", ARC_HELP, [[["ready", "I'm ready", 0.4]]])
	_enable_when_let_go = true
	await panel.pressed
	spawner.enabled = false
	pointer.only_hand = ""
	panel.place_front()
	Events.board_reset_requested.emit()


func ask_name() -> String:
	var text := ""
	var rows := []
	for line in ["QWERTYUIOP", "ASDFGHJKL", "ZXCVBNM"]:
		var row := []
		for ch in line:
			row.append([ch, ch, 0.085])
		rows.append(row)
	rows[2].append(["DEL", "DEL", 0.16])
	rows.append([["SPACE", "space", 0.4], ["OK", "OK", 0.25]])
	while true:
		var key := await ask("Please type your name", text + "_", rows)
		if key == "OK":
			if text.strip_edges() != "":
				return text.strip_edges()
		elif key == "DEL":
			text = text.substr(0, text.length() - 1)
		elif key == "SPACE":
			text += " "
		elif text.length() < 24:
			text += key if text == "" or text.ends_with(" ") else key.to_lower()
	return text


func ask_preference(comp: Dictionary) -> void:
	var n: int = comp.blocks.size()
	var options := []
	for b in comp.blocks:
		options.append([b.configuration, "Config %s" % b.configuration, 0.3 if n == 2 else 0.32])
	var cond := func(id: String) -> String:
		for b in comp.blocks:
			if b.configuration == id:
				return b.condition
		return "none"
	if n == 2:
		options.append(["none", "No preference", 0.38])
		var pick := await ask("Part done", "Which configuration did you prefer?", [options])
		recorder.answer(comp.id, -1, pick, cond.call(pick), "prefer", pick)
	else:
		var best := await ask("Part done", "Which configuration did you like MOST?", [options])
		recorder.answer(comp.id, -1, best, cond.call(best), "like_most", best)
		var worst := await ask("Part done", "Which configuration did you like LEAST?", [options])
		recorder.answer(comp.id, -1, worst, cond.call(worst), "like_least", worst)


func ask(title: String, body: String, rows: Array, anchors := ["", ""]) -> String:
	state = "panel"
	spawner.enabled = false
	panel.show_screen(title, body, rows, anchors)
	var id: String = await panel.pressed
	return id


func _scale_row(top: int, width: float) -> Array:
	var row := []
	for v in range(1, top + 1):
		row.append([str(v), str(v), width])
	return row


func _off_hand() -> XRController3D:
	return rig.get_node("LeftController" if Config.dominant_hand == "right" else "RightController")


func _process(_delta: float) -> void:
	if state != "throwing" and state != "fitting" and state != "practice":
		return
	if _enable_when_let_go:
		var still_pressed := false
		for n in ["LeftController", "RightController"]:
			if (rig.get_node(n) as XRController3D).get_float(Config.TRIGGER_ACTION) > 0.4:
				still_pressed = true
		if not still_pressed:
			_enable_when_let_go = false
			spawner.enabled = true
	if state == "fitting":
		_read_grip_stick()
	elif phase == "test" and counted >= goal and scorer.flying.is_empty() and spawner.held == null:
		state = "waiting"
		series_done.emit()


## One GRIP_STEP per stick push; let the stick come back before the next one.
func _read_grip_stick() -> void:
	var stick := _off_hand().get_vector2(&"primary")
	if _stick_held:
		if stick.length() < 0.3:
			_stick_held = false
		return
	if stick.length() < 0.7:
		return
	_stick_held = true
	if absf(stick.y) > absf(stick.x):
		# stick up = point the dart more up = less tilt down
		grip.hold_pitch = clampf(grip.hold_pitch - signf(stick.y) * GRIP_STEP, PITCH_RANGE.x, PITCH_RANGE.y)
	else:
		grip.hold_yaw = clampf(grip.hold_yaw + signf(stick.x) * GRIP_STEP, YAW_RANGE.x, YAW_RANGE.y)
	_apply_grip()
	_show_grip_panel()


func _on_dart_released(_p0, v_raw: Vector3, _v, _p_pred, _p_assisted, _assisted) -> void:
	if state != "throwing" or not _counts(v_raw):
		return
	counted += 1
	if phase == "tries" and counted >= goal:
		_start_counted_darts.call_deferred()   # deferred: the log row of this try is written first
		return
	if counted >= goal:
		spawner.enabled = false
	_update_status()


func _counts(v_raw: Vector3) -> bool:
	return v_raw.length() >= spawner.DROP_SPEED   # slower = dropped by accident


func _throw_cells(v_raw: Vector3) -> Array:
	var ok := state == "throwing" and _counts(v_raw)
	return recorder.throw_cells(block.get("comparison", "-"), block.get("block", -1),
			block.get("configuration", "-"), block.get("condition", "-"), phase,
			counted + 1 if ok else counted, ok, int(grip.hold_pitch), int(grip.hold_yaw))


func _update_status() -> void:
	var config := "Config %s\n" % block.get("configuration", "-")
	if phase == "test" and counted == 0:
		status_label.text = config + "Now %d that count!\nDart 1 / %d" % [goal, goal]
		return
	var what := "Try" if phase == "tries" else "Dart"
	status_label.text = config + "%s %d / %d" % [what, mini(counted + 1, goal), goal]


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_pressed() and not event.is_echo() and event.keycode == KEY_F12 and state == "throwing":
		# experimenter: skip the rest of the tries / of the counted darts
		if phase == "tries":
			_start_counted_darts()
		else:
			counted = goal
