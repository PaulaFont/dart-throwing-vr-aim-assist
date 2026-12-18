extends Node3D

# Ribbon behind each thrown dart, fades out when the dart stops.

@export var width := 0.012
@export var color := Color(0.4, 0.9, 1.0, 0.8)
@export var max_points := 60

var last_grabbed: RigidBody3D
var trails := []


func _ready() -> void:
	Events.dart_grasped.connect(_on_grasped)
	Events.dart_released.connect(_on_released)
	Events.board_reset_requested.connect(_on_reset)


func _on_grasped(dart: RigidBody3D) -> void:
	last_grabbed = dart


func _on_released(_p0, _v_raw, _v, _p_pred, _p_assisted, _assisted) -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.vertex_color_use_as_albedo = true

	var mesh := MeshInstance3D.new()
	mesh.mesh = ImmediateMesh.new()
	mesh.material_override = mat
	mesh.top_level = true
	add_child(mesh)

	var trail := {
		"dart": last_grabbed,
		"points": [],
		"mesh": mesh,
		"fading": false,
		"tween": null,
		"start": Time.get_ticks_msec(),
	}
	trails.append(trail)


func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	for trail in trails:
		if not trail.fading:
			var age: float = (Time.get_ticks_msec() - trail.start) / 1000.0
			if not is_instance_valid(trail.dart) or trail.dart.freeze or age > Config.PREDICT_MAX_TIME:
				start_fade(trail)
			else:
				trail.points.append(trail.dart.get_global_transform_interpolated().origin)
				if trail.points.size() > max_points:
					trail.points.pop_front()
		if cam and is_instance_valid(trail.mesh):
			draw_trail(trail.mesh.mesh, trail.points, cam.global_position)


func draw_trail(mesh: ImmediateMesh, points: Array, cam_pos: Vector3) -> void:
	mesh.clear_surfaces()
	if points.size() < 2:
		return
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in points.size():
		var p: Vector3 = points[i]
		var next: Vector3 = points[min(i + 1, points.size() - 1)]
		var prev: Vector3 = points[max(i - 1, 0)]
		# sideways direction so the ribbon faces the camera
		var side := (next - prev).cross(cam_pos - p).normalized() * width / 2
		var k := float(i) / (points.size() - 1)
		var c := Color(color.r, color.g, color.b, color.a * k)
		mesh.surface_set_color(c)
		mesh.surface_add_vertex(p - side * k)
		mesh.surface_set_color(c)
		mesh.surface_add_vertex(p + side * k)
	mesh.surface_end()


func start_fade(trail: Dictionary) -> void:
	trail.fading = true
	var tween := create_tween()
	tween.tween_property(trail.mesh, "transparency", 1.0, Config.TRAIL_FADE_TIME)
	tween.finished.connect(remove_trail.bind(trail))
	trail.tween = tween


func remove_trail(trail: Dictionary) -> void:
	if is_instance_valid(trail.mesh):
		trail.mesh.queue_free()
	trails.erase(trail)


func _on_reset() -> void:
	for trail in trails:
		if trail.tween:
			trail.tween.kill()
		trail.mesh.queue_free()
	trails.clear()
