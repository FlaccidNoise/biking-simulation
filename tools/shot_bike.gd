extends SceneTree
## Side-view shot of the Bike entity alone: Godot --path . --script res://tools/shot_bike.gd

var frames := 0
var cam: Camera3D

func _init() -> void:
	var bike: Node3D = load("res://bike.gd").new()
	root.add_child(bike)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.45, 0.5, 0.55)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(1, 1, 1)
	e.ambient_light_energy = 0.7
	env.environment = e
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -40, 0)
	root.add_child(sun)
	cam = Camera3D.new()
	cam.position = Vector3(3.0, 1.3, 0.0)
	root.add_child(cam)

func _process(_dt: float) -> bool:
	frames += 1
	if frames == 1:
		cam.look_at(Vector3(0, 0.8, 0))
	if frames == 2:
		var bike: Node3D = root.get_child(0)
		bike.steer = 0.35      # pose: steering right
		bike.crank_phase = 0.9 # mid right-foot stroke
		bike.speed = 5.0       # wheels spin
	if frames == 9:
		var bike: Node3D = root.get_child(0)
		print("steer pivot: ", bike._steer_pivot.global_position)
		print("wheel f: ", bike._wheel_f.global_position, "  wheel r: ", bike._wheel_r.global_position)
		print("crank: ", bike._crank_p.global_position)
	if frames == 10:
		root.get_texture().get_image().save_png("/tmp/bike_entity.png")
		print("saved /tmp/bike_entity.png")
		quit()
	return false
