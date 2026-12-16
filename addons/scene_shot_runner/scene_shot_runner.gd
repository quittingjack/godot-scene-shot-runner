extends Node
## Universal deterministic scene screenshot runner for Godot 4.7.
##
## Launch via CLI:
##   godot --path . res://addons/scene_shot_runner/shot_runner.tscn --quit-after 600 --resolution 1280x720 -- \
##     --scene=res://demo/demo_scene.tscn --out=reports/demo_hero
##
## Pass -- --help to print all supported options.

const ShotConfig := preload("res://addons/scene_shot_runner/shot_runner_config.gd")

const FALLBACK_CAMERA_NAME := "_ShotRunnerFallbackCamera"


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var config := ShotConfig.from_cli_args(OS.get_cmdline_user_args())
	if config.show_help:
		print(ShotConfig.get_usage_text())
		get_tree().quit(0)
		return

	var validation_errors := config.validate()
	if not validation_errors.is_empty():
		for err_msg in validation_errors:
			push_error("[SceneShotRunner] %s" % err_msg)
			printerr("[SceneShotRunner] ERROR: %s" % err_msg)
		print("\n" + ShotConfig.get_usage_text())
		get_tree().quit(1)
		return

	if DisplayServer.get_name() == "headless":
		var msg := "[SceneShotRunner] ERROR: Cannot capture GPU frames under --headless (dummy renderer). Remove --headless and run windowed with --quit-after 600 (or use Xvfb on headless Linux)."
		push_error(msg)
		printerr(msg)
		get_tree().quit(2)
		return

	if config.transparent_bg:
		get_viewport().transparent_bg = true

	if config.resolution.x > 0 and config.resolution.y > 0:
		var win := get_window()
		if win != null and win.size != config.resolution:
			win.size = config.resolution
			await _wait_frames(2)

	if not ResourceLoader.exists(config.scene_path):
		var missing_msg := "[SceneShotRunner] ERROR: Scene not found: %s" % config.scene_path
		push_error(missing_msg)
		printerr(missing_msg)
		get_tree().quit(1)
		return

	var packed := load(config.scene_path) as PackedScene
	if packed == null:
		var load_msg := "[SceneShotRunner] ERROR: Failed to load PackedScene: %s" % config.scene_path
		push_error(load_msg)
		printerr(load_msg)
		get_tree().quit(1)
		return

	var scene_inst := packed.instantiate()
	if scene_inst == null:
		var inst_msg := "[SceneShotRunner] ERROR: Failed to instantiate scene: %s" % config.scene_path
		push_error(inst_msg)
		printerr(inst_msg)
		get_tree().quit(1)
		return

	add_child(scene_inst)
	await _wait_frames(config.wait_frames)

	var out_prefix_abs := config.resolve_output_prefix_abs()
	var saved_count := 0
	var ok := true

	if config.turntable_count > 0:
		var result := await _capture_turntable(scene_inst, config, out_prefix_abs)
		ok = result.ok
		saved_count = result.count
	elif not config.cam_node.is_empty():
		var result := await _capture_named_cameras(scene_inst, config, out_prefix_abs)
		ok = result.ok
		saved_count = result.count
	elif not config.cameras.is_empty():
		var result := await _capture_camera_positions(scene_inst, config, out_prefix_abs)
		ok = result.ok
		saved_count = result.count
	elif config.auto_frame:
		var cam := _ensure_camera_3d(scene_inst, config)
		_apply_auto_frame(cam, scene_inst, config.auto_frame_padding)
		await _wait_frames(config.settle_frames)
		ok = _save_viewport_png(out_prefix_abs + ".png", config.resolution)
		saved_count = 1 if ok else 0
	else:
		var active_cam := get_viewport().get_camera_3d()
		if active_cam == null and _has_3d_geometry(scene_inst):
			active_cam = _ensure_camera_3d(scene_inst, config)
			_apply_auto_frame(active_cam, scene_inst, config.auto_frame_padding)
			await _wait_frames(config.settle_frames)
		elif active_cam != null:
			var moved := false
			if config.fov > 0.0:
				active_cam.fov = config.fov
				moved = true
			if config.has_look_at:
				safe_look_at(active_cam, config.look_at)
				moved = true
			if moved:
				await _wait_frames(config.settle_frames)
		ok = _save_viewport_png(out_prefix_abs + ".png", config.resolution)
		saved_count = 1 if ok else 0

	if ok:
		print("[SceneShotRunner] Done: captured %d shot(s)." % saved_count)
		get_tree().quit(0)
	else:
		printerr("[SceneShotRunner] Failed during capture.")
		get_tree().quit(1)


func _capture_camera_positions(scene_inst: Node, config: SceneShotRunnerConfig, out_prefix_abs: String) -> Dictionary:
	var cam := _ensure_camera_3d(scene_inst, config)
	var saved := 0
	for i in config.cameras.size():
		cam.global_position = config.cameras[i]
		if config.has_look_at:
			safe_look_at(cam, config.look_at)
		await _wait_frames(config.settle_frames)
		var out_path := "%s_%d.png" % [out_prefix_abs, i + 1]
		if not _save_viewport_png(out_path, config.resolution):
			return {"ok": false, "count": saved}
		saved += 1
	return {"ok": true, "count": saved}


func _capture_named_cameras(scene_inst: Node, config: SceneShotRunnerConfig, out_prefix_abs: String) -> Dictionary:
	var all_cams := _find_all_cameras(scene_inst)
	if all_cams.is_empty():
		var msg := "[SceneShotRunner] ERROR: No Camera3D nodes found in scene '%s'." % config.scene_path
		push_error(msg)
		printerr(msg)
		return {"ok": false, "count": 0}

	if config.cam_node.to_lower() == "all":
		var saved := 0
		for cam in all_cams:
			cam.make_current()
			if config.fov > 0.0:
				cam.fov = config.fov
			if config.has_look_at:
				safe_look_at(cam, config.look_at)
			await _wait_frames(config.settle_frames)
			var safe_name := _sanitize_filename(String(cam.name))
			var out_path := "%s_%s.png" % [out_prefix_abs, safe_name]
			if not _save_viewport_png(out_path, config.resolution):
				return {"ok": false, "count": saved}
			saved += 1
		return {"ok": true, "count": saved}

	var target_cam := _find_camera_by_name_or_path(scene_inst, all_cams, config.cam_node)
	if target_cam == null:
		var names := PackedStringArray()
		for cam in all_cams:
			names.append(String(cam.name))
		var msg := "[SceneShotRunner] ERROR: Camera3D '%s' not found. Available cameras: %s" % [
			config.cam_node, ", ".join(names)
		]
		push_error(msg)
		printerr(msg)
		return {"ok": false, "count": 0}

	target_cam.make_current()
	if config.fov > 0.0:
		target_cam.fov = config.fov
	if config.has_look_at:
		safe_look_at(target_cam, config.look_at)
	await _wait_frames(config.settle_frames)
	var ok := _save_viewport_png(out_prefix_abs + ".png", config.resolution)
	return {"ok": ok, "count": 1 if ok else 0}


func _capture_turntable(scene_inst: Node, config: SceneShotRunnerConfig, out_prefix_abs: String) -> Dictionary:
	var cam := _ensure_camera_3d(scene_inst, config)
	var bounds := _compute_scene_bounds(scene_inst)

	var center := Vector3.ZERO
	if config.has_turntable_center:
		center = config.turntable_center
	elif config.has_look_at:
		center = config.look_at
	elif bounds.valid:
		center = bounds.aabb.get_center()

	var auto_dist := _compute_framing_distance(cam, bounds, config.auto_frame_padding)
	var radius := config.turntable_radius if config.turntable_radius > 0.0 else auto_dist * cos(deg_to_rad(24.0))
	var height := config.turntable_height if not is_inf(config.turntable_height) else center.y + auto_dist * sin(deg_to_rad(24.0))
	var look_target := config.look_at if config.has_look_at else center

	var saved := 0
	for i in config.turntable_count:
		var angle_deg := config.turntable_start_angle + (360.0 * float(i) / float(config.turntable_count))
		var angle_rad := deg_to_rad(angle_deg)
		cam.global_position = Vector3(
			center.x + sin(angle_rad) * radius,
			height,
			center.z + cos(angle_rad) * radius
		)
		safe_look_at(cam, look_target)
		await _wait_frames(config.settle_frames)
		var out_path := "%s_turn_%02d.png" % [out_prefix_abs, i + 1]
		if not _save_viewport_png(out_path, config.resolution):
			return {"ok": false, "count": saved}
		saved += 1
	return {"ok": true, "count": saved}


func _ensure_camera_3d(scene_inst: Node, config: SceneShotRunnerConfig) -> Camera3D:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		var existing := _find_all_cameras(scene_inst)
		if not existing.is_empty():
			cam = existing[0]
			cam.make_current()
	if cam == null:
		cam = Camera3D.new()
		cam.name = FALLBACK_CAMERA_NAME
		cam.near = 0.05
		cam.far = 4000.0
		cam.fov = 50.0
		add_child(cam)
		cam.make_current()
	if config.fov > 0.0:
		cam.fov = config.fov
	return cam


func _apply_auto_frame(cam: Camera3D, scene_inst: Node, padding: float) -> void:
	var bounds := _compute_scene_bounds(scene_inst)
	var center: Vector3 = bounds.aabb.get_center() if bounds.valid else Vector3.ZERO
	var yaw := deg_to_rad(35.0)
	var pitch := deg_to_rad(25.0)
	var back_dir := Vector3(
		sin(yaw) * cos(pitch),
		sin(pitch),
		cos(yaw) * cos(pitch)
	).normalized()
	var dist := _compute_framing_distance_along(cam, bounds, back_dir, padding)
	cam.global_position = center + back_dir * dist
	safe_look_at(cam, center)


func _compute_framing_distance(cam: Camera3D, bounds: Dictionary, padding: float) -> float:
	var back_dir := Vector3(sin(deg_to_rad(35.0)) * cos(deg_to_rad(24.0)), sin(deg_to_rad(24.0)), cos(deg_to_rad(35.0)) * cos(deg_to_rad(24.0))).normalized()
	return _compute_framing_distance_along(cam, bounds, back_dir, padding)


func _compute_framing_distance_along(cam: Camera3D, bounds: Dictionary, back_dir: Vector3, padding: float) -> float:
	if not bounds.valid:
		return 10.0
	var aabb: AABB = bounds.aabb
	var center := aabb.get_center()
	var vp_size := get_viewport().get_visible_rect().size
	var aspect := vp_size.x / maxf(vp_size.y, 1.0)
	var tan_half_v := maxf(tan(deg_to_rad(clampf(cam.fov, 10.0, 160.0)) * 0.5), 0.05)
	var tan_half_h := tan_half_v * aspect

	var up_ref := Vector3.UP if absf(back_dir.dot(Vector3.UP)) < 0.995 else Vector3.FORWARD
	var right_dir := up_ref.cross(back_dir).normalized()
	var up_dir := back_dir.cross(right_dir).normalized()

	var p := aabb.position
	var s := aabb.size
	var required_dist := 1.0
	for dx in [0.0, s.x]:
		for dy in [0.0, s.y]:
			for dz in [0.0, s.z]:
				var rel := (p + Vector3(dx, dy, dz)) - center
				var z_toward_cam := rel.dot(back_dir)
				var req_v := (absf(rel.dot(up_dir)) * padding) / tan_half_v + z_toward_cam
				var req_h := (absf(rel.dot(right_dir)) * padding) / tan_half_h + z_toward_cam
				required_dist = maxf(required_dist, maxf(req_v, req_h))
	return maxf(required_dist, 1.0)


func _compute_scene_bounds(root: Node) -> Dictionary:
	var has_bounds := false
	var combined := AABB()
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is GeometryInstance3D:
			var geom := node as GeometryInstance3D
			if geom.is_visible_in_tree():
				var local_aabb := geom.get_aabb()
				if local_aabb.size.length_squared() > 1e-8:
					var world_aabb := _transform_aabb(local_aabb, geom.global_transform)
					if not has_bounds:
						combined = world_aabb
						has_bounds = true
					else:
						combined = combined.merge(world_aabb)
		for child in node.get_children():
			stack.append(child)
	return {"valid": has_bounds, "aabb": combined}


static func _transform_aabb(aabb: AABB, xform: Transform3D) -> AABB:
	var p := aabb.position
	var s := aabb.size
	var first := xform * p
	var result := AABB(first, Vector3.ZERO)
	for dx in [0.0, s.x]:
		for dy in [0.0, s.y]:
			for dz in [0.0, s.z]:
				result = result.expand(xform * (p + Vector3(dx, dy, dz)))
	return result


func _has_3d_geometry(root: Node) -> bool:
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is GeometryInstance3D:
			return true
		for child in node.get_children():
			stack.append(child)
	return false


func _find_all_cameras(root: Node) -> Array[Camera3D]:
	var result: Array[Camera3D] = []
	_collect_cameras(root, result)
	return result


func _collect_cameras(node: Node, out_list: Array[Camera3D]) -> void:
	if node is Camera3D:
		out_list.append(node as Camera3D)
	for child in node.get_children():
		_collect_cameras(child, out_list)


func _find_camera_by_name_or_path(root: Node, all_cams: Array[Camera3D], query: String) -> Camera3D:
	var direct := root.get_node_or_null(NodePath(query))
	if direct is Camera3D:
		return direct as Camera3D
	var q_lower := query.to_lower()
	for cam in all_cams:
		if String(cam.name).to_lower() == q_lower:
			return cam
	return null


func _save_viewport_png(abs_path: String, requested_size: Vector2i) -> bool:
	var tex := get_viewport().get_texture()
	if tex == null:
		printerr("[SceneShotRunner] ERROR: Viewport texture is null.")
		return false
	var img := tex.get_image()
	if img == null or img.is_empty():
		printerr("[SceneShotRunner] ERROR: Captured image is empty.")
		return false
	if requested_size.x > 0 and requested_size.y > 0 and img.get_size() != requested_size:
		img.resize(requested_size.x, requested_size.y, Image.INTERPOLATE_LANCZOS)

	var parent_dir := abs_path.get_base_dir()
	if not parent_dir.is_empty():
		var mk_err := DirAccess.make_dir_recursive_absolute(parent_dir)
		if mk_err != OK and mk_err != ERR_ALREADY_EXISTS:
			printerr("[SceneShotRunner] ERROR: Failed to create output directory '%s' (err %d)" % [parent_dir, mk_err])
			return false

	var save_err := img.save_png(abs_path)
	if save_err != OK:
		printerr("[SceneShotRunner] ERROR: Failed to save PNG '%s' (err %d)" % [abs_path, save_err])
		return false

	print("[SceneShotRunner] Saved: %s (%dx%d)" % [abs_path, img.get_width(), img.get_height()])
	return true


func _wait_frames(count: int) -> void:
	var n := maxi(count, 1)
	for _i in n:
		await get_tree().process_frame


static func safe_look_at(cam: Camera3D, target: Vector3) -> void:
	var dir := target - cam.global_position
	if dir.length_squared() < 1e-6:
		return
	var norm_dir := dir.normalized()
	var up := Vector3.UP
	if absf(norm_dir.dot(Vector3.UP)) > 0.995:
		up = Vector3.FORWARD
	cam.look_at(target, up)


static func _sanitize_filename(name_text: String) -> String:
	var out := ""
	for i in name_text.length():
		var ch := name_text.substr(i, 1)
		if (ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9") or ch == "_" or ch == "-":
			out += ch
		else:
			out += "_"
	return out if not out.is_empty() else "camera"
