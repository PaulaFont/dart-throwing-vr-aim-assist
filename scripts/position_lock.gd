# scripts/position_lock.gd
# throw-line calibration + position lock. Child of the PlayerRig (XROrigin3D).
#
# Calibration: once tracking is stable, shift the origin so the headset is above
# the toe line (world x = 0, z = Config.THROW_LINE_Z). Done again when the user
# recentres the view on the Quest.
#
# Lock: the head may lean up to Config.LEAN_ALLOWANCE in x and z from that point.
# Past it, the origin is shifted back by the overshoot, so the head stays on the
# edge of the allowed box: walking toward (or away from) the board does nothing,
# natural leaning still works. Only the origin's position changes (never its
# rotation or height), and there is no joystick or teleport movement.
#
# VelocityTracker keeps its history in origin-local space, so these
# shifts never show up as hand velocity.
class_name PositionLock
extends Node

signal calibrated(shift: Vector3)

## The XROrigin3D to move. Defaults to the parent.
@export var rig: XROrigin3D
@export var lock_enabled := true

var is_calibrated := false

var _camera: XRCamera3D
var _stable_time := 0.0


func _ready() -> void:
	if rig == null:
		rig = get_parent() as XROrigin3D
	assert(rig != null, "PositionLock needs an XROrigin3D")
	for child in rig.get_children():
		if child is XRCamera3D:
			_camera = child
	assert(_camera != null, "PositionLock needs an XRCamera3D under the rig")

	# Run before the spawner, tracker and preview so they see the final rig position.
	process_priority = -100

	var xr := XRServer.find_interface("OpenXR")
	if xr and xr.has_signal("pose_recentered"):
		xr.pose_recentered.connect(_on_pose_recentered)


func _process(delta: float) -> void:
	if not is_calibrated:
		if _head_is_tracked():
			_stable_time += delta
			if _stable_time >= Config.CALIBRATION_DELAY:
				calibrate()
		else:
			_stable_time = 0.0
		return

	if lock_enabled:
		_apply_lock()


## Shift the origin so the headset is above the toe line. Safe to call any time.
func calibrate() -> void:
	var offset := head_offset()
	var shift := Vector3(-offset.x, 0.0, -offset.y)
	rig.global_position += shift
	is_calibrated = true
	print("PositionLock: calibrated, origin shifted by ", shift)
	calibrated.emit(shift)


## Head position relative to the calibration point (x = sideways, y = toward the
## board is negative), in metres, world space.
func head_offset() -> Vector2:
	var head := _camera.global_position
	return Vector2(head.x - _anchor().x, head.z - _anchor().y)


func _apply_lock() -> void:
	var offset := head_offset()
	var lean := Config.LEAN_ALLOWANCE
	var clamped := Vector2(clampf(offset.x, -lean, lean), clampf(offset.y, -lean, lean))
	var overshoot := offset - clamped
	if overshoot != Vector2.ZERO:
		rig.global_position -= Vector3(overshoot.x, 0.0, overshoot.y)


func _anchor() -> Vector2:
	return Vector2(0.0, Config.THROW_LINE_Z)


func _head_is_tracked() -> bool:
	var head := XRServer.get_tracker(&"head") as XRPositionalTracker
	if head == null:
		return true  # desktop / XR simulator: no head tracker, camera pose is fixed
	var pose := head.get_pose(&"default")
	return pose != null and pose.has_tracking_data


func _on_pose_recentered() -> void:
	# The tracking space jumped; redo the calibration once tracking is stable.
	is_calibrated = false
	_stable_time = 0.0
