class_name ThrowLogger
extends Node

# One row per throw. On the Quest: adb pull /sdcard/Android/data/<package>/files/logs/

@export var tracker: VelocityTracker
## false = don't open a file at start; the user study calls open_file() with its own path.
@export var autostart := true

## Optional: returns extra cells put in front of each row, called at the release
## (the user study adds participant, comparison, block...). Header via open_file().
var context := Callable()

const HEADER := "time,throw,assist_enabled,assist_factor,cutoff,keep_speed,velocity_method,velocity_point,wrist_gain,peak_velocity,arm_direction,frame_clock,p0_x,p0_y,p0_z,v_a_x,v_a_y,v_a_z,v_b_x,v_b_y,v_b_z,v_grip_x,v_grip_y,v_grip_z,v_raw_x,v_raw_y,v_raw_z,v_assist_x,v_assist_y,v_assist_z,speed_raw,speed_assist,speed_change_pct,pred_x,pred_y,pred_z,pred_dev,assisted,target_x,target_y,target_z,target_dev,hold_pitch,hold_yaw,arc_shown,arc_hit,arc_x,arc_y,arc_z,lock_x,lock_y,lock_z,arc_pull,arc_speed,hit_x,hit_y,hit_z,radial_dist,zone,points,pred_vs_actual_mm,arc_gap_mm,arc_gap_right_mm,arc_gap_up_mm,result"

## Empty landing cells (hit_x .. arc_gap_up_mm) + "no_result".
const NO_RESULT := ",,,,,,,,,,no_result"

var path := ""
var file: FileAccess
var throw_count := 0
var current_row := []   # filled on release, written when the dart lands
var current_target := Vector3.ZERO
var current_arc := {}   # DartSpawner.last_aim of the throw in the air
## Optional: the spawner, for the predicted arc columns (found next to the tracker if empty).
@export var spawner: DartSpawner


func _ready() -> void:
	Events.dart_released.connect(_on_dart_released)
	Events.target_hit.connect(_on_target_hit)
	Events.dart_missed.connect(_on_dart_missed)
	if autostart:
		DirAccess.make_dir_recursive_absolute(Config.LOG_DIR)
		var stamp := Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_")
		open_file(Config.LOG_DIR + "/session_" + stamp + ".csv")


func open_file(new_path: String, extra_header := "") -> void:
	if file:
		file.close()
	path = new_path
	file = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("Could not open " + path)
		return
	file.store_line(extra_header + HEADER)
	file.flush()
	print("Logging to ", ProjectSettings.globalize_path(path))


func _exit_tree() -> void:
	if not current_row.is_empty():
		_write([NO_RESULT])
	if file:
		file.close()


func _on_dart_released(p0: Vector3, v_raw: Vector3, v_assisted: Vector3,
		p_hit_pred: Vector3, p_hit_assisted: Vector3, assisted: bool) -> void:
	if not current_row.is_empty():
		_write([NO_RESULT])
	throw_count += 1

	var v_a := Vector3.ZERO
	var v_b := Vector3.ZERO
	var v_grip := Vector3.ZERO
	var method := "A" if Config.velocity_method == Config.VelocityMethod.RUNTIME_AVERAGE else "B"
	if tracker:
		v_a = tracker.last_estimate.get("a", Vector3.ZERO)
		v_b = tracker.last_estimate.get("b", Vector3.ZERO)
		if method == "A":
			v_grip = tracker.last_estimate.get("grip_a", Vector3.ZERO)
		else:
			v_grip = tracker.last_estimate.get("grip_b", Vector3.ZERO)
	var point := "tip" if Config.use_tip_velocity else "grip"
	var speed_change := 100.0 * (v_assisted.length() - v_raw.length()) / maxf(v_raw.length(), 0.000001)
	var xf := Config.target_xform

	current_target = p_hit_assisted
	current_row = context.call(v_raw) if context.is_valid() else []
	current_row += [
		Time.get_datetime_string_from_system(), throw_count, Config.assist_enabled,
		Config.assist_factor, Config.assist_cutoff_radius, Config.keep_speed, method, point, Config.wrist_gain, Config.use_peak_velocity, Config.use_arm_direction, Config.use_frame_clock,
		_vec(p0), _vec(v_a), _vec(v_b), _vec(v_grip), _vec(v_raw), _vec(v_assisted),
		_num(v_raw.length()), _num(v_assisted.length()), _num(speed_change),
		_vec(p_hit_pred), _num(Ballistics.to_board_plane(p_hit_pred, xf).length()),
		assisted,
		_vec(p_hit_assisted), _num(Ballistics.to_board_plane(p_hit_assisted, xf).length()),
	]
	if spawner == null and tracker:
		spawner = tracker.get_parent().get_node_or_null("DartSpawner") as DartSpawner
	current_arc = spawner.last_aim if spawner else {}
	var a := current_arc
	current_row += [Config.hold_pitch, Config.hold_yaw, a.get("shown", ""), a.get("hit", false),
			_vec(a.get("point", Vector3.ZERO)), _vec(a.get("locked_point", Vector3.ZERO)),
			_num(a.get("pull", 0.0)), _num(a.get("speed", 0.0))]


func _on_target_hit(hit_pos: Vector3, radial_dist: float, zone: int, points: int) -> void:
	if current_row.is_empty():
		return
	var gap_mm := 1000.0 * hit_pos.distance_to(current_target)
	_write([_vec(hit_pos), _num(radial_dist), zone, points, _num(gap_mm)] + _arc_gap(hit_pos) + ["hit"])


func _on_dart_missed(hit_pos: Vector3, reason: String) -> void:
	if current_row.is_empty():
		return
	_write([_vec(hit_pos), "", "", "", ""] + _arc_gap(hit_pos) + [reason])


## Where the dart landed compared with the arc's end (the locked spot when one was locked):
## distance, and how far right / up of it, in the plane of the surface the arc ended on (mm).
func _arc_gap(landed: Vector3) -> Array:
	var a := current_arc
	if not a.get("hit", false) and a.get("shown", "") != "locked":
		return ["", "", ""]
	var locked: bool = a.get("shown", "") == "locked"
	var aimed: Vector3 = a.locked_point if locked else a.point
	var normal: Vector3 = a.locked_normal if locked else a.normal
	var local := Ballistics.surface_xform(aimed, normal).affine_inverse() * landed
	return [_num(1000.0 * landed.distance_to(aimed)), _num(1000.0 * local.x), _num(1000.0 * local.y)]


func _write(rest: Array) -> void:
	if file:
		var cells := []
		for x in current_row + rest:
			cells.append(str(x))
		file.store_line(",".join(cells))
		file.flush()
	current_row = []


func _num(x: float) -> String:
	return "%.5f" % x


func _vec(v: Vector3) -> String:
	return "%.5f,%.5f,%.5f" % [v.x, v.y, v.z]
