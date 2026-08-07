extends SceneTree
## Brute force: raw set_bone_pose_rotation on Steering about local X / Y / Z.
## Saves /tmp/bike_sX.png, bike_sY.png, bike_sZ.png

var frames := 0
var skel: Skeleton3D
var cam: Camera3D
var steer_b := -1

func _init() -> void:
	var inst: Node3D = load("res://assets/clint-bellanger-bicycle-rigged.glb").instantiate()
	root.add_child(inst)
	inst.scale = Vector3.ONE * 1.1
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
	cam.position = Vector3(2.2, 1.4, 1.6)
	root.add_child(cam)
	skel = inst.find_child("Skeleton3D", true, false)
	steer_b = skel.find_bone("Steering")
	print("Steering local rest: ", skel.get_bone_rest(steer_b))

func _process(_dt: float) -> bool:
	frames += 1
	if frames == 1:
		cam.look_at(Vector3(0, 0.5, 0))
	var axes := [Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1)]
	var names := ["X", "Y", "Z"]
	for k in 3:
		var start := 5 + k * 10
		if frames == start:
			skel.set_bone_pose_rotation(steer_b, Quaternion(axes[k], 0.5))
		if frames == start + 5:
			root.get_texture().get_image().save_png("/tmp/bike_s" + names[k] + ".png")
			print("saved ", names[k])
			skel.set_bone_pose_rotation(steer_b, Quaternion.IDENTITY)
	if frames > 40:
		quit()
	return false
