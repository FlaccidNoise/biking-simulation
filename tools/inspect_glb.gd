extends SceneTree
## Dump GLB node tree + bounding box: godot --headless --path . --script res://inspect_glb.gd

func _dump(n: Node, depth: int) -> void:
	var extra := ""
	if n is MeshInstance3D:
		extra = "  [mesh aabb=" + str(n.get_aabb()) + "]"
	if n is Skeleton3D:
		extra = "  [skeleton bones=%d]" % n.get_bone_count()
	if n is AnimationPlayer:
		extra = "  [anims=" + str(n.get_animation_list()) + "]"
	print("  ".repeat(depth) + n.name + " (" + n.get_class() + ")" + extra)
	for c in n.get_children():
		_dump(c, depth + 1)

func _merged_aabb(n: Node, acc: AABB, has: Array) -> AABB:
	if n is MeshInstance3D:
		var a: AABB = n.get_aabb()
		# transform 8 corners into root space
		var xf: Transform3D = n.global_transform
		var corners: Array[Vector3] = []
		for xi in [a.position.x, a.end.x]:
			for yi in [a.position.y, a.end.y]:
				for zi in [a.position.z, a.end.z]:
					corners.append(xf * Vector3(xi, yi, zi))
		for c in corners:
			if not has[0]:
				acc = AABB(c, Vector3.ZERO)
				has[0] = true
			else:
				acc = acc.expand(c)
	for c in n.get_children():
		acc = _merged_aabb(c, acc, has)
	return acc

func _init() -> void:
	for path in ["res://assets/clint-bellanger-bicycle-rigged.glb", "res://assets/aeron-old-bike.glb"]:
		print("=== " + path + " ===")
		var inst: Node3D = load(path).instantiate()
		root.add_child(inst)
		_dump(inst, 0)
		var has := [false]
		var a := _merged_aabb(inst, AABB(), has)
		print("MERGED AABB: " + str(a))
		inst.queue_free()
	quit()
