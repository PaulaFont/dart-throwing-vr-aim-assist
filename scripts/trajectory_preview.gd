extends Node3D

# Arc while a dart is held. Config.arc_from_aim: the DartSpawner's aim, a normal-power
# throw along the dart that ends on whatever it hits (always visible, still during the
# swing); otherwise from the live hand velocity, smoothed so it doesn't jump. Ring where it meets the board. Without the assist.
# With Config.use_centre_guide it draws the demo video's guide instead: a curve from
# the dart tip to the board centre that starts in the direction the dart points.

@export var tracker: VelocityTracker
@export var width := 0.008
@export var color := Color(1, 1, 1, 0.7)
@export var min_speed := 1.0   # m/s, hidden below this (hand almost still)
@export var smoothing := 15.0  # higher = follows faster, lower = calmer
@export var guide_color := Color(0.35, 0.95, 0.25)
@export var guide_width := 0.012
@export var guide_bend := 0.2  # how far the curve follows the dart before turning (0 = straight line, was 0.5)

var held: RigidBody3D
var v_smooth := Vector3.ZERO
var line: MeshInstance3D
var ring: MeshInstance3D
var lock_ring: MeshInstance3D
var _spawner: Node = null


func _ready() -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.vertex_color_use_as_albedo = true
	line = MeshInstance3D.new()
	line.mesh = ImmediateMesh.new()
	line.material_override = mat
	line.top_level = true
	add_child(line)

	var torus := TorusMesh.new()
	torus.inner_radius = 0.025
	torus.outer_radius = 0.032
	var ring_mat := StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.albedo_color = Color(1, 1, 1)
	torus.material = ring_mat
	ring = MeshInstance3D.new()
	ring.mesh = torus
	ring.top_level = true
	add_child(ring)
	ring.hide()

	var lock_torus := TorusMesh.new()
	lock_torus.inner_radius = 0.055
	lock_torus.outer_radius = 0.07
	var lock_mat := StandardMaterial3D.new()
	lock_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lock_mat.albedo_color = Color(0.3, 1, 0.4)
	lock_torus.material = lock_mat
	lock_ring = MeshInstance3D.new()
	lock_ring.mesh = lock_torus
	lock_ring.top_level = true
	add_child(lock_ring)
	lock_ring.hide()

	Events.dart_grasped.connect(_on_grasped)
	Events.dart_released.connect(_on_released)


func _process(delta: float) -> void:
	var mesh: ImmediateMesh = line.mesh
	mesh.clear_surfaces()
	ring.hide()
	_show_lock()
	if not Config.show_trajectory:
		return
	var lock: Dictionary = _spawner.locked_target if _spawner else {}
	if held != null and not lock.is_empty():
		# a locked spot: the green guide to it instead of the board centre
		build_arc(mesh, guide_points(lock.point), guide_color, guide_width, 0.0)
		return
	if Config.arc_before_dart():
		# nothing unless GRIP is held / the finger is on the trigger: then the white arc (from the hand, or the dart)
		if _spawner and _spawner.grip_held:
			_draw_aim(mesh)
		return
	if held == null:
		return
	if Config.use_centre_guide:
		build_arc(mesh, guide_points(), guide_color, guide_width, 0.0)
		return

	if Config.arc_from_aim:
		_draw_aim(mesh)
		return

	var v := tracker.get_release_velocity(tracker.now_usec())
	v_smooth = v_smooth.lerp(v, 1 - exp(-smoothing * delta))
	if v_smooth.length() < min_speed:
		return

	var p0 := held.global_position
	build_arc(mesh, Ballistics.sample_path(p0, v_smooth, Config.target_xform), color, width, 0.15)
	var result := Ballistics.predict(p0, v_smooth, Config.target_xform)
	if result.hit:
		_place_ring(result.point, Config.board_normal())


## The spawner's aim (a normal throw along the dart; still during the swing), with the
## ring where it lands: board, wall, poster, anything solid.
func _draw_aim(mesh: ImmediateMesh) -> void:
	if _spawner == null:
		_spawner = tracker.get_parent().get_node_or_null("DartSpawner")
	if _spawner == null or _spawner.aim.is_empty():
		return
	var aim: Dictionary = _spawner.aim
	build_arc(mesh, aim.points, color, width, 0.15)
	if aim.hit:
		_place_ring(aim.point, aim.normal)


## Green ring on the spot locked with GRIP (DartSpawner.locked_target) while GRIP is held.
func _show_lock() -> void:
	if _spawner == null:
		_spawner = tracker.get_parent().get_node_or_null("DartSpawner")
	var lock: Dictionary = _spawner.locked_target if _spawner else {}
	if lock.is_empty():
		lock_ring.hide()
		return
	lock_ring.global_position = lock.point + lock.normal * Config.MARKER_OFFSET * 2
	lock_ring.global_basis = Ballistics.surface_xform(lock.point, lock.normal).basis * Basis(Vector3.RIGHT, PI / 2)
	lock_ring.show()


func _place_ring(point: Vector3, normal: Vector3) -> void:
	ring.global_position = point + normal * Config.MARKER_OFFSET
	# torus lies flat on Y: turn its Y to the surface normal
	ring.global_basis = Ballistics.surface_xform(point, normal).basis * Basis(Vector3.RIGHT, PI / 2)
	ring.show()


# curve from the dart tip (dart origin) to the board centre, it leaves along the dart (-Z)
func guide_points(end: Vector3 = Config.target_xform.origin) -> PackedVector3Array:
	var start := held.global_position
	var forward := -held.global_basis.z
	var bend := start + forward * start.distance_to(end) * guide_bend
	var points := PackedVector3Array()
	for i in 41:
		var t := i / 40.0
		var a := start.lerp(bend, t)
		var b := bend.lerp(end, t)
		points.append(a.lerp(b, t))
	return points


func build_arc(mesh: ImmediateMesh, points: PackedVector3Array, line_color: Color,
		line_width: float, fade: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or points.size() < 2:
		return
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var dist := 0.0
	for i in points.size():
		var p := points[i]
		if i > 0:
			dist += p.distance_to(points[i - 1])
		var next := points[min(i + 1, points.size() - 1)]
		var prev := points[max(i - 1, 0)]
		var side := (next - prev).cross(cam.global_position - p).normalized() * line_width / 2
		# fades in over the first `fade` metres so it doesn't cover the dart
		var c := line_color
		if fade > 0:
			c.a = line_color.a * clampf(dist / fade, 0, 1)
		mesh.surface_set_color(c)
		mesh.surface_add_vertex(p - side)
		mesh.surface_set_color(c)
		mesh.surface_add_vertex(p + side)
	mesh.surface_end()


func _on_grasped(dart: RigidBody3D) -> void:
	held = dart
	v_smooth = Vector3.ZERO


func _on_released(_p0, _v_raw, _v, _p_pred, _p_assisted, _assisted) -> void:
	held = null
