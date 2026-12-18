# scripts/room_collisions.gd  (node "Collisions" in Room.tscn)
# Gives every visible object of the room an exact collision shape (its own mesh, as a
# static trimesh) when the scene loads, so darts stick in the furniture, lamps, counters...
# exactly where they touch them (TargetScorer looks ahead along the flight).
# The convex hulls some models came with are switched off: they are bigger than the
# models and made darts stop or bounce in the air next to them.
# Walls, floor and ceiling are CSG boxes with their own collision (use_collision).
extends Node

## Meshes smaller than this (largest side, m) get no collider: cups, chopsticks...
const MIN_SIZE := 0.05


func _ready() -> void:
	var room := get_parent()
	for body in room.find_children("*", "CollisionObject3D", true, false):
		if body is StaticBody3D:
			body.collision_layer = 0   # imported hull, replaced below
			body.collision_mask = 0
	var count := 0
	for mesh in room.find_children("*", "MeshInstance3D", true, false):
		var mi := mesh as MeshInstance3D
		if mi.mesh == null or not mi.is_visible_in_tree():
			continue
		var size := mi.mesh.get_aabb().size * mi.global_basis.get_scale()
		if maxf(size.x, maxf(size.y, size.z)) < MIN_SIZE:
			continue
		var shape := mi.mesh.create_trimesh_shape()
		if shape == null:
			continue
		var body := StaticBody3D.new()
		body.name = "AutoCollision"
		body.collision_layer = 1
		body.collision_mask = 0
		var col := CollisionShape3D.new()
		col.shape = shape
		body.add_child(col)
		mi.add_child(body)
		count += 1
	print("RoomCollisions: %d objects got collision" % count)
