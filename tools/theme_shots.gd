extends SceneTree
## 替合約卡拍各場地的實景橫幅，存成 art/theme_*.jpg。改了場地外觀後重跑：
## Godot --path . --script tools/theme_shots.gd

func _initialize() -> void:
	await process_frame
	DirAccess.make_dir_recursive_absolute("res://art")
	for id in load("res://scripts/data.gd").THEMES:
		var view := SubViewport.new()
		view.size = Vector2i(1320, 396)
		view.msaa_3d = Viewport.MSAA_4X
		view.own_world_3d = true
		view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		root.add_child(view)
		seed(7)
		var a: Node3D = load("res://scripts/arena.gd").new()
		a.theme = load("res://scripts/data.gd").THEMES[id]
		view.add_child(a)
		var rng := RandomNumberGenerator.new()
		rng.seed = 11
		a.build(rng)
		var cam := Camera3D.new()
		cam.fov = 30
		view.add_child(cam)
		cam.look_at_from_position(Vector3(4.5, 5.2, 12.5), Vector3(-0.5, 1.7, -5))
		await create_timer(2.0).timeout
		await RenderingServer.frame_post_draw
		var im := view.get_texture().get_image()
		im.convert(Image.FORMAT_RGB8)
		im.resize(880, 264, Image.INTERPOLATE_LANCZOS)
		im.save_jpg("res://art/theme_%s.jpg" % id, 0.92)
		view.queue_free()
	quit()
