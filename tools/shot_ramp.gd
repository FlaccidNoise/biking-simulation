extends SceneTree
## Freeze the bike mid-air off the kicker and screenshot the gap jump.
## Godot --path . --script res://tools/shot_ramp.gd

var _world: Node3D
var _frames := 0

func _init() -> void:
	_world = load("res://main.tscn").instantiate()
	root.add_child(_world)

func _process(_dt: float) -> bool:
	_frames += 1
	var b: Node3D = _world.bike
	if _frames == 2:
		b.set_physics_process(false)
		b.position = Vector3(0, 2.9, -237.0)
		b.speed = 10.0
		b.vy = 1.2
		b.airborne = true
		b._pitch = atan2(b.vy, b.speed)
		b._update_visuals(0.0)
		var side := Camera3D.new()
		_world.add_child(side)
		side.position = Vector3(16, 4.0, -233.0)
		side.look_at(Vector3(0, 1.2, -239.0))
		side.make_current()
	elif _frames == 60:
		root.get_texture().get_image().save_png("/tmp/ramp.png")
		print("saved /tmp/ramp.png  z=%.1f y=%.2f" % [b.position.z, b.position.y])
		quit()
	return false
