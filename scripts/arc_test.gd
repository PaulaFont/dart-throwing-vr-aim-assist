# scripts/arc_test.gd  (scenes/arc_test.tscn)
# Playground for the predicted arc and the aim assist: the normal scene with the predicted
# arc, the assist and the Fig. 1 overlay on (red = where the throw was going, green = where
# the assist sent it), plus extra small boards around the room to aim at. They are solid,
# so the arc ends on them and darts stick in them. Throw as long as you like.
#   Nothing is shown at first. Rest the finger on the trigger (touch, no press): the white
#   arc shows where a throw from the hand would land. Press the trigger fully: you take a dart
#   and that spot is locked; the green guide goes to it and the assist pulls the throw
#   towards it. Let go of the trigger to throw as usual. (Config.arc_mode "touch"; G on the PC
#   stands in for the touch.)
# The label shows how far each dart landed from the assist centre.
extends Node3D

## Extra boards: position and the point they face (all face the player unless on a wall).
const BOARDS := [
	{"pos": Vector3(-2.78, 1.6, -1.2), "normal": Vector3.RIGHT},     # left wall
	{"pos": Vector3(1.18, 1.35, -0.4), "normal": Vector3.LEFT},      # right wall
	{"pos": Vector3(0.85, 2.2, -3.04), "normal": Vector3.BACK},      # back wall, high (right of the board)
	{"pos": Vector3(-0.85, 0.85, -3.04), "normal": Vector3.BACK},    # back wall, low
	{"pos": Vector3(-1.1, 1.45, -1.6), "normal": Vector3.ZERO},      # standing in the room, closer
]
const RADII := [0.2, 0.13, 0.06]
const COLORS := [Color(0.35, 0.2, 0.75), Color(0.9, 0.25, 0.15), Color(1, 0.85, 0.1)]

@export var spawner: DartSpawner
@export var info: Label3D


func _ready() -> void:
	Config.use_centre_guide = false
	Config.show_trajectory = true
	Config.arc_from_aim = true
	Config.assist_enabled = true
	Config.assist_to_aim = true
	Config.show_fig1_overlay = true
	Config.arc_mode = "touch"
	Config.hold_pitch = 65.0   # the grip that felt right with the arc (Paula, 2026-12-11)
	Config.hold_yaw = -50.0
	Config.target_lock_enabled = true
	for b in BOARDS:
		var normal: Vector3 = b.normal
		if normal == Vector3.ZERO:   # free-standing: face the player
			normal = (Vector3(0, b.pos.y, 0) - b.pos).normalized()
		_add_board(b.pos, normal)
	Events.target_hit.connect(func(p, _r, _z, _pts): _report(p))
	Events.dart_missed.connect(func(p, _why): _report(p))
	info.text = "Finger on the trigger: white arc.\nPress it: take the dart, spot locked (green).  Let go: throw."


func _add_board(pos: Vector3, normal: Vector3) -> void:
	var board := StaticBody3D.new()
	board.collision_layer = 1
	board.collision_mask = 0
	add_child(board)
	board.global_transform = Ballistics.surface_xform(pos, normal)
	var shape := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = RADII[0]
	cyl.height = 0.03
	shape.shape = cyl
	shape.rotation = Vector3(PI / 2, 0, 0)   # cylinder axis (Y) along the board normal (+Z)
	board.add_child(shape)
	for i in RADII.size():
		var disc := MeshInstance3D.new()
		var mesh := CylinderMesh.new()
		mesh.top_radius = RADII[i]
		mesh.bottom_radius = RADII[i]
		mesh.height = 0.03 + i * 0.004   # inner rings stick out a little, no flicker
		var mat := StandardMaterial3D.new()
		mat.albedo_color = COLORS[i]
		mesh.material = mat
		disc.mesh = mesh
		disc.rotation = Vector3(PI / 2, 0, 0)
		board.add_child(disc)


func _report(landed: Vector3) -> void:
	var s: Dictionary = spawner.last_solve
	if s.is_empty():
		return
	var centre: Vector3 = s.get("centre_point", Config.board_center())
	var what: String = {"locked": "locked target", "aim": "aimed spot", "board": "board centre"}.get(s.get("centre", "board"), "target")
	info.text = "Landed %.0f cm from the %s\nassist: %s" % [landed.distance_to(centre) * 100, what, s.get("reason", "-")]
