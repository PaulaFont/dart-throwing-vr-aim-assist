class_name Ballistics
extends RefCounted

# Same integration as the physics engine (v first, then p), not the exact parabola.


static func predict(p0: Vector3, v: Vector3, target_xform: Transform3D) -> Dictionary:
	return _simulate(p0, v, target_xform, [])


static func sample_path(p0: Vector3, v: Vector3, target_xform: Transform3D) -> PackedVector3Array:
	var points := []
	_simulate(p0, v, target_xform, points)
	return PackedVector3Array(points)


## The arc of a throw with velocity v from p0 through the room: it ends on the board (inside
## the backing), on anything solid (walls, props, posters on walls), or on the floor.
## Returns {points, hit, point, normal, on_board}. hit = false if it flies off for too long.
static func aim_path(world: World3D, p0: Vector3, v0: Vector3, exclude: Array[RID] = []) -> Dictionary:
	var g := Config.gravity()
	var dt := Config.physics_dt()
	var xf := Config.target_xform
	var board_n := xf.basis.z.normalized()
	var half := Vector2(Config.BOARD_SIZE.x, Config.BOARD_SIZE.y) * 0.5
	var space := world.direct_space_state
	var points := PackedVector3Array([p0])
	var p := p0
	var v := v0
	var t := 0.0
	while t < Config.PREDICT_MAX_TIME:
		v.y -= g * dt
		var p_next := p + v * dt
		# the board (only a mesh, no collider): crossing its face inside the backing
		var d := (p - xf.origin).dot(board_n)
		var d_next := (p_next - xf.origin).dot(board_n)
		if d > 0 and d_next <= 0:
			var cross := p.lerp(p_next, d / (d - d_next))
			var on_board := to_board_plane(cross, xf)
			if absf(on_board.x) <= half.x and absf(on_board.y) <= half.y:
				points.append(cross)
				return {"points": points, "hit": true, "point": cross, "normal": board_n, "on_board": true}
		var query := PhysicsRayQueryParameters3D.create(p, p_next, 3, exclude)
		var hit := space.intersect_ray(query)
		if not hit.is_empty():
			points.append(hit.position)
			return {"points": points, "hit": true, "point": hit.position, "normal": hit.normal, "on_board": false}
		if p_next.y <= Config.FLOOR_Y:
			var floor_p := p.lerp(p_next, (p.y - Config.FLOOR_Y) / (p.y - p_next.y))
			points.append(floor_p)
			return {"points": points, "hit": true, "point": floor_p, "normal": Vector3.UP, "on_board": false}
		points.append(p_next)
		p = p_next
		t += dt
	return {"points": points, "hit": false, "point": p, "normal": Vector3.ZERO, "on_board": false}


## A plane like Config.target_xform but at `point`, facing `normal` (its +Z): lets the
## board-plane maths (predict, to_board_plane, the assist) work on any surface.
static func surface_xform(point: Vector3, normal: Vector3) -> Transform3D:
	var n := normal.normalized()
	var up := Vector3.UP if absf(n.y) < 0.95 else Vector3.FORWARD
	return Transform3D(Basis.looking_at(-n, up), point)


static func to_board_plane(world_point: Vector3, target_xform: Transform3D) -> Vector2:
	var local := target_xform.affine_inverse() * world_point
	return Vector2(local.x, local.y)


static func from_board_plane(board_point: Vector2, target_xform: Transform3D) -> Vector3:
	return target_xform * Vector3(board_point.x, board_point.y, 0)


static func _simulate(p0: Vector3, v0: Vector3, target_xform: Transform3D, points: Array) -> Dictionary:
	var g := Config.gravity()
	var dt := Config.physics_dt()
	var normal := target_xform.basis.z.normalized()
	var center := target_xform.origin

	var p := p0
	var v := v0
	var dist := (p - center).dot(normal)
	points.append(p)
	if dist <= 0:
		return _no_hit("away")

	var t := 0.0
	while t < Config.PREDICT_MAX_TIME:
		v.y -= g * dt
		var p_next := p + v * dt
		var dist_next := (p_next - center).dot(normal)

		if dist_next <= 0:
			var f := dist / (dist - dist_next)
			var hit := p.lerp(p_next, f)
			points.append(hit)
			return {"hit": true, "point": hit, "time": t + f * dt, "reason": ""}
		if p_next.y <= Config.FLOOR_Y:
			points.append(p_next)
			return _no_hit("floor")
		if v.dot(normal) >= 0 and absf(normal.y) < 0.001:
			return _no_hit("away")

		p = p_next
		dist = dist_next
		t += dt
		points.append(p)

	return _no_hit("timeout")


static func _no_hit(reason: String) -> Dictionary:
	return {"hit": false, "point": Vector3.ZERO, "time": 0.0, "reason": reason}
