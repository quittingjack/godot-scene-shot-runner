extends Node
## Automated unit + end-to-end test suite for Godot Scene Shot Runner.
##
## Run from project root:
##   godot --path . --headless res://tests/test_shot_runner.tscn --quit-after 1200
## (Can also be run windowed without --headless; child shot-runner processes always
##  launch windowed to capture real GPU-rendered PNG screenshots.)

const ShotConfig := preload("res://addons/scene_shot_runner/shot_runner_config.gd")

const DEMO_SCENE := "res://demo/demo_scene.tscn"
const TEST_OUT_REL := ".test_output"

var _passed: int = 0
var _failed: int = 0
var _project_dir: String = ""
var _test_out_abs: String = ""


func _ready() -> void:
	_run_all.call_deferred()


func _run_all() -> void:
	_project_dir = ProjectSettings.globalize_path("res://")
	_test_out_abs = ProjectSettings.globalize_path("res://" + TEST_OUT_REL)
	_clean_test_output()

	print("=== Godot Scene Shot Runner Test Suite ===")

	_test_config_parsing_and_roundtrip()
	_test_config_validation_errors()
	_test_camera_discovery_via_scene_state()
	_test_cli_help_and_error_guards()
	_test_e2e_default_camera_capture()
	_test_e2e_multi_cam_and_look_at()
	_test_e2e_named_camera_capture()
	_test_e2e_auto_frame_capture()
	_test_e2e_turntable_capture()

	_clean_test_output()

	print("=== Summary: %d passed, %d failed ===" % [_passed, _failed])
	if _failed == 0:
		print("ALL TESTS PASSED (%d/%d)" % [_passed, _passed])
		get_tree().quit(0)
	else:
		printerr("TESTS FAILED (%d failures)" % _failed)
		get_tree().quit(1)


func _assert_true(cond: bool, label: String, detail: String = "") -> bool:
	if cond:
		_passed += 1
		print("  [PASS] %s" % label)
		return true
	_failed += 1
	printerr("  [FAIL] %s%s" % [label, "" if detail.is_empty() else " — " + detail])
	return false


func _test_config_parsing_and_roundtrip() -> void:
	print("[Suite] Config CLI parsing & serialization")
	var raw_args := PackedStringArray([
		"--scene=" + DEMO_SCENE,
		"--out=reports/my_shot.png",
		"--cam=1.5,2,3.25",
		"--cam", "-4,5,6",
		"--look-at=0,2.5,0",
		"--fov=45",
		"--size=800x600",
		"--wait-frames=6",
		"--settle-frames=4",
		"--transparent",
	])
	var cfg := ShotConfig.from_cli_args(raw_args)
	_assert_true(cfg.validate().is_empty(), "Valid CLI args produce zero validation errors", str(cfg.validate()))
	_assert_true(cfg.scene_path == DEMO_SCENE, "Parses --scene path")
	_assert_true(cfg.out_prefix == "reports/my_shot", "Strips trailing .png from --out", cfg.out_prefix)
	_assert_true(cfg.cameras.size() == 2, "Parses repeatable --cam flags (both = and space forms)")
	_assert_true(cfg.cameras[0].is_equal_approx(Vector3(1.5, 2.0, 3.25)), "Parses first --cam Vector3")
	_assert_true(cfg.cameras[1].is_equal_approx(Vector3(-4.0, 5.0, 6.0)), "Parses second --cam Vector3")
	_assert_true(cfg.has_look_at and cfg.look_at.is_equal_approx(Vector3(0.0, 2.5, 0.0)), "Parses --look-at")
	_assert_true(is_equal_approx(cfg.fov, 45.0), "Parses --fov")
	_assert_true(cfg.resolution == Vector2i(800, 600), "Parses --size=800x600")
	_assert_true(cfg.wait_frames == 6 and cfg.settle_frames == 4, "Parses frame wait counts")
	_assert_true(cfg.transparent_bg, "Parses --transparent")

	var serialized := cfg.to_user_args()
	var reparsed := ShotConfig.from_cli_args(serialized)
	_assert_true(reparsed.validate().is_empty(), "Round-tripped args validate cleanly")
	_assert_true(reparsed.cameras.size() == 2 and reparsed.resolution == Vector2i(800, 600), "Round-trip preserves cameras & size")

	var cmd := cfg.to_cli_command("godot", ".", 600)
	_assert_true(cmd.contains("--quit-after 600") and cmd.contains("--resolution 800x600") and cmd.contains("--scene=" + DEMO_SCENE),
		"Builds runnable CLI command string", cmd)


func _test_config_validation_errors() -> void:
	print("[Suite] Config validation errors")
	var missing_scene := ShotConfig.from_cli_args(PackedStringArray(["--out=reports/foo"]))
	_assert_true(not missing_scene.validate().is_empty(), "Rejects missing --scene")

	var bad_flags := ShotConfig.from_cli_args(PackedStringArray([
		"--scene=" + DEMO_SCENE,
		"--cam=1,2",
		"--size=not_a_size",
		"--fov=250",
		"--turntable=0",
		"--bogus=1",
	]))
	_assert_true(bad_flags.errors.size() == 5, "Collects all 5 malformed flag errors", "got %d: %s" % [bad_flags.errors.size(), str(bad_flags.errors)])

	var help_cfg := ShotConfig.from_cli_args(PackedStringArray(["--help"]))
	_assert_true(help_cfg.show_help and help_cfg.validate().is_empty(), "--help bypasses missing --scene requirement")


func _test_camera_discovery_via_scene_state() -> void:
	print("[Suite] SceneState camera discovery")
	var packed := ResourceLoader.load(DEMO_SCENE) as PackedScene
	_assert_true(packed != null, "Demo scene loads as PackedScene")
	if packed == null:
		return
	var state := packed.get_state()
	var cams := PackedStringArray()
	for idx in state.get_node_count():
		if state.get_node_type(idx) == &"Camera3D":
			cams.append(String(state.get_node_name(idx)))
	_assert_true(cams.has("CameraHero") and cams.has("CameraFront") and cams.has("CameraTopDown") and cams.has("CameraCloseUp"),
		"Demo scene exposes all 4 named Camera3D presets", str(cams))


func _test_cli_help_and_error_guards() -> void:
	print("[Suite] CLI --help and --headless guard")
	var help_res := _exec_runner(PackedStringArray(["--help"]), true)
	_assert_true(help_res.exit_code == 0 and help_res.output.contains("Godot Scene Shot Runner"),
		"--help exits 0 and prints usage text", "exit=%d" % help_res.exit_code)

	var headless_res := _exec_runner(PackedStringArray(["--scene=" + DEMO_SCENE, "--out=" + TEST_OUT_REL + "/nope"]), true)
	_assert_true(headless_res.exit_code == 2 and headless_res.output.contains("headless"),
		"Running capture under --headless exits 2 with clear diagnostic", "exit=%d out=%s" % [headless_res.exit_code, headless_res.output])


func _test_e2e_default_camera_capture() -> void:
	print("[Suite] E2E default camera PNG capture")
	var out_rel := TEST_OUT_REL + "/e2e_hero"
	var res := _exec_runner(PackedStringArray([
		"--scene=" + DEMO_SCENE,
		"--out=" + out_rel,
		"--size=640x360",
	]), false, Vector2i(640, 360))
	_assert_true(res.exit_code == 0, "Default capture exits 0", res.output)
	_assert_true(not res.output.contains("SCRIPT ERROR") and not res.output.contains("Parse Error"),
		"Default capture has zero script/parse errors", res.output)

	var png_path := _test_out_abs.path_join("e2e_hero.png")
	_verify_rendered_png(png_path, Vector2i(640, 360), "Default hero PNG")


func _test_e2e_multi_cam_and_look_at() -> void:
	print("[Suite] E2E multi --cam + --look-at capture")
	var out_rel := TEST_OUT_REL + "/e2e_multi"
	var res := _exec_runner(PackedStringArray([
		"--scene=" + DEMO_SCENE,
		"--out=" + out_rel,
		"--cam=10.4,7.2,11.4",
		"--cam=-10.4,7.2,-11.4",
		"--look-at=0,2.4,0",
		"--size=480x270",
	]), false, Vector2i(480, 270))
	_assert_true(res.exit_code == 0, "Multi-cam capture exits 0", res.output)

	var p1 := _test_out_abs.path_join("e2e_multi_1.png")
	var p2 := _test_out_abs.path_join("e2e_multi_2.png")
	var img1 := _verify_rendered_png(p1, Vector2i(480, 270), "Multi-cam shot 1")
	var img2 := _verify_rendered_png(p2, Vector2i(480, 270), "Multi-cam shot 2")
	if img1 != null and img2 != null:
		var diff := _compute_mean_abs_diff(img1, img2)
		_assert_true(diff > 0.02, "Opposite camera positions produce visually distinct renders", "diff=%.4f" % diff)


func _test_e2e_named_camera_capture() -> void:
	print("[Suite] E2E --cam-node named camera capture")
	var out_rel := TEST_OUT_REL + "/e2e_topdown"
	var res := _exec_runner(PackedStringArray([
		"--scene=" + DEMO_SCENE,
		"--out=" + out_rel,
		"--cam-node=CameraTopDown",
		"--size=480x270",
	]), false, Vector2i(480, 270))
	_assert_true(res.exit_code == 0, "Named camera capture exits 0", res.output)
	var top_img := _verify_rendered_png(_test_out_abs.path_join("e2e_topdown.png"), Vector2i(480, 270), "Named CameraTopDown PNG")
	var front_img := Image.load_from_file(_test_out_abs.path_join("e2e_multi_1.png"))
	if top_img != null and front_img != null:
		var diff := _compute_mean_abs_diff(top_img, front_img)
		_assert_true(diff > 0.05, "CameraTopDown differs substantially from 3/4 view", "diff=%.4f" % diff)


func _test_e2e_auto_frame_capture() -> void:
	print("[Suite] E2E --auto-frame capture")
	var out_rel := TEST_OUT_REL + "/e2e_auto"
	var res := _exec_runner(PackedStringArray([
		"--scene=" + DEMO_SCENE,
		"--out=" + out_rel,
		"--auto-frame",
		"--size=480x270",
	]), false, Vector2i(480, 270))
	_assert_true(res.exit_code == 0, "Auto-frame capture exits 0", res.output)
	_verify_rendered_png(_test_out_abs.path_join("e2e_auto.png"), Vector2i(480, 270), "Auto-frame PNG")


func _test_e2e_turntable_capture() -> void:
	print("[Suite] E2E --turntable=3 orbit capture")
	var out_rel := TEST_OUT_REL + "/e2e_turn"
	var res := _exec_runner(PackedStringArray([
		"--scene=" + DEMO_SCENE,
		"--out=" + out_rel,
		"--turntable=3",
		"--size=320x180",
	]), false, Vector2i(320, 180))
	_assert_true(res.exit_code == 0, "Turntable capture exits 0", res.output)

	var imgs: Array[Image] = []
	for i in range(1, 4):
		var path := _test_out_abs.path_join("e2e_turn_turn_%02d.png" % i)
		imgs.append(_verify_rendered_png(path, Vector2i(320, 180), "Turntable shot %d" % i))

	if imgs.size() == 3 and imgs[0] != null and imgs[1] != null:
		var diff := _compute_mean_abs_diff(imgs[0], imgs[1])
		_assert_true(diff > 0.015, "Consecutive turntable angles differ visually", "diff=%.4f" % diff)


func _exec_runner(user_args: PackedStringArray, headless: bool, resolution: Vector2i = Vector2i.ZERO) -> Dictionary:
	var godot_args := PackedStringArray(["--path", _project_dir])
	if headless:
		godot_args.append("--headless")
	godot_args.append(ShotConfig.RUNNER_SCENE_PATH)
	godot_args.append("--quit-after")
	godot_args.append("600")
	if resolution.x > 0 and resolution.y > 0 and not headless:
		godot_args.append("--resolution")
		godot_args.append("%dx%d" % [resolution.x, resolution.y])
	godot_args.append("--")
	for a in user_args:
		godot_args.append(a)

	var exe := OS.get_executable_path()
	var output := []
	var exit_code := OS.execute(exe, godot_args, output, true)
	var joined := "\n".join(PackedStringArray(output))
	return {"exit_code": exit_code, "output": joined}


func _verify_rendered_png(abs_path: String, expected_size: Vector2i, label: String) -> Image:
	var exists := FileAccess.file_exists(abs_path)
	if not _assert_true(exists, "%s file exists on disk" % label, abs_path):
		return null
	var img := Image.load_from_file(abs_path)
	if not _assert_true(img != null and not img.is_empty(), "%s decodes as valid PNG" % label):
		return null
	_assert_true(img.get_size() == expected_size, "%s dimensions match %dx%d" % [label, expected_size.x, expected_size.y],
		"got %s" % str(img.get_size()))
	var stats := _compute_image_variance(img)
	_assert_true(stats.luma_stddev > 0.04 and stats.distinct_buckets >= 20,
		"%s has non-blank 3D pixel variance" % label,
		"stddev=%.4f buckets=%d" % [stats.luma_stddev, stats.distinct_buckets])
	return img


func _compute_image_variance(img: Image) -> Dictionary:
	var w := img.get_width()
	var h := img.get_height()
	var step_x := maxi(1, w / 48)
	var step_y := maxi(1, h / 27)
	var lumas: Array[float] = []
	var buckets := {}
	var sum := 0.0
	var y := 0
	while y < h:
		var x := 0
		while x < w:
			var c := img.get_pixel(x, y)
			var luma := 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
			lumas.append(luma)
			sum += luma
			var key := "%d_%d_%d" % [int(c.r * 15.0), int(c.g * 15.0), int(c.b * 15.0)]
			buckets[key] = true
			x += step_x
		y += step_y
	var mean := sum / maxf(float(lumas.size()), 1.0)
	var var_sum := 0.0
	for l in lumas:
		var d := l - mean
		var_sum += d * d
	var stddev := sqrt(var_sum / maxf(float(lumas.size()), 1.0))
	return {"luma_stddev": stddev, "distinct_buckets": buckets.size()}


func _compute_mean_abs_diff(a: Image, b: Image) -> float:
	var w := mini(a.get_width(), b.get_width())
	var h := mini(a.get_height(), b.get_height())
	var step_x := maxi(1, w / 48)
	var step_y := maxi(1, h / 27)
	var total := 0.0
	var count := 0
	var y := 0
	while y < h:
		var x := 0
		while x < w:
			var ca := a.get_pixel(x, y)
			var cb := b.get_pixel(x, y)
			total += (absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b)) / 3.0
			count += 1
			x += step_x
		y += step_y
	return total / maxf(float(count), 1.0)


func _clean_test_output() -> void:
	if not DirAccess.dir_exists_absolute(_test_out_abs):
		return
	var dir := DirAccess.open(_test_out_abs)
	if dir == null:
		return
	dir.list_dir_begin()
	var fname := dir.get_next()
	while not fname.is_empty():
		if not dir.current_is_dir():
			dir.remove(fname)
		fname = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(_test_out_abs)
