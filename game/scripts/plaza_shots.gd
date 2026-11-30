extends SceneTree
## Capturas de la plaza para revisar el montaje (no es una suite).
##
##   godot --path game -s scripts/plaza_shots.gd
##
## Escribe `docs/hojas/plaza_*.png`. Necesita ventana (no `--headless`): usa el
## render real para poder mirar la escena.

const OUT_DIR := "res://shots"

var plaza = null


func _initialize() -> void:
	get_root().size = Vector2i(1280, 720)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var packed: PackedScene = load("res://scenes/plaza.tscn")
	plaza = packed.instantiate()
	get_root().add_child(plaza)
	plaza.battle_enabled = false
	await process_frame
	await process_frame
	await _shot("plaza_01_llegada", Vector3(0.0, 0.0, 5.0))
	await _shot("plaza_02_tienda", Vector3(0.0, 0.0, -5.5))
	await _shot("plaza_03_casas", Vector3(-3.0, 0.0, -1.0))
	await _shot("plaza_04_arena", Vector3(11.0, 0.0, 11.0))
	print("capturas en docs/hojas/plaza_*.png")
	quit(0)


func _shot(name: String, position: Vector3) -> void:
	plaza.p1_body.position = position
	plaza.p1_body.velocity = Vector3.ZERO
	plaza._update_camera(0.0, true)
	for i in 12:
		await process_frame
	var img := get_root().get_texture().get_image()
	var err := img.save_png(OUT_DIR.path_join("%s.png" % name))
	if err != OK:
		printerr("no se pudo guardar %s (%d)" % [name, err])
