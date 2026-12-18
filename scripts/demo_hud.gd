extends Node3D

# Scoreboard next to the board.

const YELLOW := Color(1, 0.85, 0.1)
const RED := Color(1, 0.3, 0.25)
const BLUE := Color(0.3, 0.6, 1)
const GREY := Color(0.55, 0.55, 0.6)
const MISS_COLOR := Color(0.5, 0.18, 0.18)
const EMPTY := Color(0.18, 0.21, 0.29)
const GOLD := Color(1, 0.78, 0.2)
const DIM := Color(0.55, 0.6, 0.7)

## false = hide the velocity settings line (final game, scenes/game.tscn).
@export var show_tuning := true

@onready var total_label: Label3D = $Total
@onready var last_label: Label3D = $Last
@onready var throws_label: Label3D = $Throws
@onready var hit_rate_label: Label3D = $HitRate
@onready var off_centre_label: Label3D = $OffCentre
@onready var streak_label: Label3D = $Streak
@onready var assist_label: Label3D = $AssistBadge
@onready var wrist_label: Label3D = $Wrist

var throws := 0
var total := 0
var scoring_hits := 0
var board_hits := 0
var dist_sum := 0.0
var streak := 0
var best_streak := 0
var history := []   # colours of the last 10 throws, newest last
var dots := []


func _ready() -> void:
	var disc := CylinderMesh.new()
	disc.top_radius = 0.011
	disc.bottom_radius = 0.011
	disc.height = 0.002
	for i in 10:
		var dot := MeshInstance3D.new()
		dot.mesh = disc
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		dot.material_override = mat
		# cylinder stands on Y, turn it to face forward
		dot.rotation.x = PI / 2
		dot.position.x = -0.12 + i * 0.037
		$History.add_child(dot)
		dots.append(dot)

	Events.dart_released.connect(_on_released)
	Events.target_hit.connect(_on_target_hit)
	Events.dart_missed.connect(_on_dart_missed)
	Events.board_reset_requested.connect(_on_reset)
	refresh()


func _process(_delta: float) -> void:
	visible = Config.show_hud
	assist_label.visible = not Config.study_mode   # don't give the condition away
	wrist_label.visible = show_tuning and not Config.study_mode
	if Config.assist_enabled:
		assist_label.text = "ASSIST ON"
		assist_label.modulate = Color(0.35, 0.95, 0.5)
	else:
		assist_label.text = "ASSIST OFF"
		assist_label.modulate = DIM
	if Config.use_tip_velocity:
		wrist_label.text = "WRIST x" + str(Config.wrist_gain)
	elif Config.use_peak_velocity:
		wrist_label.text = "PEAK SPEED"
	else:
		wrist_label.text = "PAPER SPEED"
	if Config.use_arm_direction:
		wrist_label.text += " + ARM AIM"


func refresh() -> void:
	total_label.text = str(total)
	throws_label.text = str(throws)
	if throws > 0:
		hit_rate_label.text = str(roundi(100.0 * scoring_hits / throws)) + "%"
	else:
		hit_rate_label.text = "-"
	if board_hits > 0:
		off_centre_label.text = "%.1f cm" % (100.0 * dist_sum / board_hits)
	else:
		off_centre_label.text = "-"

	streak_label.text = "STREAK " + str(streak) + "   BEST " + str(best_streak)
	if streak >= 2:
		streak_label.modulate = GOLD
	else:
		streak_label.modulate = DIM

	for i in dots.size():
		var mat: StandardMaterial3D = dots[i].material_override
		if i < history.size():
			mat.albedo_color = history[i]
		else:
			mat.albedo_color = EMPTY


func add_to_history(color: Color) -> void:
	history.append(color)
	if history.size() > 10:
		history.pop_front()


func pop(label: Label3D) -> void:
	var tween := create_tween()
	tween.tween_property(label, "scale", Vector3.ONE, 0.3).from(Vector3.ONE * 1.35)


func _on_released(_p0, _v_raw, _v, _p_pred, _p_assisted, _assisted) -> void:
	throws += 1
	refresh()


func _on_target_hit(_pos: Vector3, r: float, zone: int, points: int) -> void:
	board_hits += 1
	dist_sum += r
	var color := GREY
	if zone == 0:
		color = YELLOW
	elif zone == 1:
		color = RED
	elif zone == 2:
		color = BLUE

	if points > 0:
		total += points
		scoring_hits += 1
		streak += 1
		best_streak = max(best_streak, streak)
		last_label.text = "+" + str(points)
		pop(total_label)
	else:
		streak = 0
		last_label.text = "0"
	last_label.modulate = color
	pop(last_label)
	add_to_history(color)
	refresh()


func _on_dart_missed(_pos: Vector3, _reason: String) -> void:
	streak = 0
	last_label.text = "MISS"
	last_label.modulate = MISS_COLOR.lightened(0.3)
	pop(last_label)
	add_to_history(MISS_COLOR)
	refresh()


func _on_reset() -> void:
	throws = 0
	total = 0
	scoring_hits = 0
	board_hits = 0
	dist_sum = 0.0
	streak = 0
	best_streak = 0
	history.clear()
	last_label.text = "-"
	last_label.modulate = Color.WHITE
	refresh()
