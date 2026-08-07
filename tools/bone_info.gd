extends SceneTree
func _init() -> void:
	var inst: Node3D = load("res://assets/clint-bellanger-bicycle-rigged.glb").instantiate()
	root.add_child(inst)
	var skel: Skeleton3D = inst.find_child("Skeleton3D", true, false)
	print("skel transform: ", skel.transform)
	for i in skel.get_bone_count():
		var g := skel.get_bone_global_rest(i)
		print(skel.get_bone_name(i), " parent=", skel.get_bone_parent(i),
			" origin=", g.origin, " basis=", g.basis)
	quit()
