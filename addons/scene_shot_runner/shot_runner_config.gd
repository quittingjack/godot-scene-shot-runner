@tool
class_name SceneShotRunnerConfig
extends RefCounted
## Configuration parser and CLI command builder for Godot Scene Shot Runner.
## Shared by both the runtime CLI runner and the Godot Editor bottom panel.

const RUNNER_SCENE_PATH := "res://addons/scene_shot_runner/shot_runner.tscn"
const DEFAULT_OUT_PREFIX := "reports/shot"
const DEFAULT_WAIT_FRAMES := 5
const DEFAULT_SETTLE_FRAMES := 3
const DEFAULT_AUTO_FRAME_PADDING := 1.25
const DEFAULT_TURNTABLE_START_ANGLE := 35.0

var scene_path: String = ""
var out_prefix: String = DEFAULT_OUT_PREFIX
var cameras: Array[Vector3] = []
var cam_node: String = ""
var has_look_at: bool = false
var look_at: Vector3 = Vector3.ZERO
var fov: float = -1.0
var auto_frame: bool = false
var auto_frame_padding: float = DEFAULT_AUTO_FRAME_PADDING
var turntable_count: int = 0
var has_turntable_center: bool = false
var turntable_center: Vector3 = Vector3.ZERO
var turntable_radius: float = -1.0
var turntable_height: float = INF
var turntable_start_angle: float = DEFAULT_TURNTABLE_START_ANGLE
var resolution: Vector2i = Vector2i.ZERO
var wait_frames: int = DEFAULT_WAIT_FRAMES
var settle_frames: int = DEFAULT_SETTLE_FRAMES
var transparent_bg: bool = false
var show_help: bool = false
var errors: PackedStringArray = PackedStringArray()


static func from_cli_args(args: PackedStringArray) -> SceneShotRunnerConfig:
	var cfg := SceneShotRunnerConfig.new()
	var i := 0
	while i < args.size():
		var raw := args[i].strip_edges()
		if raw.is_empty():
			i += 1
			continue
		if raw == "--help" or raw == "-h":
			cfg.show_help = true
			i += 1
			continue
		if raw == "--auto-frame":
			cfg.auto_frame = true
			i += 1
			continue
		if raw == "--transparent":
			cfg.transparent_bg = true
			i += 1
			continue

		var key := ""
		var value := ""
		var has_value := false
		var eq_idx := raw.find("=")
		if eq_idx != -1:
			key = raw.substr(0, eq_idx)
			value = raw.substr(eq_idx + 1)
			has_value = true
		elif raw.begins_with("--") and i + 1 < args.size() and not args[i + 1].begins_with("--"):
			key = raw
			value = args[i + 1]
			has_value = true
			i += 1
		else:
			cfg.errors.append("Unknown or incomplete argument: '%s'" % raw)
			i += 1
			continue

		if not has_value:
			cfg.errors.append("Missing value for argument: '%s'" % key)
			i += 1
			continue

		match key:
			"--scene":
				cfg.scene_path = value.strip_edges()
			"--out":
				cfg.out_prefix = _normalize_out_prefix(value)
			"--cam":
				var parsed_cam := _parse_vector3(value)
				if parsed_cam.ok:
					cfg.cameras.append(parsed_cam.value)
				else:
					cfg.errors.append("Invalid --cam value '%s' (expected x,y,z)" % value)
			"--cam-node":
				cfg.cam_node = value.strip_edges()
			"--look-at":
				var parsed_target := _parse_vector3(value)
				if parsed_target.ok:
					cfg.has_look_at = true
					cfg.look_at = parsed_target.value
				else:
					cfg.errors.append("Invalid --look-at value '%s' (expected x,y,z)" % value)
			"--fov":
				if value.is_valid_float():
					var fov_val := value.to_float()
					if fov_val > 1.0 and fov_val < 179.0:
						cfg.fov = fov_val
					else:
						cfg.errors.append("Invalid --fov value '%s' (must be between 1 and 179)" % value)
				else:
					cfg.errors.append("Invalid --fov value '%s' (expected number)" % value)
			"--padding":
				if value.is_valid_float() and value.to_float() > 0.1:
					cfg.auto_frame_padding = value.to_float()
				else:
					cfg.errors.append("Invalid --padding value '%s' (expected positive number > 0.1)" % value)
			"--turntable":
				if value.is_valid_int() and value.to_int() >= 1:
					cfg.turntable_count = value.to_int()
				else:
					cfg.errors.append("Invalid --turntable value '%s' (expected integer >= 1)" % value)
			"--center":
				var parsed_center := _parse_vector3(value)
				if parsed_center.ok:
					cfg.has_turntable_center = true
					cfg.turntable_center = parsed_center.value
				else:
					cfg.errors.append("Invalid --center value '%s' (expected x,y,z)" % value)
			"--radius":
				if value.is_valid_float() and value.to_float() > 0.0:
					cfg.turntable_radius = value.to_float()
				else:
					cfg.errors.append("Invalid --radius value '%s' (expected positive number)" % value)
			"--height":
				if value.is_valid_float():
					cfg.turntable_height = value.to_float()
				else:
					cfg.errors.append("Invalid --height value '%s' (expected number)" % value)
			"--start-angle":
				if value.is_valid_float():
					cfg.turntable_start_angle = value.to_float()
				else:
					cfg.errors.append("Invalid --start-angle value '%s' (expected degrees)" % value)
			"--size":
				var parsed_size := _parse_resolution(value)
				if parsed_size.ok:
					cfg.resolution = parsed_size.value
				else:
					cfg.errors.append("Invalid --size value '%s' (expected WxH, e.g. 1280x720)" % value)
			"--wait-frames":
				if value.is_valid_int() and value.to_int() >= 1:
					cfg.wait_frames = value.to_int()
				else:
					cfg.errors.append("Invalid --wait-frames value '%s' (expected integer >= 1)" % value)
			"--settle-frames":
				if value.is_valid_int() and value.to_int() >= 1:
					cfg.settle_frames = value.to_int()
				else:
					cfg.errors.append("Invalid --settle-frames value '%s' (expected integer >= 1)" % value)
			_:
				cfg.errors.append("Unknown argument: '%s'" % key)
		i += 1
	return cfg


func validate() -> PackedStringArray:
	var all_errors := errors.duplicate()
	if not show_help and scene_path.is_empty():
		all_errors.append("Missing required argument: --scene=<res://path/to/scene.tscn>")
	if out_prefix.is_empty():
		all_errors.append("Output prefix (--out) cannot be empty.")
	return all_errors


func resolve_output_prefix_abs() -> String:
	var cleaned := _normalize_out_prefix(out_prefix)
	if cleaned.begins_with("res://") or cleaned.begins_with("user://"):
		return ProjectSettings.globalize_path(cleaned)
	if cleaned.is_absolute_path():
		return cleaned.replace("\\", "/")
	return ProjectSettings.globalize_path("res://" + cleaned)


func to_user_args() -> PackedStringArray:
	var args := PackedStringArray()
	if not scene_path.is_empty():
		args.append("--scene=%s" % scene_path)
	if not out_prefix.is_empty():
		args.append("--out=%s" % _normalize_out_prefix(out_prefix))
	if not cam_node.is_empty():
		args.append("--cam-node=%s" % cam_node)
	for pos in cameras:
		args.append("--cam=%s" % _format_vec3(pos))
	if has_look_at:
		args.append("--look-at=%s" % _format_vec3(look_at))
	if fov > 0.0:
		args.append("--fov=%s" % _format_num(fov))
	if auto_frame:
		args.append("--auto-frame")
		if not is_equal_approx(auto_frame_padding, DEFAULT_AUTO_FRAME_PADDING):
			args.append("--padding=%s" % _format_num(auto_frame_padding))
	if turntable_count > 0:
		args.append("--turntable=%d" % turntable_count)
		if has_turntable_center:
			args.append("--center=%s" % _format_vec3(turntable_center))
		if turntable_radius > 0.0:
			args.append("--radius=%s" % _format_num(turntable_radius))
		if not is_inf(turntable_height):
			args.append("--height=%s" % _format_num(turntable_height))
		if not is_equal_approx(turntable_start_angle, DEFAULT_TURNTABLE_START_ANGLE):
			args.append("--start-angle=%s" % _format_num(turntable_start_angle))
	if resolution.x > 0 and resolution.y > 0:
		args.append("--size=%dx%d" % [resolution.x, resolution.y])
	if wait_frames != DEFAULT_WAIT_FRAMES:
		args.append("--wait-frames=%d" % wait_frames)
	if settle_frames != DEFAULT_SETTLE_FRAMES:
		args.append("--settle-frames=%d" % settle_frames)
	if transparent_bg:
		args.append("--transparent")
	return args


func to_godot_args(project_path: String = ".", quit_after: int = 600) -> PackedStringArray:
	var args := PackedStringArray([
		"--path", project_path,
		RUNNER_SCENE_PATH,
		"--quit-after", str(quit_after),
	])
	if resolution.x > 0 and resolution.y > 0:
		args.append("--resolution")
		args.append("%dx%d" % [resolution.x, resolution.y])
	args.append("--")
	for user_arg in to_user_args():
		args.append(user_arg)
	return args


func to_cli_command(godot_bin: String = "godot", project_path: String = ".", quit_after: int = 600) -> String:
	var parts := PackedStringArray([_quote_if_needed(godot_bin)])
	for arg in to_godot_args(project_path, quit_after):
		parts.append(_quote_if_needed(arg))
	return " ".join(parts)


static func get_usage_text() -> String:
	return "\n".join([
		"Godot Scene Shot Runner - Deterministic scene screenshot tool",
		"",
		"Usage:",
		"  godot --path . %s --quit-after 600 [--resolution WxH] -- \\" % RUNNER_SCENE_PATH,
		"    --scene=<res://path/to/scene.tscn> [--out=<prefix>] [options]",
		"",
		"Options:",
		"  --scene=<path>         Required. Scene to instantiate and capture (res://...tscn).",
		"  --out=<prefix>         Output path prefix without .png (default: reports/shot).",
		"                         Accepts relative (under res://), res://, user://, or absolute paths.",
		"  --cam=x,y,z            Repeatable. Move active Camera3D to (x,y,z); saves <out>_1.png .. <out>_N.png.",
		"  --cam-node=<name|all>  Use a named Camera3D in the scene (<out>.png), or 'all' (<out>_<name>.png).",
		"  --look-at=x,y,z        Point the camera at world target (x,y,z).",
		"  --fov=<degrees>        Override Camera3D vertical field of view (1..179).",
		"  --auto-frame           Auto-frame all visible 3D geometry from a 3/4 hero angle.",
		"  --padding=<factor>     Framing margin multiplier for --auto-frame (default: 1.25).",
		"  --turntable=<N>        Capture N evenly spaced 360-degree orbit shots (<out>_turn_01.png ..).",
		"  --center=x,y,z         Orbit center for --turntable (auto-computed from scene bounds if omitted).",
		"  --radius=<float>       Orbit radius for --turntable (auto-computed if omitted).",
		"  --height=<float>       Camera world Y height for --turntable (auto-computed if omitted).",
		"  --start-angle=<deg>    Starting azimuth angle in degrees for --turntable (default: 35).",
		"  --size=WxH             Resize capture window/viewport to WxH (e.g. 1280x720).",
		"  --wait-frames=<N>      Frames to render before first capture (default: 5).",
		"  --settle-frames=<N>    Frames to render after each camera move (default: 3).",
		"  --transparent          Enable transparent viewport background.",
		"  --help, -h             Print this help text and exit.",
	])


static func _normalize_out_prefix(raw: String) -> String:
	var cleaned := raw.strip_edges().replace("\\", "/")
	if cleaned.to_lower().ends_with(".png"):
		cleaned = cleaned.substr(0, cleaned.length() - 4)
	return cleaned


static func _parse_vector3(raw: String) -> Dictionary:
	var parts := raw.split(",")
	if parts.size() != 3:
		return {"ok": false, "value": Vector3.ZERO}
	var x_s := parts[0].strip_edges()
	var y_s := parts[1].strip_edges()
	var z_s := parts[2].strip_edges()
	if not (x_s.is_valid_float() and y_s.is_valid_float() and z_s.is_valid_float()):
		return {"ok": false, "value": Vector3.ZERO}
	return {"ok": true, "value": Vector3(x_s.to_float(), y_s.to_float(), z_s.to_float())}


static func _parse_resolution(raw: String) -> Dictionary:
	var lowered := raw.strip_edges().to_lower()
	var parts := lowered.split("x")
	if parts.size() != 2:
		return {"ok": false, "value": Vector2i.ZERO}
	if not (parts[0].is_valid_int() and parts[1].is_valid_int()):
		return {"ok": false, "value": Vector2i.ZERO}
	var w := parts[0].to_int()
	var h := parts[1].to_int()
	if w < 16 or h < 16 or w > 8192 or h > 8192:
		return {"ok": false, "value": Vector2i.ZERO}
	return {"ok": true, "value": Vector2i(w, h)}


static func _format_num(v: float) -> String:
	if is_equal_approx(v, roundf(v)):
		return str(int(roundf(v)))
	var s := "%.3f" % v
	while s.ends_with("0"):
		s = s.substr(0, s.length() - 1)
	if s.ends_with("."):
		s = s.substr(0, s.length() - 1)
	return s


static func _format_vec3(v: Vector3) -> String:
	return "%s,%s,%s" % [_format_num(v.x), _format_num(v.y), _format_num(v.z)]


static func _quote_if_needed(text: String) -> String:
	if text.contains(" ") or text.contains("\t"):
		return "\"%s\"" % text
	return text
