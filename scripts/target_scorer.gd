# scripts/target_scorer.gd
# Watches every thrown dart and decides where it ends:
#   - crosses the board face inside the 1 x 1 m backing -> stuck in the board,
#     scored by distance to the centre (Events.target_hit)
#   - crosses the board plane outside the backing -> keeps flying
#   - would hit a wall or a prop in the next tick -> sticks there at the hit point
#     (a ray along the flight, so it never bounces off; Events.dart_missed "wall")
#   - reaches the floor, stops, or leaves the room  -> Events.dart_missed
# Board hits are found by interpolating the crossing of the board plane between
# two physics ticks, so a fast dart can never tunnel through the 5 cm board.
# Darts come from the DartSpawner via Events (grasped, then released).
class_name TargetScorer
extends Node

## Thrown darts still in the air: [dart, position at the previous tick, ticks in the air].
var flying := []
## A dart only counts as "stopped" after this long in the air. A dart let go with
## the hand still starts at 0 m/s and was frozen in mid-air on its first tick.
const STOP_CHECK_AFTER := 0.1   # s (a falling dart is at ~1 m/s by then)
## Every dart in the scene, oldest first (the held one included). Capped at Config.MAX_DARTS.
var darts: Array[RigidBody3D] = []
## Short text about the last result, for the debug label.
var last_result := "-"

var _held: RigidBody3D = null


func _ready() -> void:
	Events.dart_grasped.connect(_on_dart_grasped)
	Events.dart_released.connect(_on_dart_released)
	Events.board_reset_requested.connect(clear_darts)


func _on_dart_grasped(dart: RigidBody3D) -> void:
	_held = dart
	darts.append(dart)
	_enforce_limit()


func _on_dart_released(p0: Vector3, _v_raw, _v, _p_pred, _p_assisted, _assisted) -> void:
	if _held and is_instance_valid(_held):
		flying.append([_held, p0, 0])
	_held = null


func _physics_process(_delta: float) -> void:
	var xf := Config.target_xform
	var normal := Config.board_normal()
	var half := Vector2(Config.BOARD_SIZE.x, Config.BOARD_SIZE.y) * 0.5

	for f in flying.duplicate():
		var dart: RigidBody3D = f[0]
		if not is_instance_valid(dart):
			flying.erase(f)
			continue
		var prev: Vector3 = f[1]
		f[2] += 1
		var settled: bool = f[2] * Config.physics_dt() > STOP_CHECK_AFTER and dart.linear_velocity.length() < 0.05
		var pos := dart.global_position
		var d_prev := (prev - xf.origin).dot(normal)
		var d_now := (pos - xf.origin).dot(normal)

		if d_prev > 0 and d_now <= 0:
			var hit := prev.lerp(pos, d_prev / (d_prev - d_now))
			var on_board := Ballistics.to_board_plane(hit, xf)
			if absf(on_board.x) <= half.x and absf(on_board.y) <= half.y:
				_stop(dart, hit)
				var r := on_board.length()
				var zone := zone_of(r)
				var points: int = Config.ZONE_POINTS[zone] if zone >= 0 else 0
				Events.target_hit.emit(hit, r, zone, points)
				last_result = "hit %.0f mm, +%d" % [r * 1000, points]
				continue
		var wall := _wall_ahead(dart, pos, xf, normal, half)
		if not wall.is_empty():
			_stop(dart, wall.position)
			Events.dart_missed.emit(wall.position, "floor" if wall.normal.y > 0.7 else "wall")
			last_result = "stuck (%s)" % ("floor" if wall.normal.y > 0.7 else "wall")
			continue
		if pos.y < Config.FLOOR_Y + 0.02 or settled:
			_stop(dart, pos)
			Events.dart_missed.emit(pos, "floor")
			last_result = "missed (floor)"
		elif pos.y < Config.KILL_Y or pos.z < Config.KILL_Z:
			flying.erase(f)
			Events.dart_missed.emit(pos, "out_of_bounds")
			last_result = "missed (out of bounds)"
		else:
			f[1] = pos


## What the dart would hit before the next tick (walls, ceiling, props), or {} if
## nothing. Skipped while the dart is about to cross the board, so board hits stay
## scored by the plane crossing above.
func _wall_ahead(dart: RigidBody3D, pos: Vector3, xf: Transform3D, normal: Vector3, half: Vector2) -> Dictionary:
	var ahead := pos + dart.linear_velocity * Config.physics_dt() * 1.5
	var d_now := (pos - xf.origin).dot(normal)
	var d_next := (ahead - xf.origin).dot(normal)
	if d_now > 0 and d_next <= 0:
		var cross := pos.lerp(ahead, d_now / (d_now - d_next))
		var on_board := Ballistics.to_board_plane(cross, xf)
		if absf(on_board.x) <= half.x and absf(on_board.y) <= half.y:
			return {}
	var query := PhysicsRayQueryParameters3D.create(pos, ahead, dart.collision_mask, [dart.get_rid()])
	return dart.get_world_3d().direct_space_state.intersect_ray(query)


## Zone index for a radius in the board plane: 0 = inner ... -1 = outside the rings.
static func zone_of(r: float) -> int:
	for i in Config.ZONE_RADII.size():
		if r <= Config.ZONE_RADII[i]:
			return i
	return -1


func _stop(dart: RigidBody3D, at: Vector3) -> void:
	for f in flying:
		if f[0] == dart:
			flying.erase(f)
			break
	dart.set_deferred("freeze", true)
	dart.linear_velocity = Vector3.ZERO
	dart.global_position = at
	dart.reset_physics_interpolation()


## Keep at most Config.MAX_DARTS darts; the oldest thrown ones go first.
func _enforce_limit() -> void:
	while darts.size() > Config.MAX_DARTS:
		var oldest: RigidBody3D = darts.pop_front()
		for f in flying:
			if f[0] == oldest:
				flying.erase(f)
				break
		if is_instance_valid(oldest) and oldest != _held:
			oldest.queue_free()


func clear_darts() -> void:
	for d in darts:
		if is_instance_valid(d) and d != _held:
			d.queue_free()
	darts.clear()
	if _held:
		darts.append(_held)
	flying.clear()
	last_result = "-"
