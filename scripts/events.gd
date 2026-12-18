# scripts/events.gd  (Autoload "Events")
# Signals only, for notifying (HUD, markers, logs). Never use these for steps that
# must happen in order: the release sequence uses direct calls.
extends Node

@warning_ignore_start("unused_signal")
signal dart_grasped(dart: RigidBody3D)
signal dart_released(p0: Vector3, v_raw: Vector3, v_assisted: Vector3,
		p_hit_pred: Vector3, p_hit_assisted: Vector3, assisted: bool)
signal target_hit(hit_pos: Vector3, radial_dist: float, zone: int, points: int)
signal dart_missed(hit_pos: Vector3, reason: String)   # "floor" | "out_of_bounds"
signal assist_toggled(enabled: bool)
signal board_reset_requested()
@warning_ignore_restore("unused_signal")
