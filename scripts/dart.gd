# scripts/dart.gd
# Dart projectile. Physics properties are set in prefabs/dart_projectile.tscn
# The DartSpawner holds it, then reparents it, unfreezes it and sets
# linear_velocity; TargetScorer stops it on the board or the floor.
class_name Dart
extends RigidBody3D

## Mesh pivot at the tip. Only this node turns along the flight path (the body
## itself has lock_rotation, so physics never spins it).
@onready var visual: Node3D = $Visual


func _ready() -> void:
	mass = Config.DART_MASS


# point the dart along its velocity while it flies. Skipped when held or
# stuck (frozen), when nearly still, and when flying almost straight up/down
# (look_at has no defined "up" there).
func _physics_process(_delta: float) -> void:
	if freeze:
		return
	var v := linear_velocity
	if v.length() > 0.1 and absf(v.normalized().y) < 0.99:
		visual.look_at(global_position + v)
