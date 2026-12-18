extends XROrigin3D

# XROrigin3D > XRCamera3D + Left/RightController.
# Grip pose: we use the "default" pose, which the action
# map binds to the controller's AIM pose on Quest. The dart grip (Config.GRIP_POINT,
# hold_pitch) and the velocity tuning (TIP_OFFSET, wrist_gain) were all tuned on the
# Quest with it; XR Tools also places the gloves for "default" the way they were tuned.
# Pose names are "default" / "aim" / "grip" / "palm", NOT the action names
# ("aim_pose", ...): an unknown name gets no tracking and the hands freeze.
const CONTROLLER_POSE := &"default"
const VALID_POSES: Array[StringName] = [&"default", &"aim", &"grip", &"palm"]

@onready var camera: XRCamera3D = $XRCamera3D
@onready var left_controller: XRController3D = $LeftController
@onready var right_controller: XRController3D = $RightController

var xr_interface: XRInterface


## Controller of the throwing hand (Config.dominant_hand).
## Safe to call from children's _ready (before this node's @onready vars are set).
func get_dominant_controller() -> XRController3D:
	return $LeftController if Config.dominant_hand == "left" else $RightController


## Controller of the non-throwing hand (assist toggle / reset buttons).
func get_off_controller() -> XRController3D:
	return $RightController if Config.dominant_hand == "left" else $LeftController


func _ready() -> void:
	# Tracked poses and the position lock move this tree every render frame,
	# not every physics tick, so physics interpolation must not smooth it.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF

	for c in [left_controller, right_controller]:
		if c.pose not in VALID_POSES:
			push_error("%s uses pose '%s', which does not exist: the hand will not track. Use one of %s"
					% [c.name, c.pose, VALID_POSES])
		elif c.pose != CONTROLLER_POSE:
			push_warning("%s uses pose '%s', expected '%s'" % [c.name, c.pose, CONTROLLER_POSE])

	xr_interface = XRServer.find_interface("OpenXR")
	if xr_interface and xr_interface.is_initialized():
		print("OpenXR initialized successfully")

		# Turn off v-sync! The headset paces frames.
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)

		# Change our main viewport to output to the HMD
		get_viewport().use_xr = true

		# fixed refresh rate, set once the session is running.
		xr_interface.session_begun.connect(_on_openxr_session_begun)
	else:
		print("OpenXR not initialized, please check if your headset is connected")
		print("Connecting XRSimulator")
		var xr_simulator_scene = load("res://addons/xr-simulator/XRSimulator.tscn")
		var xr_simulator = xr_simulator_scene.instantiate()
		add_child(xr_simulator)


func _on_openxr_session_begun() -> void:
	var rates: Array = xr_interface.get_available_display_refresh_rates()
	if rates.has(Config.TARGET_REFRESH_RATE):
		xr_interface.display_refresh_rate = Config.TARGET_REFRESH_RATE
	else:
		push_warning("Refresh rate %s Hz not available, have %s" % [Config.TARGET_REFRESH_RATE, rates])
	print("Display refresh rate: ", xr_interface.display_refresh_rate, " Hz")
