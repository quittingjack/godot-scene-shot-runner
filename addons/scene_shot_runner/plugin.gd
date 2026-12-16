@tool
extends EditorPlugin
## Godot Editor plugin for Scene Shot Runner.
## Adds a "Shot Runner" bottom panel for point-and-click scene captures,
## instant PNG previews, and one-click CLI command generation for AI agents.

const ShotRunnerDockScript := preload("res://addons/scene_shot_runner/editor/shot_runner_dock.gd")

var _dock: Control = null


func _enter_tree() -> void:
	_dock = ShotRunnerDockScript.new()
	_dock.name = "ShotRunnerPanel"
	add_control_to_bottom_panel(_dock, "Shot Runner")


func _exit_tree() -> void:
	if _dock != null:
		if _dock.has_method("cleanup"):
			_dock.cleanup()
		remove_control_from_bottom_panel(_dock)
		_dock.queue_free()
		_dock = null


func _get_plugin_name() -> String:
	return "Scene Shot Runner"
