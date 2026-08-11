extends SceneTree
## Screenshot the suspension working: 3 frames after a drop touchdown, then mid
## brake-dive. Godot --path . --script res://tools/shot_feel.gd

var _world: Node3D
var _cam: Camera3D
var _frames := 0
var _phase := 0
var _land_f := -1

func _init() -> void:
	_world = load("res://main.tscn").instantiate()
	root.add_child(_world)

func _shot(f: String) -> void:
	root.get_texture().get_image().save_png(f)
	var b: Node3D = _world.bike
	print("saved %s  sf=%.3f sr=%.3f pitch=%.1f chY=%.3f" % [f, b._sus_f, b._sus_r,
		rad_to_deg(b.chassis.rotation.x), b.chassis.position.y])

func _process(_dt: float) -> bool:
	_frames += 1
	var b: Node3D = _world.bike
	if _frames == 2:
		b.position = Vector3(0, 1.2, -60.0)
		b.speed = 10.0
		b.vy = 0.0
		b.airborne = true
		_cam = Camera3D.new()
		b.add_child(_cam)
		_cam.position = Vector3(3.2, 1.1, -1.2)
		_cam.look_at_from_position(b.global_position + Vector3(3.2, 1.1, -1.2),
			b.global_position + Vector3(0, 0.9, -0.6))
		_cam.make_current()
	elif _phase == 0 and _frames > 2:
		_cam.look_at(b.global_position + Vector3(0, 0.9, -0.6))
		if _land_f < 0 and not b.airborne:
			_land_f = _frames
		if _land_f > 0 and _frames == _land_f + 3:
			_shot("/tmp/feel_landing.png")
			_phase = 1
			b.speed = 12.0
			Input.action_press("brake_front", 0.6)
			_land_f = _frames
	elif _phase == 1:
		_cam.look_at(b.global_position + Vector3(0, 0.9, -0.6))
		if _frames == _land_f + 18:
			_shot("/tmp/feel_brakedive.png")
			Input.action_release("brake_front")
			quit()
	return false
