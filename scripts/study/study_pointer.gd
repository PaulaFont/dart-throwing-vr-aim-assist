# scripts/study/study_pointer.gd
# Laser from each controller while the study panel is open. Point at a button and
# pull the trigger to press it. Hidden while throwing.
class_name StudyPointer
extends Node3D

@export var rig: XROrigin3D
@export var panel: StudyPanel

const PRESS := 0.8      # trigger above this = click
const LET_GO := 0.4     # must fall below this before the next click
const MAX_LENGTH := 3.0 # m, laser length when it misses the panel

## Controller name ("LeftController"...) whose laser alone works; "" = both.
var only_hand := ""

var _hands: Array[XRController3D] = []
var _lasers: Array[MeshInstance3D] = []
var _down: Array[bool] = []


func _ready() -> void:
	for n in ["LeftController", "RightController"]:
		_hands.append(rig.get_node(n))
		_down.append(true)   # wait for a let-go first (the trigger may be held from a throw)
		var laser := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.004, 0.004, 1)
		laser.mesh = box
		laser.material_override = StudyPanel._flat(Color(0.4, 0.8, 1, 1))
		laser.top_level = true
		add_child(laser)
		_lasers.append(laser)


func _process(_delta: float) -> void:
	var hover := ""
	for i in _hands.size():
		var hand := _hands[i]
		var laser := _lasers[i]
		var trigger := hand.get_float(Config.TRIGGER_ACTION)
		if not panel.visible or (only_hand != "" and hand.name != only_hand):
			laser.hide()
			_down[i] = trigger > LET_GO
			continue
		var origin := hand.global_position
		var dir := -hand.global_basis.z.normalized()
		var hit: Array = panel.hit_test(origin, dir)
		var length: float = hit[1] if hit[1] > 0 else MAX_LENGTH
		laser.global_transform = Transform3D(Basis.looking_at(dir), origin + dir * length / 2)
		laser.scale = Vector3(1, 1, length)
		laser.show()
		if hit[0] != "":
			hover = hit[0]
		if not _down[i] and trigger > PRESS:
			_down[i] = true
			panel.press(hit[0])
		elif _down[i] and trigger < LET_GO:
			_down[i] = false
	panel.set_hover(hover)
