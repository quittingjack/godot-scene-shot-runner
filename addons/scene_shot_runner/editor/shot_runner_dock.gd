@tool
extends Control
## Bottom-panel Editor UI for Godot Scene Shot Runner.
## Lets developers pick a scene, camera mode/preset, and resolution, capture a PNG
## immediately via the exact CLI runner, preview the output, and copy the CLI command.

const ShotConfig := preload("res://addons/scene_shot_runner/shot_runner_config.gd")

enum CameraMode {
	SCENE_DEFAULT = 0,
	NAMED_CAMERA = 1,
	CUSTOM_CAMERA = 2,
	AUTO_FRAME = 3,
	TURNTABLE = 4,
}

const RES_PRESETS: Array[Dictionary] = [
	{"label": "1280 x 720 (HD)", "size": Vector2i(1280, 720)},
	{"label": "1920 x 1080 (Full HD)", "size": Vector2i(1920, 1080)},
	{"label": "1024 x 1024 (Square)", "size": Vector2i(1024, 1024)},
	{"label": "800 x 600 (Compact)", "size": Vector2i(800, 600)},
	{"label": "Custom", "size": Vector2i.ZERO},
]

const CAPTURE_TIMEOUT_SEC := 45.0

var _scene_edit: LineEdit
var _file_dialog: EditorFileDialog
var _mode_option: OptionButton

var _named_cam_box: VBoxContainer
var _cam_node_option: OptionButton
var _discovered_cameras: PackedStringArray = PackedStringArray()

var _custom_cam_box: VBoxContainer
var _cam_x: SpinBox
var _cam_y: SpinBox
var _cam_z: SpinBox
var _look_at_check: CheckBox
var _look_x: SpinBox
var _look_y: SpinBox
var _look_z: SpinBox
var _fov_check: CheckBox
var _fov_spin: SpinBox

var _auto_frame_box: VBoxContainer
var _padding_spin: SpinBox

var _turntable_box: VBoxContainer
var _turn_count_spin: SpinBox
var _turn_start_spin: SpinBox
var _turn_auto_check: CheckBox
var _turn_radius_spin: SpinBox
var _turn_height_spin: SpinBox

var _res_option: OptionButton
var _width_spin: SpinBox
var _height_spin: SpinBox
var _out_edit: LineEdit
var _wait_frames_spin: SpinBox
var _transparent_check: CheckBox

var _capture_btn: Button
var _cancel_btn: Button

var _prev_btn: Button
var _next_btn: Button
var _preview_info_label: Label
var _preview_rect: TextureRect
var _cli_edit: LineEdit
var _copy_btn: Button
var _status_label: Label

var _poll_timer: Timer
var _active_pid: int = -1
var _capture_start_msec: int = 0
var _capture_start_unix: int = 0
var _expected_files: PackedStringArray = PackedStringArray()
var _capture_out_prefix_abs: String = ""
var _capture_is_all_cams: bool = false
var _post_exit_grace_ticks: int = 0

var _captured_files: PackedStringArray = PackedStringArray()
var _current_preview_idx: int = -1


func _ready() -> void:
	custom_minimum_size = Vector2(0, 310)
	_build_ui()
	_init_default_scene()
	_update_mode_visibility()
	_refresh_cli_preview()


func cleanup() -> void:
	if _poll_timer != null:
		_poll_timer.stop()
	if _active_pid > 0 and OS.is_process_running(_active_pid):
		OS.kill(_active_pid)
	_active_pid = -1


func _build_ui() -> void:
	var root_split := HSplitContainer.new()
	root_split.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_split.offset_left = 6
	root_split.offset_top = 6
	root_split.offset_right = -6
	root_split.offset_bottom = -6
	add_child(root_split)

	# --- Left pane: controls ---
	var left_scroll := ScrollContainer.new()
	left_scroll.custom_minimum_size = Vector2(440, 0)
	left_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root_split.add_child(left_scroll)

	var left_box := VBoxContainer.new()
	left_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_box.add_theme_constant_override("separation", 6)
	left_scroll.add_child(left_box)

	var title_lbl := Label.new()
	title_lbl.text = "Scene Shot Runner"
	title_lbl.add_theme_font_size_override("font_size", 15)
	left_box.add_child(title_lbl)

	# Target Scene row
	left_box.add_child(_make_section_label("Target Scene"))
	var scene_row := HBoxContainer.new()
	left_box.add_child(scene_row)

	_scene_edit = LineEdit.new()
	_scene_edit.placeholder_text = "res://demo/demo_scene.tscn"
	_scene_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scene_edit.text_changed.connect(_on_scene_text_changed)
	scene_row.add_child(_scene_edit)

	var use_current_btn := Button.new()
	use_current_btn.text = "Use Current"
	use_current_btn.tooltip_text = "Use the scene currently open in the Godot Editor."
	use_current_btn.pressed.connect(_on_use_current_scene)
	scene_row.add_child(use_current_btn)

	var browse_btn := Button.new()
	browse_btn.text = "Browse..."
	browse_btn.pressed.connect(_on_browse_scene)
	scene_row.add_child(browse_btn)

	# Camera Mode selector
	left_box.add_child(_make_section_label("Camera Mode"))
	_mode_option = OptionButton.new()
	_mode_option.add_item("Scene Default Camera", CameraMode.SCENE_DEFAULT)
	_mode_option.add_item("Named Camera in Scene", CameraMode.NAMED_CAMERA)
	_mode_option.add_item("Custom Position & Look-At", CameraMode.CUSTOM_CAMERA)
	_mode_option.add_item("Auto-Frame (Fit 3D Bounds)", CameraMode.AUTO_FRAME)
	_mode_option.add_item("Turntable Orbit (360 deg)", CameraMode.TURNTABLE)
	_mode_option.item_selected.connect(_on_mode_changed)
	left_box.add_child(_mode_option)

	# Sub-panel: Named Camera
	_named_cam_box = VBoxContainer.new()
	left_box.add_child(_named_cam_box)
	var named_row := HBoxContainer.new()
	_named_cam_box.add_child(named_row)
	var named_lbl := Label.new()
	named_lbl.text = "Camera:"
	named_row.add_child(named_lbl)
	_cam_node_option = OptionButton.new()
	_cam_node_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cam_node_option.item_selected.connect(func(_idx: int) -> void: _refresh_cli_preview())
	named_row.add_child(_cam_node_option)
	var rescan_btn := Button.new()
	rescan_btn.text = "Rescan"
	rescan_btn.pressed.connect(_scan_cameras_in_scene)
	named_row.add_child(rescan_btn)

	# Sub-panel: Custom Camera
	_custom_cam_box = VBoxContainer.new()
	left_box.add_child(_custom_cam_box)

	var preset_row := HBoxContainer.new()
	_custom_cam_box.add_child(preset_row)
	var preset_lbl := Label.new()
	preset_lbl.text = "Presets:"
	preset_row.add_child(preset_lbl)
	_add_preset_button(preset_row, "Hero 3/4", Vector3(10.4, 7.2, 11.4), Vector3(0.0, 2.4, 0.0))
	_add_preset_button(preset_row, "Front", Vector3(0.0, 4.5, 15.2), Vector3(0.0, 2.6, 0.0))
	_add_preset_button(preset_row, "Side", Vector3(15.2, 4.5, 0.0), Vector3(0.0, 2.6, 0.0))
	_add_preset_button(preset_row, "Top-Down", Vector3(0.0, 17.5, 0.6), Vector3(0.0, 0.4, 0.0))

	var pos_row := HBoxContainer.new()
	_custom_cam_box.add_child(pos_row)
	var pos_lbl := Label.new()
	pos_lbl.text = "Pos:"
	pos_lbl.custom_minimum_size = Vector2(56, 0)
	pos_row.add_child(pos_lbl)
	_cam_x = _make_coord_spin(9.0)
	_cam_y = _make_coord_spin(6.0)
	_cam_z = _make_coord_spin(10.5)
	pos_row.add_child(_cam_x)
	pos_row.add_child(_cam_y)
	pos_row.add_child(_cam_z)

	var look_row := HBoxContainer.new()
	_custom_cam_box.add_child(look_row)
	_look_at_check = CheckBox.new()
	_look_at_check.text = "Look At"
	_look_at_check.button_pressed = true
	_look_at_check.toggled.connect(_on_custom_toggles_changed)
	look_row.add_child(_look_at_check)
	_look_x = _make_coord_spin(0.0)
	_look_y = _make_coord_spin(1.6)
	_look_z = _make_coord_spin(0.0)
	look_row.add_child(_look_x)
	look_row.add_child(_look_y)
	look_row.add_child(_look_z)

	var fov_row := HBoxContainer.new()
	_custom_cam_box.add_child(fov_row)
	_fov_check = CheckBox.new()
	_fov_check.text = "Override FOV"
	_fov_check.button_pressed = false
	_fov_check.toggled.connect(_on_custom_toggles_changed)
	fov_row.add_child(_fov_check)
	_fov_spin = SpinBox.new()
	_fov_spin.min_value = 10.0
	_fov_spin.max_value = 120.0
	_fov_spin.step = 1.0
	_fov_spin.value = 45.0
	_fov_spin.editable = false
	_fov_spin.value_changed.connect(func(_v: float) -> void: _refresh_cli_preview())
	fov_row.add_child(_fov_spin)

	# Sub-panel: Auto-Frame
	_auto_frame_box = VBoxContainer.new()
	left_box.add_child(_auto_frame_box)
	var pad_row := HBoxContainer.new()
	_auto_frame_box.add_child(pad_row)
	var pad_lbl := Label.new()
	pad_lbl.text = "Framing Padding:"
	pad_row.add_child(pad_lbl)
	_padding_spin = SpinBox.new()
	_padding_spin.min_value = 0.5
	_padding_spin.max_value = 3.0
	_padding_spin.step = 0.05
	_padding_spin.value = 1.25
	_padding_spin.value_changed.connect(func(_v: float) -> void: _refresh_cli_preview())
	pad_row.add_child(_padding_spin)

	# Sub-panel: Turntable
	_turntable_box = VBoxContainer.new()
	left_box.add_child(_turntable_box)
	var turn_row1 := HBoxContainer.new()
	_turntable_box.add_child(turn_row1)
	var cnt_lbl := Label.new()
	cnt_lbl.text = "Shots:"
	turn_row1.add_child(cnt_lbl)
	_turn_count_spin = SpinBox.new()
	_turn_count_spin.min_value = 2
	_turn_count_spin.max_value = 36
	_turn_count_spin.step = 1
	_turn_count_spin.value = 4
	_turn_count_spin.value_changed.connect(func(_v: float) -> void: _refresh_cli_preview())
	turn_row1.add_child(_turn_count_spin)

	var ang_lbl := Label.new()
	ang_lbl.text = "Start Deg:"
	turn_row1.add_child(ang_lbl)
	_turn_start_spin = SpinBox.new()
	_turn_start_spin.min_value = -360.0
	_turn_start_spin.max_value = 360.0
	_turn_start_spin.step = 5.0
	_turn_start_spin.value = 35.0
	_turn_start_spin.value_changed.connect(func(_v: float) -> void: _refresh_cli_preview())
	turn_row1.add_child(_turn_start_spin)

	_turn_auto_check = CheckBox.new()
	_turn_auto_check.text = "Auto Radius & Height from Scene Bounds"
	_turn_auto_check.button_pressed = true
	_turn_auto_check.toggled.connect(_on_turntable_auto_toggled)
	_turntable_box.add_child(_turn_auto_check)

	var turn_row2 := HBoxContainer.new()
	_turntable_box.add_child(turn_row2)
	var rad_lbl := Label.new()
	rad_lbl.text = "Radius:"
	turn_row2.add_child(rad_lbl)
	_turn_radius_spin = SpinBox.new()
	_turn_radius_spin.min_value = 0.5
	_turn_radius_spin.max_value = 500.0
	_turn_radius_spin.step = 0.5
	_turn_radius_spin.value = 12.0
	_turn_radius_spin.editable = false
	_turn_radius_spin.value_changed.connect(func(_v: float) -> void: _refresh_cli_preview())
	turn_row2.add_child(_turn_radius_spin)

	var hgt_lbl := Label.new()
	hgt_lbl.text = "Height Y:"
	turn_row2.add_child(hgt_lbl)
	_turn_height_spin = SpinBox.new()
	_turn_height_spin.min_value = -200.0
	_turn_height_spin.max_value = 200.0
	_turn_height_spin.step = 0.5
	_turn_height_spin.value = 5.5
	_turn_height_spin.editable = false
	_turn_height_spin.value_changed.connect(func(_v: float) -> void: _refresh_cli_preview())
	turn_row2.add_child(_turn_height_spin)

	# Resolution & Output section
	left_box.add_child(_make_section_label("Resolution & Output"))
	var res_row := HBoxContainer.new()
	left_box.add_child(res_row)
	_res_option = OptionButton.new()
	for idx in RES_PRESETS.size():
		_res_option.add_item(RES_PRESETS[idx].label, idx)
	_res_option.item_selected.connect(_on_res_preset_changed)
	res_row.add_child(_res_option)

	_width_spin = SpinBox.new()
	_width_spin.min_value = 64
	_width_spin.max_value = 4096
	_width_spin.step = 16
	_width_spin.value = 1280
	_width_spin.editable = false
	_width_spin.value_changed.connect(func(_v: float) -> void: _refresh_cli_preview())
	res_row.add_child(_width_spin)

	var x_lbl := Label.new()
	x_lbl.text = "x"
	res_row.add_child(x_lbl)

	_height_spin = SpinBox.new()
	_height_spin.min_value = 64
	_height_spin.max_value = 4096
	_height_spin.step = 16
	_height_spin.value = 720
	_height_spin.editable = false
	_height_spin.value_changed.connect(func(_v: float) -> void: _refresh_cli_preview())
	res_row.add_child(_height_spin)

	var out_row := HBoxContainer.new()
	left_box.add_child(out_row)
	var out_lbl := Label.new()
	out_lbl.text = "Output Prefix:"
	out_row.add_child(out_lbl)
	_out_edit = LineEdit.new()
	_out_edit.text = "reports/editor_shot"
	_out_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_out_edit.text_changed.connect(func(_t: String) -> void: _refresh_cli_preview())
	out_row.add_child(_out_edit)

	var open_dir_btn := Button.new()
	open_dir_btn.text = "Open Folder"
	open_dir_btn.pressed.connect(_on_open_output_folder)
	out_row.add_child(open_dir_btn)

	var extra_row := HBoxContainer.new()
	left_box.add_child(extra_row)
	var wait_lbl := Label.new()
	wait_lbl.text = "Wait Frames:"
	extra_row.add_child(wait_lbl)
	_wait_frames_spin = SpinBox.new()
	_wait_frames_spin.min_value = 1
	_wait_frames_spin.max_value = 120
	_wait_frames_spin.step = 1
	_wait_frames_spin.value = 5
	_wait_frames_spin.value_changed.connect(func(_v: float) -> void: _refresh_cli_preview())
	extra_row.add_child(_wait_frames_spin)

	_transparent_check = CheckBox.new()
	_transparent_check.text = "Transparent BG"
	_transparent_check.toggled.connect(func(_b: bool) -> void: _refresh_cli_preview())
	extra_row.add_child(_transparent_check)

	# Capture / Cancel row
	var action_row := HBoxContainer.new()
	left_box.add_child(action_row)
	_capture_btn = Button.new()
	_capture_btn.text = "Capture Shot"
	_capture_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_capture_btn.custom_minimum_size = Vector2(0, 34)
	_capture_btn.pressed.connect(_on_capture_pressed)
	action_row.add_child(_capture_btn)

	_cancel_btn = Button.new()
	_cancel_btn.text = "Cancel"
	_cancel_btn.disabled = true
	_cancel_btn.pressed.connect(_on_cancel_pressed)
	action_row.add_child(_cancel_btn)

	# --- Right pane: live PNG preview + CLI command ---
	var right_box := VBoxContainer.new()
	right_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_box.add_theme_constant_override("separation", 6)
	root_split.add_child(right_box)

	var preview_hdr := HBoxContainer.new()
	right_box.add_child(preview_hdr)

	var preview_title := Label.new()
	preview_title.text = "Captured Preview"
	preview_hdr.add_child(preview_title)

	_preview_info_label = Label.new()
	_preview_info_label.text = "No screenshot captured yet."
	_preview_info_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview_info_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_preview_info_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	preview_hdr.add_child(_preview_info_label)

	_prev_btn = Button.new()
	_prev_btn.text = "< Prev"
	_prev_btn.disabled = true
	_prev_btn.pressed.connect(_on_prev_shot)
	preview_hdr.add_child(_prev_btn)

	_next_btn = Button.new()
	_next_btn.text = "Next >"
	_next_btn.disabled = true
	_next_btn.pressed.connect(_on_next_shot)
	preview_hdr.add_child(_next_btn)

	var preview_panel := PanelContainer.new()
	preview_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview_panel.custom_minimum_size = Vector2(240, 140)
	right_box.add_child(preview_panel)

	_preview_rect = TextureRect.new()
	_preview_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_preview_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_preview_rect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview_rect.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview_panel.add_child(_preview_rect)

	var cli_lbl := Label.new()
	cli_lbl.text = "Equivalent CLI Command (copy for AI agents or scripts):"
	right_box.add_child(cli_lbl)

	var cli_row := HBoxContainer.new()
	right_box.add_child(cli_row)

	_cli_edit = LineEdit.new()
	_cli_edit.editable = false
	_cli_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cli_row.add_child(_cli_edit)

	_copy_btn = Button.new()
	_copy_btn.text = "Copy CLI Command"
	_copy_btn.pressed.connect(_on_copy_cli)
	cli_row.add_child(_copy_btn)

	_status_label = Label.new()
	_status_label.text = "Ready. Pick a scene and click Capture Shot."
	_status_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	right_box.add_child(_status_label)

	# Scene file dialog
	_file_dialog = EditorFileDialog.new()
	_file_dialog.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
	_file_dialog.access = EditorFileDialog.ACCESS_RESOURCES
	_file_dialog.filters = PackedStringArray(["*.tscn, *.scn ; Godot Scenes"])
	_file_dialog.file_selected.connect(_on_scene_file_selected)
	add_child(_file_dialog)

	# Subprocess polling timer
	_poll_timer = Timer.new()
	_poll_timer.wait_time = 0.15
	_poll_timer.one_shot = false
	_poll_timer.timeout.connect(_on_poll_capture)
	add_child(_poll_timer)


func _make_section_label(text: String) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.modulate = Color(0.75, 0.85, 1.0)
	return lbl


func _make_coord_spin(default_val: float) -> SpinBox:
	var spin := SpinBox.new()
	spin.min_value = -2000.0
	spin.max_value = 2000.0
	spin.step = 0.25
	spin.value = default_val
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spin.value_changed.connect(func(_v: float) -> void: _refresh_cli_preview())
	return spin


func _add_preset_button(parent: HBoxContainer, label_text: String, pos: Vector3, target: Vector3) -> void:
	var btn := Button.new()
	btn.text = label_text
	btn.pressed.connect(func() -> void:
		_cam_x.value = pos.x
		_cam_y.value = pos.y
		_cam_z.value = pos.z
		_look_at_check.button_pressed = true
		_look_x.value = target.x
		_look_y.value = target.y
		_look_z.value = target.z
		_refresh_cli_preview()
	)
	parent.add_child(btn)


func _init_default_scene() -> void:
	if Engine.is_editor_hint():
		var edited := EditorInterface.get_edited_scene_root()
		if edited != null and not edited.scene_file_path.is_empty():
			_scene_edit.text = edited.scene_file_path
			_scan_cameras_in_scene()
			return
	if ResourceLoader.exists("res://demo/demo_scene.tscn"):
		_scene_edit.text = "res://demo/demo_scene.tscn"
		_scan_cameras_in_scene()


func _build_config() -> SceneShotRunnerConfig:
	var cfg := ShotConfig.new()
	cfg.scene_path = _scene_edit.text.strip_edges()
	cfg.out_prefix = _out_edit.text.strip_edges()
	if cfg.out_prefix.is_empty():
		cfg.out_prefix = "reports/editor_shot"

	var mode := _mode_option.get_selected_id()
	match mode:
		CameraMode.NAMED_CAMERA:
			if _cam_node_option.item_count > 0:
				var meta: Variant = _cam_node_option.get_selected_metadata()
				if meta is String and not String(meta).is_empty():
					cfg.cam_node = String(meta)
		CameraMode.CUSTOM_CAMERA:
			cfg.cameras.append(Vector3(_cam_x.value, _cam_y.value, _cam_z.value))
			if _look_at_check.button_pressed:
				cfg.has_look_at = true
				cfg.look_at = Vector3(_look_x.value, _look_y.value, _look_z.value)
			if _fov_check.button_pressed:
				cfg.fov = _fov_spin.value
		CameraMode.AUTO_FRAME:
			cfg.auto_frame = true
			cfg.auto_frame_padding = _padding_spin.value
		CameraMode.TURNTABLE:
			cfg.turntable_count = int(_turn_count_spin.value)
			cfg.turntable_start_angle = _turn_start_spin.value
			if not _turn_auto_check.button_pressed:
				cfg.turntable_radius = _turn_radius_spin.value
				cfg.turntable_height = _turn_height_spin.value

	cfg.resolution = Vector2i(int(_width_spin.value), int(_height_spin.value))
	cfg.wait_frames = int(_wait_frames_spin.value)
	cfg.transparent_bg = _transparent_check.button_pressed
	return cfg


func _refresh_cli_preview() -> void:
	if _cli_edit == null:
		return
	var cfg := _build_config()
	_cli_edit.text = cfg.to_cli_command("godot", ".", 600)


func _update_mode_visibility() -> void:
	var mode := _mode_option.get_selected_id()
	_named_cam_box.visible = (mode == CameraMode.NAMED_CAMERA)
	_custom_cam_box.visible = (mode == CameraMode.CUSTOM_CAMERA)
	_auto_frame_box.visible = (mode == CameraMode.AUTO_FRAME)
	_turntable_box.visible = (mode == CameraMode.TURNTABLE)


func _scan_cameras_in_scene() -> void:
	_discovered_cameras.clear()
	_cam_node_option.clear()
	var path := _scene_edit.text.strip_edges()
	if not path.is_empty() and ResourceLoader.exists(path):
		var packed := ResourceLoader.load(path) as PackedScene
		if packed != null:
			var state := packed.get_state()
			for idx in state.get_node_count():
				if state.get_node_type(idx) == &"Camera3D":
					_discovered_cameras.append(String(state.get_node_name(idx)))

	if _discovered_cameras.is_empty():
		_cam_node_option.add_item("(No Camera3D found in scene)")
		_cam_node_option.set_item_metadata(0, "")
	else:
		_cam_node_option.add_item("All Cameras (%d)" % _discovered_cameras.size())
		_cam_node_option.set_item_metadata(0, "all")
		for cam_name in _discovered_cameras:
			var item_idx := _cam_node_option.item_count
			_cam_node_option.add_item(cam_name)
			_cam_node_option.set_item_metadata(item_idx, cam_name)
		_cam_node_option.select(1)
	_refresh_cli_preview()


func _on_scene_text_changed(_new_text: String) -> void:
	_scan_cameras_in_scene()


func _on_use_current_scene() -> void:
	if not Engine.is_editor_hint():
		return
	var edited := EditorInterface.get_edited_scene_root()
	if edited == null or edited.scene_file_path.is_empty():
		_status_label.text = "No saved scene is currently open in the editor."
		return
	_scene_edit.text = edited.scene_file_path
	_scan_cameras_in_scene()
	_status_label.text = "Selected current scene: %s" % edited.scene_file_path


func _on_browse_scene() -> void:
	_file_dialog.popup_centered_ratio(0.6)


func _on_scene_file_selected(path: String) -> void:
	_scene_edit.text = path
	_scan_cameras_in_scene()
	_status_label.text = "Selected scene: %s" % path


func _on_mode_changed(_idx: int) -> void:
	_update_mode_visibility()
	if _mode_option.get_selected_id() == CameraMode.NAMED_CAMERA and _discovered_cameras.is_empty():
		_scan_cameras_in_scene()
	_refresh_cli_preview()


func _on_custom_toggles_changed(_pressed: bool) -> void:
	var look_on := _look_at_check.button_pressed
	_look_x.editable = look_on
	_look_y.editable = look_on
	_look_z.editable = look_on
	_fov_spin.editable = _fov_check.button_pressed
	_refresh_cli_preview()


func _on_turntable_auto_toggled(auto_on: bool) -> void:
	_turn_radius_spin.editable = not auto_on
	_turn_height_spin.editable = not auto_on
	_refresh_cli_preview()


func _on_res_preset_changed(idx: int) -> void:
	if idx < 0 or idx >= RES_PRESETS.size():
		return
	var sz: Vector2i = RES_PRESETS[idx].size
	var is_custom := (sz == Vector2i.ZERO)
	_width_spin.editable = is_custom
	_height_spin.editable = is_custom
	if not is_custom:
		_width_spin.value = sz.x
		_height_spin.value = sz.y
	_refresh_cli_preview()


func _on_copy_cli() -> void:
	_refresh_cli_preview()
	DisplayServer.clipboard_set(_cli_edit.text)
	_status_label.text = "Copied CLI command to clipboard."


func _on_open_output_folder() -> void:
	var cfg := _build_config()
	var folder := cfg.resolve_output_prefix_abs().get_base_dir()
	if not folder.is_empty():
		DirAccess.make_dir_recursive_absolute(folder)
		OS.shell_open(folder)


func _on_capture_pressed() -> void:
	if _active_pid > 0:
		return
	var cfg := _build_config()
	var errs := cfg.validate()
	if not errs.is_empty():
		_status_label.text = "Validation error: %s" % errs[0]
		return
	if not ResourceLoader.exists(cfg.scene_path):
		_status_label.text = "Scene not found: %s" % cfg.scene_path
		return

	_capture_out_prefix_abs = cfg.resolve_output_prefix_abs()
	_expected_files = _compute_expected_files(cfg, _capture_out_prefix_abs)
	for stale_path in _expected_files:
		if FileAccess.file_exists(stale_path):
			DirAccess.remove_absolute(stale_path)
	_capture_is_all_cams = (cfg.cam_node.to_lower() == "all")
	_capture_start_msec = Time.get_ticks_msec()
	_capture_start_unix = int(Time.get_unix_time_from_system())
	_post_exit_grace_ticks = 0

	var project_dir := ProjectSettings.globalize_path("res://")
	var godot_args := cfg.to_godot_args(project_dir, 600)
	_active_pid = OS.create_process(OS.get_executable_path(), godot_args, false)
	if _active_pid <= 0:
		_status_label.text = "Failed to launch Godot shot runner subprocess."
		_active_pid = -1
		return

	_capture_btn.disabled = true
	_cancel_btn.disabled = false
	_status_label.text = "Capturing screenshot via Shot Runner subprocess..."
	_poll_timer.start()


func _on_cancel_pressed() -> void:
	if _active_pid > 0 and OS.is_process_running(_active_pid):
		OS.kill(_active_pid)
	_finish_capture_state()
	_status_label.text = "Capture canceled."


func _on_poll_capture() -> void:
	var elapsed_sec := float(Time.get_ticks_msec() - _capture_start_msec) / 1000.0
	if elapsed_sec > CAPTURE_TIMEOUT_SEC:
		if _active_pid > 0 and OS.is_process_running(_active_pid):
			OS.kill(_active_pid)
		_finish_capture_state()
		_status_label.text = "Capture timed out after %.0fs." % CAPTURE_TIMEOUT_SEC
		return

	if _active_pid > 0 and OS.is_process_running(_active_pid):
		_status_label.text = "Capturing... (%.1fs)" % elapsed_sec
		return

	# Process has exited; allow up to 3 short ticks for filesystem flush on Windows.
	var found := _collect_captured_files()
	if found.is_empty() and _post_exit_grace_ticks < 3:
		_post_exit_grace_ticks += 1
		return

	_finish_capture_state()
	if found.is_empty():
		_status_label.text = "Capture finished, but no PNG was found at %s*.png" % _capture_out_prefix_abs
		return

	_captured_files = found
	_current_preview_idx = 0
	_show_preview_at(0)
	_status_label.text = "Captured %d shot(s) in %.1fs." % [found.size(), elapsed_sec]


func _finish_capture_state() -> void:
	_poll_timer.stop()
	_active_pid = -1
	_capture_btn.disabled = false
	_cancel_btn.disabled = true


func _compute_expected_files(cfg: SceneShotRunnerConfig, abs_prefix: String) -> PackedStringArray:
	var files := PackedStringArray()
	if cfg.turntable_count > 0:
		for i in cfg.turntable_count:
			files.append("%s_turn_%02d.png" % [abs_prefix, i + 1])
	elif not cfg.cam_node.is_empty():
		if cfg.cam_node.to_lower() == "all":
			for cam_name in _discovered_cameras:
				files.append("%s_%s.png" % [abs_prefix, cam_name])
		else:
			files.append(abs_prefix + ".png")
	elif not cfg.cameras.is_empty():
		for i in cfg.cameras.size():
			files.append("%s_%d.png" % [abs_prefix, i + 1])
	else:
		files.append(abs_prefix + ".png")
	return files


func _collect_captured_files() -> PackedStringArray:
	var found := PackedStringArray()
	if _capture_is_all_cams:
		var folder := _capture_out_prefix_abs.get_base_dir()
		var base_name := _capture_out_prefix_abs.get_file() + "_"
		var dir := DirAccess.open(folder)
		if dir != null:
			dir.list_dir_begin()
			var fname := dir.get_next()
			while not fname.is_empty():
				if not dir.current_is_dir() and fname.begins_with(base_name) and fname.to_lower().ends_with(".png"):
					var full_path := folder.path_join(fname)
					if FileAccess.get_modified_time(full_path) >= _capture_start_unix - 2:
						found.append(full_path)
				fname = dir.get_next()
			dir.list_dir_end()
			found.sort()
		return found

	for path in _expected_files:
		if FileAccess.file_exists(path):
			found.append(path)
	return found


func _show_preview_at(idx: int) -> void:
	if _captured_files.is_empty() or idx < 0 or idx >= _captured_files.size():
		_preview_rect.texture = null
		_preview_info_label.text = "No screenshot captured yet."
		_prev_btn.disabled = true
		_next_btn.disabled = true
		return

	var path := _captured_files[idx]
	var img := Image.load_from_file(path)
	if img == null or img.is_empty():
		_preview_rect.texture = null
		_preview_info_label.text = "Failed to load image: %s" % path.get_file()
	else:
		_preview_rect.texture = ImageTexture.create_from_image(img)
		_preview_info_label.text = "Shot %d / %d  -  %s (%dx%d)" % [
			idx + 1, _captured_files.size(), path.get_file(), img.get_width(), img.get_height()
		]
	_prev_btn.disabled = (_captured_files.size() <= 1)
	_next_btn.disabled = (_captured_files.size() <= 1)


func _on_prev_shot() -> void:
	if _captured_files.is_empty():
		return
	_current_preview_idx = (_current_preview_idx - 1 + _captured_files.size()) % _captured_files.size()
	_show_preview_at(_current_preview_idx)


func _on_next_shot() -> void:
	if _captured_files.is_empty():
		return
	_current_preview_idx = (_current_preview_idx + 1) % _captured_files.size()
	_show_preview_at(_current_preview_idx)
