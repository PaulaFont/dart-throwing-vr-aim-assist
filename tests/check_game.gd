# tests/check_game.gd
# Plays the final game scene (scenes/game.tscn) with the XR simulator, no headset:
#   godot --headless --xr-mode off --path . -s res://tests/check_game.gd
# How to play at the start, the menu (button and laser), assist and show-assist toggles,
# the three aim lines, grip from the stick, restart score, no collision shapes drawn.
# Exits 0 if every check passes, 1 otherwise.
extends SceneTree

var _fails := 0
var game: Node
var rig: XROrigin3D
var panel: Node
var spawner: Node
var hud: Node
var config: Node
var hand: XRController3D


func _initialize() -> void:
	config = root.get_node("Config")
	debug_collisions_hint = true   # as if "Visible Collision Shapes" were ticked in the editor
	game = load("res://scenes/game.tscn").instantiate()
	root.add_child(game)
	rig = game.get_node("PlayerRig")
	panel = game.get_node("MenuPanel")
	spawner = rig.get_node("DartSpawner")
	hud = game.get_node("DemoHUD")
	hand = rig.get_node("RightController")
	hand.position = Vector3(0.25, 1.4, -0.2)
	await _frames(10)

	print("=== final game checks ===")
	_check(not debug_collisions_hint, "collision shapes are never drawn (no blue lines)")
	_check(not game.has_node("DebugLabel") and not game.has_node("DemoControls")
			and not game.has_node("ThrowLogger") and not game.has_node("StudyController"),
			"no debug label, test keys, logger or study")
	_check(not hud.get_node("Wrist").visible and hud.get_node("AssistBadge").visible,
			"scoreboard: assist badge shown, velocity settings hidden")
	_check(panel.visible and game.screen == "help", "How to play shows at the start")
	_check(not spawner.enabled, "no darts while the help is open")
	_check(config.assist_enabled and not config.show_fig1_overlay and config.use_centre_guide,
			"starts with assist on, markers off, guide line")
	_check(not config.assist_to_aim, "assist pulls towards the board centre (paper)")
	_check(config.hold_pitch == 65.0 and config.hold_yaw == -60.0, "grip starts at tilt 65, turn -60")

	await _press_with_laser("play")
	_check(not panel.visible and game.screen == "", "Play closes the panel")
	await _frames(3)
	_check(spawner.enabled, "darts available after letting go of the trigger")
	await _throw()
	_check(hud.throws == 1, "a throw counts on the scoreboard")

	# shortcuts on the other hand
	await _button("ax_button")
	_check(not config.assist_enabled, "X turns the assist off")
	await _button("ax_button")
	_check(config.assist_enabled, "X turns it on again")
	await _button("by_button")
	_check(hud.throws == 0 and game.get_node("TargetScorer").darts.is_empty(), "Y restarts the score and clears the darts")
	await _stick(Vector2(0, 1))
	_check(config.hold_pitch == 60.0, "stick up tilts the dart up (65 -> 60)")
	await _stick(Vector2(1, 0))
	_check(config.hold_yaw == -55.0, "stick right turns the dart point right (-60 -> -55)")
	_check(game.toast.text.begins_with("Grip:"), "the new grip is shown above the board")

	# menu
	await _button("menu_button")
	_check(panel.visible and game.screen == "menu", "menu button opens the menu")
	_check(not spawner.enabled, "no darts while the menu is open")
	await _press_with_laser("assist")
	_check(not config.assist_enabled and _has_button_text("Aim assist: OFF"), "menu: assist off")
	panel.press("assist")
	await _frames(2)
	_check(config.assist_enabled, "menu: assist on")
	panel.press("show")
	await _frames(2)
	_check(config.show_fig1_overlay and _has_button_text("Show assist: ON"), "menu: show assist on")
	panel.press("line")
	await _frames(2)
	_check(not config.use_centre_guide and config.arc_mode == "touch" and config.target_lock_enabled
			and config.show_trajectory, "aim line: predicted arc (trigger touch)")
	panel.press("line")
	await _frames(2)
	_check(not config.show_trajectory and not config.target_lock_enabled, "aim line: off")
	panel.press("line")
	await _frames(2)
	_check(config.show_trajectory and config.use_centre_guide and config.arc_mode == "hold", "aim line: guide again")
	panel.press("help")
	await _frames(2)
	_check(game.screen == "help", "menu: How to play")
	panel.press("play")
	await _frames(3)
	await _button("menu_button")
	panel.press("grip")
	await _frames(3)
	_check(game.screen == "grip" and panel.visible and spawner.enabled, "Adjust grip: side panel, throwing allowed")
	await _stick(Vector2(0, -1))
	_check(config.hold_pitch == 65.0 and _body_has("Tilt 65°"), "grip panel shows the new tilt")
	await _throw()
	_check(hud.throws == 1, "can throw while adjusting the grip")
	panel.press("done")
	await _frames(3)
	_check(not panel.visible and game.screen == "", "Done goes back to playing")
	await _button("menu_button")
	panel.press("reset")
	await _frames(2)
	_check(hud.throws == 0, "menu: Restart score")
	await _button("menu_button")
	_check(game.screen == "", "menu button closes the menu")

	print("ALL PASSED" if _fails == 0 else "%d FAILED" % _fails)
	quit(1 if _fails > 0 else 0)


func _has_button_text(text: String) -> bool:
	for l in panel._content.get_children():
		if l is Label3D and l.text == text:
			return true
	return false


func _body_has(text: String) -> bool:
	for l in panel._content.get_children():
		if l is Label3D and text in l.text:
			return true
	return false


func _button(name: String) -> void:
	XRServer.get_tracker("left_hand").set_input(name, true)
	await _frames(2)
	XRServer.get_tracker("left_hand").set_input(name, false)
	await _frames(2)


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


func _check(ok: bool, what: String) -> void:
	print(("  PASS  " if ok else "  FAIL  ") + what)
	if not ok:
		_fails += 1


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _trigger(value: float) -> void:
	XRServer.get_tracker("right_hand").set_input("trigger", value)
