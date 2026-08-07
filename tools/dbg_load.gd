extends SceneTree
func _init() -> void:
	print("start")
	var ps = load("res://assets/clint-bellanger-bicycle-rigged.glb")
	print("loaded: ", ps)
	var inst = ps.instantiate()
	print("instantiated: ", inst.name)
	quit()
