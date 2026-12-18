# scripts/study/study_panel.gd
# Floating panel for the user study: a title, a text and rows of big buttons.
# Built in code from simple meshes and Label3D (no 2D viewport), faces +Z.
# StudyPointer finds the button under the laser with hit_test() and calls press().
class_name StudyPanel
extends Node3D

signal pressed(id: String)

const SIZE := Vector2(1.1, 0.72)       # m
const BUTTON_H := 0.1
const GAP := 0.02
const BG := Color(0.08, 0.1, 0.15)
const ACCENT := Color(1, 0.78, 0.2)
const BUTTON := Color(0.2, 0.26, 0.38)
const BUTTON_HOVER := Color(0.35, 0.5, 0.75)
const BUTTON_DOWN := Color(0.95, 0.75, 0.2)

var buttons := []          # [{id, rect (Rect2, panel xy), mat}]
var hovered := ""
var _content: Node3D
var _front: Transform3D   # where the scene put it: in front of the player


func _ready() -> void:
	_front = transform
	var bg := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = SIZE
	bg.mesh = quad
	bg.material_override = _flat(BG)
	add_child(bg)
	var bar := MeshInstance3D.new()
	var bar_mesh := QuadMesh.new()
	bar_mesh.size = Vector2(SIZE.x, 0.012)
	bar.mesh = bar_mesh
	bar.material_override = _flat(ACCENT)
	bar.position = Vector3(0, SIZE.y / 2 - 0.006, 0.001)
	add_child(bar)
	_content = Node3D.new()
	add_child(_content)
	hide()


## title: small heading, body: main text, rows: Array of rows, each an Array of
## [id, text] or [id, text, width_m]. anchors: captions under the first and last
## button of the last row (e.g. ["very hard", "very easy"]).
func show_screen(title: String, body: String, rows: Array, anchors := ["", ""]) -> void:
	for c in _content.get_children():
		c.free()
	buttons.clear()
	hovered = ""
	_label(title, Vector3(0, SIZE.y / 2 - 0.06, 0.002), 34, ACCENT)
	var body_label := _label(body, Vector3(0, SIZE.y / 2 - 0.13, 0.002), 40, Color.WHITE)
	body_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	body_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body_label.width = (SIZE.x - 0.1) / body_label.pixel_size

	var y := -SIZE.y / 2 + 0.1 + (rows.size() - 1) * (BUTTON_H + GAP)
	for r in rows.size():
		var row: Array = rows[r]
		var widths := []
		var total := 0.0
		for b in row:
			var w: float = b[2] if b.size() > 2 else 0.16
			widths.append(w)
			total += w
		total += GAP * (row.size() - 1)
		var x := -total / 2
		for i in row.size():
			var b: Array = row[i]
			var rect := Rect2(x, y - BUTTON_H / 2, widths[i], BUTTON_H)
			_button(b[0], b[1], rect)
			if r == rows.size() - 1 and (i == 0 or i == row.size() - 1):
				var cap: String = anchors[0] if i == 0 else anchors[1]
				if cap != "":
					_label(cap, Vector3(rect.get_center().x, y - BUTTON_H / 2 - 0.03, 0.002), 24, Color(0.7, 0.75, 0.85))
			x += widths[i] + GAP
		y -= BUTTON_H + GAP
	show()


## Back in front of the player (questions).
func place_front() -> void:
	transform = _front


## To the off-hand side, turned to the player, so the board stays free (grip fitting).
func place_side(left: bool) -> void:
	var x := -0.95 if left else 0.95
	var turn := Basis(Vector3.UP, deg_to_rad(42 if left else -42))
	transform = Transform3D(turn.scaled(Vector3.ONE * 0.8), Vector3(x, 1.25, -1.05))


## Ray in world space -> id of the button it points at ("" = none) and the hit distance (-1 = misses the panel).
func hit_test(origin: Vector3, dir: Vector3) -> Array:
	if not visible:
		return ["", -1.0]
	var inv := global_transform.affine_inverse()
	var o := inv * origin
	var d := inv.basis * dir
	if absf(d.z) < 0.0001:
		return ["", -1.0]
	var t := -o.z / d.z
	if t <= 0:
		return ["", -1.0]
	var p := o + d * t
	if absf(p.x) > SIZE.x / 2 or absf(p.y) > SIZE.y / 2:
		return ["", -1.0]
	var dist := (global_transform * p).distance_to(origin)
	for b in buttons:
		if (b.rect as Rect2).has_point(Vector2(p.x, p.y)):
			return [b.id, dist]
	return ["", dist]


func set_hover(id: String) -> void:
	if id == hovered:
		return
	hovered = id
	for b in buttons:
		b.mat.albedo_color = BUTTON_HOVER if b.id == id else BUTTON


func press(id: String) -> void:
	if id == "" or not visible:
		return
	for b in buttons:
		if b.id == id:
			b.mat.albedo_color = BUTTON_DOWN
	pressed.emit(id)


func _button(id: String, text: String, rect: Rect2) -> void:
	var m := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = rect.size
	m.mesh = quad
	var mat := _flat(BUTTON)
	m.material_override = mat
	m.position = Vector3(rect.get_center().x, rect.get_center().y, 0.001)
	_content.add_child(m)
	_label(text, Vector3(rect.get_center().x, rect.get_center().y, 0.003), 40, Color.WHITE)
	buttons.append({"id": id, "rect": rect, "mat": mat})


func _label(text: String, pos: Vector3, size: int, color: Color) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.pixel_size = 0.0012
	l.font_size = size
	l.modulate = color
	l.outline_size = 0
	l.position = pos
	l.shaded = false
	_content.add_child(l)
	return l


static func _flat(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	return mat
