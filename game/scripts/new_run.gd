extends Control
## Pantalla de inicio de partida (carril BO): elige uno de los tres orígenes.
##
##   godot --path game scenes/new_run.tscn
##   godot --path game scenes/new_run.tscn -- --origin=deudor   (arranca directo)
##
## Teclas: 1/2/3 eligen y empiezan · ↑/↓ mueven la marca · ENTER empieza · ESC sale.
##
## No hay autoload: la partida creada viaja a `camp.tscn` en `RunState.pending`.
## El texto de cada origen es propio (`game/data/origins.json`).

const RUN := preload("res://scripts/run_state.gd")
const ORIGINS := preload("res://scripts/origins.gd")

var label: Label
var origins: Array = []
var selected := 0
var status := ""


func _ready() -> void:
	_build_ui()
	origins = ORIGINS.all()
	if origins.is_empty():
		status = "no se pudo leer game/data/origins.json"
		_refresh()
		return
	var wanted := _origin_from_args()
	if wanted != "":
		# Arranque directo pedido por la línea de comandos.
		call_deferred("_start", wanted)
		return
	_refresh()


func _origin_from_args() -> String:
	for arg in OS.get_cmdline_user_args():
		var text := String(arg)
		if text.begins_with("--origin="):
			var value := text.substr("--origin=".length())
			if ORIGINS.has(value):
				return value
	return ""


func _build_ui() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.07, 0.06, 0.05)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	label = Label.new()
	label.position = Vector2(48, 32)
	label.add_theme_font_size_override("font_size", 19)
	label.size = Vector2(1180, 700)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(label)


func _refresh() -> void:
	var lines: Array = []
	lines.append("LA PAUSA, AÑO 61 — elija con qué empieza")
	lines.append("")
	var index := 0
	for origin in origins:
		var mark := ">" if index == selected else " "
		var gear := _gear_text(origin)
		lines.append("%s %d) %s — %s" % [mark, index + 1,
				String((origin as Dictionary).get("name", "?")),
				String((origin as Dictionary).get("tagline", ""))])
		lines.append("     $%d · %s · primera pelea: %s" % [
			int((origin as Dictionary).get("start_money", 0)), gear,
			String(((origin as Dictionary).get("first_fight", {}) as Dictionary)
					.get("label", ""))])
		index += 1
	lines.append("")
	lines.append("texto del origen elegido:")
	var chosen: Dictionary = origins[clampi(selected, 0, origins.size() - 1)]
	for line in chosen.get("text", []):
		lines.append("  · " + String(line))
	lines.append("")
	lines.append("1/2/3 empiezan ese origen · ↑/↓ mueven la marca · ENTER empieza · ESC sale")
	if status != "":
		lines.append("» " + status)
	label.text = "\n".join(lines)


func _gear_text(origin: Dictionary) -> String:
	var gear = origin.get("gear", {})
	if not (gear is Dictionary):
		return "sin equipo"
	var weapon := String((gear as Dictionary).get("weapon", ""))
	var armor: Array = (gear as Dictionary).get("armor", [])
	var bits: Array = []
	bits.append("arma: " + (weapon if weapon != "" else "ninguna"))
	if armor.is_empty():
		bits.append("sin armadura")
	else:
		bits.append("armadura: " + ", ".join(armor))
	return " · ".join(bits)


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var key := (event as InputEventKey).keycode
	if key == KEY_1 or key == KEY_2 or key == KEY_3:
		var index := key - KEY_1
		if index < origins.size():
			selected = index
			_start(String((origins[index] as Dictionary).get("id", "")))
		return
	if key == KEY_UP or key == KEY_DOWN:
		if origins.is_empty():
			return
		selected = (selected + (1 if key == KEY_DOWN else -1) + origins.size()) \
				% origins.size()
		_refresh()
		return
	if key == KEY_ENTER or key == KEY_KP_ENTER:
		if not origins.is_empty():
			_start(String((origins[selected] as Dictionary).get("id", "")))
		return
	if event.is_action_pressed("ui_cancel"):
		get_tree().quit()


func _start(origin_id: String) -> void:
	var run = RUN.create(origin_id, 0)
	if run == null:
		status = "origen desconocido: " + origin_id
		_refresh()
		return
	RUN.pending = run
	get_tree().change_scene_to_file("res://scenes/camp.tscn")
