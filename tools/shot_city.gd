extends SceneTree
## Street-level stills of the city, for eyeballing lighting and layout.
## Godot --path . --script res://tools/shot_city.gd
## Windowed on purpose: the shots come off the real viewport, so glow, SSAO and
## the shadow splits are the ones the game actually renders.

# [file, camera, look-at, bike position, bike yaw]
const SHOTS := [
	# the money shot: the chase rig's own geometry, looking down Avenue A at the
	# first junction, both block faces in frame
	["/tmp/city_avenue.png", Vector3(1.5, 2.55, -78.2), Vector3(0.6, 1.5, -104.0),
		Vector3(1.5, 0.0, -85.0), 0.0],
	["/tmp/city_junction.png", Vector3(-19.0, 9.5, -8.0), Vector3(3.0, 1.5, -44.0),
		Vector3(-1.0, 0.0, -33.0), 0.30],
	["/tmp/city_alley.png", Vector3(24.0, 2.1, -88.0), Vector3(24.0, 1.0, -110.0),
		Vector3(24.0, 0.0, -97.0), 0.0],
]
const SETTLE := 50   # frames per shot; glow and the shadow splits need a few

var _world: Node3D
var _cam: Camera3D
var _frames := 0
var _shot := 0


func _init() -> void:
	_world = load("res://main.tscn").instantiate()
	root.add_child(_world)


func _process(_dt: float) -> bool:
	_frames += 1
	if _frames == 2:
		_world.bike.set_physics_process(false)
		_world.set_process(false)           # stop the chase cam taking the viewport back
		_world.set_physics_process(false)   # freeze traffic so the shots repeat
		_cam = Camera3D.new()
		_cam.fov = 68.0
		_world.add_child(_cam)
		_cam.make_current()
		_place()
	elif _frames == 2 + SETTLE * (_shot + 1):
		var f: String = SHOTS[_shot][0]
		root.get_texture().get_image().save_png(f)
		print("saved %s  cam=%v" % [f, _cam.position])
		_shot += 1
		if _shot >= SHOTS.size():
			print("%d shots, %d buildings, %d obstacles"
				% [SHOTS.size(), _world._buildings.size(), _world._obstacles.size()])
			quit()
			return true
		_place()
	return false


func _place() -> void:
	var s: Array = SHOTS[_shot]
	_cam.position = s[1]
	_cam.look_at(s[2])
	var b: Node3D = _world.bike
	b.position = s[3]
	b.yaw = s[4]
	b.rotation.y = s[4]
	b.speed = 8.0
	b._update_visuals(0.0)
