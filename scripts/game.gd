# scripts/game.gd  -  root of scenes/game.tscn, the final game (no study, no test settings).
# Play darts with the paper's aim assist. "How to play" shows at the start; the menu button on
# the other hand opens the menu at any time:
#   Aim assist     on / off
#   Show assist    on / off: after an assisted throw, red dot = where the throw was going,
#                  green dot = where the assist sent it (paper Fig. 1)
#   Aim line       Guide (green curve to the board centre, paper) / Arc (our predicted arc:
#                  finger on the trigger shows where the dart lands, pressing locks that spot)
#                  / Off
#   Adjust grip    the other hand's stick tilts and turns the dart in the hand (like the
#                  study's grip fitting), throwing allowed meanwhile
#   Restart score  clears the darts and the scoreboard
#   How to play    the start screen again
# Shortcuts on the other hand: X = assist on / off, Y = restart score, stick = grip.
# PC (desktop simulator): Esc = menu, F1 = assist, F4 = restart score.
# Everything else is fixed to the settings the user study used (SETTINGS).
class_name DartGame
extends Node3D

## The user study's baseline with the assist on, pulling towards the board centre (paper).
## A spot locked in Arc mode is still used.
const SETTINGS := {
	"assist_enabled": true,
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
	"arc_from_aim": true,
	"assist_to_aim": false,
	"show_fig1_overlay": false,
	"show_hud": true,
	"study_mode": false,
}
const GRIP_START := {"hold_pitch": 65.0, "hold_yaw": -60.0}   # the study's recommended start
const GRIP_STEP := 5.0           # deg per stick push
const PITCH_RANGE := Vector2(5, 85)
const YAW_RANGE := Vector2(-80, 80)
const AIM_LINES := ["guide", "arc", "off"]
const AIM_LINE_NAMES := {"guide": "Guide", "arc": "Arc", "off": "Off"}
const TOAST_TIME := 2.5          # s

@onready var rig: XROrigin3D = $PlayerRig
@onready var spawner: DartSpawner = $PlayerRig/DartSpawner
@onready var panel: StudyPanel = $MenuPanel
@onready var pointer: StudyPointer = $MenuPointer
@onready var toast: Label3D = $Toast

## "help", "menu", "grip" (side panel, throwing allowed) or "" (playing).
var screen := ""
var aim_line := "guide"
var _enable_when_let_go := false
var _stick_held := false
var _toast_left := 0.0


func _init() -> void:
	# Never draw the collision shapes (the blue lines of Debug > Visible Collision Shapes),
	# even in a debug build. Set before the room and the props enter the tree.
	(Engine.get_main_loop() as SceneTree).debug_collisions_hint = false


func _ready() -> void:
	for key in SETTINGS:
		Config.set(key, SETTINGS[key])
	Config.hold_pitch = GRIP_START.hold_pitch
	Config.hold_yaw = GRIP_START.hold_yaw
	set_aim_line("guide")
	_off_hand().button_pressed.connect(_on_off_hand_button)
	panel.pressed.connect(_on_panel)
	toast.text = ""
	show_help()


# --- Screens -------------------------------------------------------------------

func show_help() -> void:
	screen = "help"
	_open_front()
	var hand := _off_hand_name()
	panel.show_screen("How to play",
			"Squeeze the trigger: take a dart.\nSwing and let go: throw.\n\n" +
			"%s hand:   X  aim assist on / off\n" % hand +
			"Y  restart score      Stick  adjust your grip\nMenu button  menu and this help",
			[[["play", "Play", 0.4]]])


func open_menu() -> void:
	screen = "menu"
	_open_front()
	panel.show_screen("Menu",
			"Show assist:  red dot = your throw,\ngreen dot = where the assist sent it.",
			[[["assist", "Aim assist: %s" % _on_off(Config.assist_enabled), 0.5],
					["show", "Show assist: %s" % _on_off(Config.show_fig1_overlay), 0.5]],
			[["line", "Aim line: %s" % AIM_LINE_NAMES[aim_line], 0.5], ["grip", "Adjust grip", 0.5]],
			[["reset", "Restart score", 0.37], ["help", "How to play", 0.37], ["play", "Play", 0.24]]])


func open_grip() -> void:
	screen = "grip"
	panel.place_side(Config.dominant_hand == "right")
	pointer.only_hand = _off_hand().name   # the throwing hand's trigger takes darts
	_show_grip_panel()
	_enable_when_let_go = true


func play() -> void:
	screen = ""
	panel.hide()
	panel.place_front()
	pointer.only_hand = ""
	_enable_when_let_go = true   # no dart from the trigger pull that pressed the button


func _open_front() -> void:
	spawner.enabled = false   # the trigger presses buttons now (a held dart can still be thrown)
	_enable_when_let_go = false
	pointer.only_hand = ""
	panel.place_front()


func _show_grip_panel() -> void:
	panel.show_screen("Adjust grip",
			"Throw as much as you like.\n%s stick up / down: tilt the dart.\nLeft / right: turn its point.\n\nTilt %d°   turn %+d°" % [
					_off_hand_name(), Config.hold_pitch, Config.hold_yaw],
			[[["done", "Done", 0.4]]])


func _on_panel(id: String) -> void:
	match id:
		"play", "done": play()
		"help": show_help()
		"grip": open_grip()
		"assist":
			toggle_assist()
			open_menu()
		"show":
			Config.show_fig1_overlay = not Config.show_fig1_overlay
			open_menu()
		"line":
			set_aim_line(AIM_LINES[(AIM_LINES.find(aim_line) + 1) % AIM_LINES.size()])
			open_menu()
		"reset":
			restart_score()
			open_menu()


# --- Settings --------------------------------------------------------------------

func toggle_assist() -> void:
	Config.assist_enabled = not Config.assist_enabled
	Events.assist_toggled.emit(Config.assist_enabled)
	_toast("Aim assist " + _on_off(Config.assist_enabled))


func restart_score() -> void:
	Events.board_reset_requested.emit()
	_toast("Score restarted")


## "guide": green curve to the board centre (paper). "arc": white predicted arc while the
## finger rests on the trigger, pressing locks its spot (green). "off": no line.
func set_aim_line(mode: String) -> void:
	aim_line = mode
	Config.show_trajectory = mode != "off"
	Config.use_centre_guide = mode == "guide"
	Config.arc_mode = "touch" if mode == "arc" else "hold"
	Config.target_lock_enabled = mode == "arc"
	if mode == "arc":
		_toast("Finger on the trigger: white arc.\nPress: the spot locks (green). Let go: throw.", 5.0)


func change_grip(pitch_steps: int, yaw_steps: int) -> void:
	Config.hold_pitch = clampf(Config.hold_pitch - pitch_steps * GRIP_STEP, PITCH_RANGE.x, PITCH_RANGE.y)
	Config.hold_yaw = clampf(Config.hold_yaw + yaw_steps * GRIP_STEP, YAW_RANGE.x, YAW_RANGE.y)
	if screen == "grip":
		_show_grip_panel()
	else:
		_toast("Grip: tilt %d°   turn %+d°" % [Config.hold_pitch, Config.hold_yaw])


# --- Input -----------------------------------------------------------------------

func _on_off_hand_button(button: String) -> void:
	match button:
		"menu_button":
			if screen == "" or screen == "grip":
				open_menu()
			else:
				play()
		"ax_button": _toggle_assist_from_button()
		"by_button": restart_score()


func _toggle_assist_from_button() -> void:
	toggle_assist()
	if screen == "menu":
		open_menu()


func _process(delta: float) -> void:
	if _toast_left > 0.0:
		_toast_left -= delta
		if _toast_left <= 0.0:
			toast.text = ""
	if screen != "" and screen != "grip":
		return
	if _enable_when_let_go:
		var still_pressed := false
		for n in ["LeftController", "RightController"]:
			if (rig.get_node(n) as XRController3D).get_float(Config.TRIGGER_ACTION) > 0.4:
				still_pressed = true
		if not still_pressed:
			_enable_when_let_go = false
			spawner.enabled = true
	_read_grip_stick()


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
		change_grip(int(signf(stick.y)), 0)   # stick up = point the dart more up = less tilt
	else:
		change_grip(0, int(signf(stick.x)))


func _unhandled_key_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	match event.keycode:
		KEY_ESCAPE: _on_off_hand_button("menu_button")
		KEY_F1: _toggle_assist_from_button()
		KEY_F4: restart_score()


func _toast(text: String, seconds := TOAST_TIME) -> void:
	toast.text = text
	_toast_left = seconds


func _off_hand() -> XRController3D:
	return rig.get_node("LeftController" if Config.dominant_hand == "right" else "RightController")


func _off_hand_name() -> String:
	return "Left" if Config.dominant_hand == "right" else "Right"


static func _on_off(on: bool) -> String:
	return "ON" if on else "OFF"
