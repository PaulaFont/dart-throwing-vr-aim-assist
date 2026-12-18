# scripts/main.gd  -  root of scenes/main.tscn, the demo scene.
# The scene is assembled from parts that each do one job:
#   PlayerRig     XR origin, position lock, velocity tracker, DartSpawner (grab/throw)
#   TargetScorer  board hits, misses, scoring, dart cleanup
#   TrajectoryPreview, DartTrail, HitFeedback, Fig1Overlay, DemoHUD  feedback
#   ThrowLogger   one CSV row per throw
#   DemoControls  buttons and PC keys (list in demo_controls.gd)
# This script only adds the debug label and the desktop-simulator fallback.
extends Node3D

@onready var spawner: DartSpawner = $PlayerRig/DartSpawner
@onready var scorer: TargetScorer = $TargetScorer
@onready var label: Label3D = $DebugLabel

var last_throw := "-"


func _ready() -> void:
	var xr := XRServer.find_interface("OpenXR")
	if not (xr and xr.is_initialized()):
		# The desktop simulator reports no controller velocity, only positions.
		Config.velocity_method = Config.VelocityMethod.POSITION_DIFFERENCE
	Events.dart_released.connect(_on_dart_released)


func _on_dart_released(_p0, v_raw: Vector3, _v, _p_pred, _p_assisted, _assisted) -> void:
	var r := spawner.last_solve
	last_throw = "%s, %.0f mm off, %.2f m/s" % [r.get("reason", "?"), r.get("deviation", 0.0) * 1000,
			v_raw.length()]


func _process(_delta: float) -> void:
	var method := "A" if Config.velocity_method == Config.VelocityMethod.RUNTIME_AVERAGE else "B"
	var point := "grip"
	if Config.use_tip_velocity:
		point = "tip x%.1f" % Config.wrist_gain
	var speed := "peak" if Config.use_peak_velocity else "avg"
	if Config.use_arm_direction:
		speed += " + arm dir"
	if Config.use_dart_grip:
		speed += "\ndart tilt %.0f deg   turn %+.0f deg" % [Config.hold_pitch, Config.hold_yaw]
	speed += "   release %.0f%%" % (Config.release_threshold * 100)
	label.text = "assist %s   cutoff %.2f\nmethod %s   %s   %s\n%s\n%s\nFPS %d" % [
		"ON" if Config.assist_enabled else "OFF", Config.assist_cutoff_radius, method, point,
		speed, last_throw, scorer.last_result, Engine.get_frames_per_second()]
