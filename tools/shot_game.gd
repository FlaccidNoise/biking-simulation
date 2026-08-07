extends SceneTree
## Screenshot the game mid-ride: mash pedals 10s, then steer right.
## Godot --path . --script res://shot_game.gd

var frames := 0

func _init() -> void:
	root.add_child(load("res://main.tscn").instantiate())

func _process(_dt: float) -> bool:
	frames += 1
	if frames < 600:
		var right := int(frames / 20.0) % 2 == 0
		Input.action_press("pedal_right" if right else "pedal_left", 1.0)
		Input.action_release("pedal_left" if right else "pedal_right")
	elif frames < 640:
		Input.action_release("pedal_right")
		Input.action_release("pedal_left")
		Input.action_press("steer_right", 0.8)
	elif frames == 640:
		root.get_texture().get_image().save_png("/tmp/game_move.png")
		print("saved /tmp/game_move.png")
		quit()
	return false
