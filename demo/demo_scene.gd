extends Node3D
## Interactive camera helper for the Scene Shot Runner demo diorama.
## Press keys 1-4 while running this scene directly to cycle between the four
## named Camera3D presets (CameraHero, CameraFront, CameraTopDown, CameraCloseUp).

@onready var _cameras: Array[Camera3D] = [
	$Cameras/CameraHero,
	$Cameras/CameraFront,
	$Cameras/CameraTopDown,
	$Cameras/CameraCloseUp,
]


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key_event := event as InputEventKey
	if not key_event.pressed or key_event.echo:
		return
	match key_event.keycode:
		KEY_1:
			_activate_camera(0)
		KEY_2:
			_activate_camera(1)
		KEY_3:
			_activate_camera(2)
		KEY_4:
			_activate_camera(3)


func _activate_camera(index: int) -> void:
	if index >= 0 and index < _cameras.size() and _cameras[index] != null:
		_cameras[index].make_current()
