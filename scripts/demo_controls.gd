extends Node

# Other hand: X = assist on/off, Y = reset board, stick click = cutoff,
# menu = Fig. 1 overlay, grip = dart tilt, trigger = release pressure,
# stick left / right = turn the dart point left / right, stick up / down = point up / down.
# Throwing hand: A = peak/average speed, B = wrist gain, stick click = tip/grip.
# PC: F1 assist, F2 peak/average, F3 cutoff, F4 reset, F5 tip/grip, F6 arm direction, F7 wrist gain, F8 aim guide, F9 dart tilt, F10 release pressure,
# , and . turn the dart point left / right, ] and [ point up / down, H hide HUD, O overlay.

@export var rig: XROrigin3D

var _other_hand: XRController3D
var _stick_held := false


func _ready() -> void:
	var hand_name := "LeftController" if Config.dominant_hand == "right" else "RightController"
	var hand: XRController3D = rig.get_node(hand_name)
	hand.button_pressed.connect(_on_button)
	_other_hand = hand
	var throw_name := "RightController" if Config.dominant_hand == "right" else "LeftController"
	var throw_hand: XRController3D = rig.get_node(throw_name)
	throw_hand.button_pressed.connect(_on_throw_hand_button)


# one 5 deg step per stick push; let the stick come back before the next one
func _process(_delta: float) -> void:
	var stick := _other_hand.get_vector2(&"primary")
	if not _stick_held and absf(stick.x) > 0.7:
		_stick_held = true
		Config.turn_dart(1 if stick.x > 0 else -1)
	elif not _stick_held and absf(stick.y) > 0.7:
		_stick_held = true
		Config.tilt_dart(1 if stick.y > 0 else -1)
	elif stick.length() < 0.3:
		_stick_held = false


func _on_button(button: String) -> void:
	match button:
		"ax_button": toggle_assist()
		"by_button": Events.board_reset_requested.emit()
		"primary_click": next_cutoff()
		"menu_button": Config.show_fig1_overlay = not Config.show_fig1_overlay
		"grip_click": Config.next_hold_pitch()
		"trigger_click": Config.next_release_threshold()


func _on_throw_hand_button(button: String) -> void:
	match button:
		"ax_button": toggle_peak()
		"by_button": Config.next_wrist_gain()
		"primary_click": toggle_tip()


func toggle_assist() -> void:
	Config.assist_enabled = not Config.assist_enabled
	Events.assist_toggled.emit(Config.assist_enabled)


func next_cutoff() -> void:
	var i := Config.CUTOFF_OPTIONS.find(Config.assist_cutoff_radius)
	Config.assist_cutoff_radius = Config.CUTOFF_OPTIONS[(i + 1) % Config.CUTOFF_OPTIONS.size()]
	print("cutoff = ", Config.assist_cutoff_radius)


func toggle_peak() -> void:
	Config.use_peak_velocity = not Config.use_peak_velocity
	print("peak velocity = ", Config.use_peak_velocity)


func toggle_arm() -> void:
	Config.use_arm_direction = not Config.use_arm_direction
	print("arm direction = ", Config.use_arm_direction)


func toggle_tip() -> void:
	Config.use_tip_velocity = not Config.use_tip_velocity
	print("tip velocity = ", Config.use_tip_velocity)


func _unhandled_key_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	match event.keycode:
		KEY_F1: toggle_assist()
		KEY_F2: toggle_peak()
		KEY_F3: next_cutoff()
		KEY_F4: Events.board_reset_requested.emit()
		KEY_F5: toggle_tip()
		KEY_F6: toggle_arm()
		KEY_F7: Config.next_wrist_gain()
		KEY_F8: Config.use_centre_guide = not Config.use_centre_guide
		KEY_F9: Config.next_hold_pitch()
		KEY_F10: Config.next_release_threshold()
		KEY_COMMA: Config.turn_dart(-1)
		KEY_PERIOD: Config.turn_dart(1)
		KEY_BRACKETRIGHT: Config.tilt_dart(1)
		KEY_BRACKETLEFT: Config.tilt_dart(-1)
		KEY_H: Config.show_hud = not Config.show_hud
		KEY_O: Config.show_fig1_overlay = not Config.show_fig1_overlay
