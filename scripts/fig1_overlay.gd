extends Node3D

# "Show assist" (paper Fig. 1), on while Config.show_fig1_overlay. Only when the assist
# corrected a throw: RED dot = where the throw was going, GREEN dot = where the assist sent it
# (where the dart landed), and a line between them. Nothing for throws the assist left alone.
# Stays until the next throw or a reset.

const MARKER_RADIUS := 0.02      # m
const LINE_WIDTH := 0.006        # m
const LIFT := 0.012              # m off the surface, towards the thrower

var red: MeshInstance3D
var green: MeshInstance3D
var line: MeshInstance3D


func _ready() -> void:
	red = _dot(Color(1, 0.15, 0.15))
	green = _dot(Color(0.2, 1, 0.3))
	line = MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(LINE_WIDTH, LINE_WIDTH, 1)
	line.mesh = box
	line.material_override = _flat(Color(1, 1, 1))
	line.top_level = true
	add_child(line)
	_hide_all()

	Events.dart_released.connect(_on_released)
	Events.board_reset_requested.connect(_hide_all)


func _process(_delta: float) -> void:
	if not Config.show_fig1_overlay and red.visible:
		_hide_all()


func _on_released(p0: Vector3, _v_raw, _v, p_pred: Vector3, p_assisted: Vector3, assisted: bool) -> void:
	_hide_all()
	if not Config.show_fig1_overlay or not assisted:
		return
	var lift := (p0 - p_assisted).normalized() * LIFT
	red.global_position = p_pred + lift
	green.global_position = p_assisted + lift
	_place_line(p_pred + lift, p_assisted + lift)
	red.show()
	green.show()


func _place_line(a: Vector3, b: Vector3) -> void:
	var d := b - a
	if d.length() < 0.005:
		return
	var up := Vector3.UP if absf(d.normalized().y) < 0.99 else Vector3.RIGHT
	line.global_transform = Transform3D(Basis.looking_at(d, up), (a + b) / 2)
	line.scale = Vector3(1, 1, d.length())
	line.show()


func _dot(color: Color) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = MARKER_RADIUS
	mesh.height = MARKER_RADIUS * 2
	var dot := MeshInstance3D.new()
	dot.mesh = mesh
	dot.material_override = _flat(color)
	dot.top_level = true
	add_child(dot)
	return dot


func _hide_all() -> void:
	red.hide()
	green.hide()
	line.hide()


static func _flat(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	return mat
