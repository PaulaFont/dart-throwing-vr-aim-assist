extends Node3D

# Marker where the dart hit and a score popup.

var font := preload("res://fonts/Montserrat-Medium.ttf")
var marker_mesh := SphereMesh.new()
var markers := []


func _ready() -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color.WHITE
	marker_mesh.radius = 0.008
	marker_mesh.height = 0.016
	marker_mesh.material = mat

	Events.target_hit.connect(_on_target_hit)
	Events.dart_missed.connect(_on_dart_missed)
	Events.board_reset_requested.connect(_on_reset)


func _on_target_hit(hit_pos: Vector3, _radial_dist: float, zone: int, points: int) -> void:
	var pos := hit_pos + Config.board_normal() * Config.MARKER_OFFSET
	var marker := MeshInstance3D.new()
	marker.mesh = marker_mesh
	marker.top_level = true
	add_child(marker)
	marker.global_position = pos
	markers.append(marker)

	var color := Color(0.8, 0.8, 0.8)
	if zone == 0:
		color = Color(1, 0.85, 0.1)
	elif zone == 1:
		color = Color(1, 0.3, 0.25)
	elif zone == 2:
		color = Color(0.3, 0.6, 1)

	if zone == 0:
		show_popup("BULLSEYE!\n+3", pos, color)
	else:
		show_popup("+" + str(points), pos, color)


func _on_dart_missed(hit_pos: Vector3, _reason: String) -> void:
	show_popup("MISS", hit_pos + Vector3(0, 0.1, 0), Color(0.85, 0.4, 0.4))


func show_popup(text: String, pos: Vector3, color: Color) -> void:
	var label := Label3D.new()
	label.text = text
	label.font = font
	label.font_size = 64
	label.pixel_size = 0.001
	label.modulate = color
	label.outline_size = 12
	label.outline_modulate = Color(0, 0, 0, 0.8)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.top_level = true
	add_child(label)
	label.global_position = pos + Config.board_normal() * 0.05

	# goes up and fades out at the same time
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(label, "position:y", label.position.y + Config.POPUP_RISE, Config.POPUP_TIME)
	tween.tween_property(label, "transparency", 1.0, Config.POPUP_TIME)
	tween.tween_property(label, "scale", Vector3.ONE, 0.15).from(Vector3.ONE * 0.5)
	tween.finished.connect(label.queue_free)


func _on_reset() -> void:
	for marker in markers:
		marker.queue_free()
	markers.clear()
