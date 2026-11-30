extends Node3D
## Campamento entre peleas (carril BO, "modo partida: inicio solo").
##
##   re game -Camp                     (o: godot --path game scenes/camp.tscn)
##   godot --path game scenes/camp.tscn -- --origin=deudor
##
## El campamento es la capa de partida POR ENCIMA de la arena: mismo rig, misma
## cámara y misma luz que `arena_model.tscn`, pero aquí se administra el roster.
##
##   día · dinero · roster (vida por partes y amputaciones) · baúl con peso
##
##   tecla 1  VENDER el botín del baúl    (precio de venta de `Economy`)
##   tecla 2  COMPRAR (lista corta)       (precio de compra de `Economy`)
##   tecla 3  TRATAR al activo            (venda / botiquín de `Fighter`)
##   tecla 4  RECLUTAR (NPC neutral del tema; paga y entra al roster)
##   tecla 5  PELEAR (lanza `arena_model.tscn` con tu equipo y tu condición)
##   tecla 6  GUARDAR   ·   tecla 7  CARGAR
##   ESC      salir (o cerrar el modo abierto)
##
## En la pelea, si el activo cae KO y hay un recluta sano, el recluta entra como
## RELEVO (la arena no tiene aliados simultáneos). Si el activo MUERE, la partida
## termina con el resumen. Al volver: el botín pasa al baúl, las heridas siguen
## (viven en el `Fighter`), sube el día y se descansa la noche.
##
## LÍMITES: sin movimiento libre, sin mundo, sin aliados simultáneos, sin
## prótesis activas (carril BP). Ver `docs/m3-partida.md`.

const RUN := preload("res://scripts/run_state.gd")
const LOOP := preload("res://scripts/run_loop.gd")
const ORIGINS := preload("res://scripts/origins.gd")
const F := preload("res://scripts/fighter.gd")
const CS := preload("res://scripts/clip_selector.gd")

const MODEL_PATH := "res://assets/models/m0_mannequin.glb"
const ARENA_SCENE := "res://scenes/arena_model.tscn"
const SAVE_PATH := RUN.DEFAULT_PATH
const MAX_SLOTS := RUN.ROSTER_CAP

const FIRE_COLOR := Color(1.0, 0.55, 0.2)
const P1_COLOR := Color(0.85, 0.35, 0.25)
const RECRUIT_COLOR := Color(0.30, 0.50, 0.38)

## Partida viva. En `_ready` viene de `RunState.pending` (elegida en `new_run`) o
## del argumento `--origin=`, y si no se crea el primer origen ("Sin nada").
var run = null
var hud: Label
var cam: Camera3D
var camp_root: Node3D
var visuals: Array = []
var status := ""
## "camp" | "shop" | "recruit" | "over" | "battle"
var mode := "camp"
var shop: Array = []
var offer: Dictionary = {}
## Arena instanciada mientras dura la pelea (`null` en el campamento).
var arena = null
var battle: Dictionary = {}


func _ready() -> void:
	_build_camp()
	run = _initial_run()
	shop = LOOP.shop_offers(run)
	status = "empieza «%s» · día %d" % [String(run.origin.get("name", run.origin_id)),
			int(run.day)]
	_spawn_roster_visuals()
	_refresh_hud()


## Partida con la que se arranca: `pending` (de `new_run`), `--origin=`, o el
## primer origen del JSON. Si el id del argumento no existe, se avisa y se cae
## al primero (nunca se arranca con una partida a medias).
func _initial_run():
	if RUN.pending != null:
		var carried = RUN.pending
		RUN.pending = null
		return carried
	var wanted := _origin_from_args()
	if wanted != "":
		var created = RUN.create(wanted, 0)
		if created == null:
			push_warning("camp: origen desconocido '%s'; se usa el primero" % wanted)
			return RUN.create(ORIGINS.first_origin(), 0)
		return created
	return RUN.create(ORIGINS.first_origin(), 0)


func _origin_from_args() -> String:
	for arg in OS.get_cmdline_user_args():
		var text := String(arg)
		if text.begins_with("--origin="):
			var value := text.substr("--origin=".length())
			if ORIGINS.has(value):
				return value
	return ""


# --- Montaje ------------------------------------------------------------------

## Misma cámara, luz y suelo que `arena_model.gd` (el campamento es el "otro
## lado" de la arena, no otra escena con otro look).
func _build_camp() -> void:
	camp_root = Node3D.new()
	add_child(camp_root)

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55, -30, 0)
	light.light_energy = 1.2
	camp_root.add_child(light)

	var ground := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(20, 0.2, 20)
	ground.mesh = box
	ground.position = Vector3(0, -0.1, 0)
	camp_root.add_child(ground)

	cam = Camera3D.new()
	cam.position = Vector3(2.2, 2.0, 3.4)
	add_child(cam)
	cam.look_at(Vector3(0, 1.1, 0))
	cam.make_current()

	# "fogata": un disco emisivo y una luz cálida. No es arte final: da un punto
	# de referencia para que el rig no flote en un vacío negro.
	var fire := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.22
	cyl.bottom_radius = 0.30
	cyl.height = 0.16
	fire.mesh = cyl
	fire.position = Vector3(0, 0.08, 0.9)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = FIRE_COLOR
	mat.emission_enabled = true
	mat.emission = FIRE_COLOR
	mat.emission_energy_multiplier = 2.0
	fire.material_override = mat
	camp_root.add_child(fire)
	var glow := OmniLight3D.new()
	glow.position = Vector3(0, 0.9, 0.9)
	glow.light_color = FIRE_COLOR
	glow.light_energy = 0.9
	glow.omni_range = 5.0
	camp_root.add_child(glow)

	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Label.new()
	hud.position = Vector2(16, 12)
	hud.add_theme_font_size_override("font_size", 17)
	hud.size = Vector2(1240, 760)
	hud.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layer.add_child(hud)


## Un maniquí por miembro del roster: el activo delante, los reclutas detrás.
func _spawn_roster_visuals() -> void:
	for visual in visuals:
		if visual.get("root") != null and is_instance_valid(visual["root"]):
			visual["root"].queue_free()
	visuals = []
	if run == null:
		return
	var count: int = mini(run.roster.size(), MAX_SLOTS)
	for i in count:
		var offset := Vector3(-0.55 + 0.45 * float(i), 0.0, 0.35 * float(i))
		var yaw := 0.25 - 0.18 * float(i)
		var color := P1_COLOR if i == 0 else RECRUIT_COLOR
		visuals.append(_spawn_model(color, offset, yaw))


func _spawn_model(color: Color, pos: Vector3, yaw: float) -> Dictionary:
	var root := Node3D.new()
	root.position = pos
	root.rotation.y = yaw
	camp_root.add_child(root)

	var scene: PackedScene = load(MODEL_PATH)
	var model: Node3D = scene.instantiate()
	root.add_child(model)

	var sk := _find_skeleton(model)
	var ap := AnimationPlayer.new()
	model.add_child(ap)
	var visual := {"root": root, "model": model, "skeleton": sk, "ap": ap,
			"skel_path": ""}
	if sk:
		visual["skel_path"] = String(model.get_path_to(sk))
		_install(ap, "idle", CS.idle_animation(sk, String(visual["skel_path"])))
		ap.play("idle")
	var ring := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.38
	cyl.bottom_radius = 0.38
	cyl.height = 0.02
	ring.mesh = cyl
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	ring.material_override = mat
	ring.position.y = 0.01
	root.add_child(ring)
	return visual


func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node
	for child in node.get_children():
		var hit := _find_skeleton(child)
		if hit != null:
			return hit
	return null


func _install(ap: AnimationPlayer, anim_name: String, a: Animation) -> void:
	if not ap.has_animation_library(""):
		ap.add_animation_library("", AnimationLibrary.new())
	var lib := ap.get_animation_library("")
	if lib.has_animation(anim_name):
		lib.remove_animation(anim_name)
	lib.add_animation(anim_name, a)


# --- HUD ----------------------------------------------------------------------

func _refresh_hud() -> void:
	if hud == null or run == null:
		return
	var lines: Array = []
	var origin_name := String(run.origin.get("name", run.origin_id))
	lines.append("CAMPAMENTO — La Pausa, año 61     día %d · %s · origen: %s" % [
		int(run.day), run.money_text(), origin_name])
	lines.append("peleas %d (%d-%d) · muertes %d · roster %d/%d · semilla %d" % [
		int(run.battles), int(run.won), int(run.lost), int(run.deaths),
		run.roster.size(), MAX_SLOTS, int(run.seed)])
	var bits: Array = []
	for entry in run.roster:
		bits.append(run.member_line(entry))
	lines.append("roster: %d/%d" % [run.roster.size(), MAX_SLOTS])
	for i in run.roster.size():
		var entry: Dictionary = run.roster[i]
		var fighter = entry.get("fighter")
		var parts := ""
		if fighter != null:
			parts = "  · " + fighter.parts_text()
		lines.append("  %s%s" % [String(bits[i]), parts])
	var active = run.p1()
	if active != null:
		lines.append("P1 arm: %s" % active.weapon_text())
		lines.append("P1 armadura: %s" % active.armor_set_text())
	lines.append("baúl: %s  (%.1f kg)" % [run.stash_text(), run.stash_weight()])
	lines.append("prótesis: %s" % _prosthetics_text())
	if mode == "camp":
		lines.append("próxima pelea: %s" % _next_fight_text())
	if mode == "shop":
		lines.append("")
		lines.append("TIENDA — tecla 1..%d compra · ESC vuelve" % shop.size())
		for entry in shop:
			var mark := ">" if int(entry.get("index", 0)) == 0 else " "
			lines.append(" %s %d) %s  $%d%s" % [mark, int(entry.get("index", 0)) + 1,
					String(entry.get("label", "")), int(entry.get("total", 0)),
					"" if bool(entry.get("affordable", false)) else "  (no alcanza)"])
	if mode == "recruit" and not offer.is_empty():
		lines.append("")
		lines.append("RECLUTA — %s (%s) · %s · $%d" % [String(offer.get("name", "?")),
				String(offer.get("role_name", "")),
				String(offer.get("faction", "")), int(offer.get("price", 0))])
		lines.append("  equipo: " + _offer_parts_text(offer))
		if String(offer.get("line", "")) != "":
			lines.append("  «%s»" % String(offer.get("line", "")))
		lines.append("  tecla 1 paga y recluta · ESC cancela (precio base: hipótesis)")
	if run.over:
		lines.append("")
		lines.append("FIN DE PARTIDA — " + run.summary_text())
	lines.append("")
	lines.append("1 vender · 2 comprar · 3 tratar · 4 reclutar · 5 pelear · 6 guardar · 7 cargar · ESC salir")
	lines.append("» " + status)
	hud.text = "\n".join(lines)


func _prosthetics_text() -> String:
	if run.prosthetics.is_empty():
		return "-"
	var bits: Array = []
	for item in run.prosthetics:
		bits.append("%s (%s, sin efecto hasta el carril BP)" % [
			String((item as Dictionary).get("name", "prótesis")),
			String(F.PART_SHORT.get(String((item as Dictionary).get("slot", "")),
					String((item as Dictionary).get("slot", ""))))])
	return " · ".join(bits)


func _next_fight_text() -> String:
	var setup: Dictionary = LOOP.battle_setup(run)
	if not bool(setup.get("ok", false)):
		return "-"
	return "%s · %d rival(es) · set %d · relevos %d" % [
			String(setup.get("label", "")), int(setup.get("enemies", 1)),
			int(setup.get("enemy_quality", 0)),
			(setup.get("reserves", []) as Array).size()]


func _offer_parts_text(offer_data: Dictionary) -> String:
	var bits: Array = []
	for part in offer_data.get("parts", []):
		bits.append("%s $%d" % [String((part as Dictionary).get("id", "")),
				int((part as Dictionary).get("price", 0))])
	return " · ".join(bits) if not bits.is_empty() else "-"


# --- Entrada ------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var key := (event as InputEventKey).keycode
	if event.is_action_pressed("ui_cancel"):
		_on_escape()
		return
	match mode:
		"camp":
			_camp_key(key)
		"shop":
			_shop_key(key)
		"recruit":
			_recruit_key(key)
		"over":
			_over_key(key)
		_:
			pass


func _camp_key(key: int) -> void:
	match key:
		KEY_1:
			sell_loot()
		KEY_2:
			open_shop()
		KEY_3:
			treat()
		KEY_4:
			open_recruit()
		KEY_5:
			start_battle()
		KEY_6:
			save_run()
		KEY_7:
			load_run()
		_:
			status = "teclas: 1 vender · 2 comprar · 3 tratar · 4 reclutar · 5 pelear · 6 guardar · 7 cargar"
			_refresh_hud()


func _shop_key(key: int) -> void:
	var index := key - KEY_1
	if index >= 0 and index < shop.size():
		buy_offer(index)
		return


func _recruit_key(key: int) -> void:
	if key == KEY_1:
		recruit_npc()


func _over_key(key: int) -> void:
	if key == KEY_7:
		load_run()


func _on_escape() -> void:
	if mode == "battle":
		# Durante la pelea no se sale con ESC: la pelea la cierra el resultado (y
		# así no se pierde la partida por pulsar la tecla equivocada).
		return
	if mode == "shop" or mode == "recruit":
		mode = "camp"
		status = "vuelta al campamento"
		_refresh_hud()
		return
	get_tree().quit()


# --- Acciones del campamento --------------------------------------------------

func sell_loot() -> Dictionary:
	var res: Dictionary = LOOP.sell_loot(run)
	if bool(res.get("ok", false)):
		var skipped: Array = res.get("skipped", [])
		status = "vendido: $%d%s" % [int(res.get("total", 0)),
				"" if skipped.is_empty()
				else "  (sin precio: %s)" % ", ".join(skipped)]
	else:
		status = "vender: " + String(res.get("error", "?"))
	shop = LOOP.shop_offers(run)
	_refresh_hud()
	return res


func open_shop() -> void:
	shop = LOOP.shop_offers(run)
	mode = "shop"
	status = "tienda: elige con 1..%d" % shop.size()
	_refresh_hud()


func buy_offer(index: int) -> Dictionary:
	if index < 0 or index >= shop.size():
		status = "compra: oferta fuera de la lista"
		_refresh_hud()
		return {"ok": false, "error": "índice fuera de la lista"}
	var chosen: Dictionary = shop[index]
	var res: Dictionary = LOOP.buy(run, chosen)
	if bool(res.get("ok", false)):
		status = "comprado %s ×%d por $%d%s · queda $%d" % [
			String(chosen.get("label", "")), int(chosen.get("qty", 1)),
			int(chosen.get("total", 0)),
			" (equipado)" if bool(res.get("equipped", false)) else "",
			int(run.money)]
		shop = LOOP.shop_offers(run)
	else:
		status = "comprar: " + String(res.get("error", "?"))
	_refresh_hud()
	return res


func treat() -> Dictionary:
	var res: Dictionary = LOOP.treat(run)
	if bool(res.get("ok", false)):
		if String(res.get("kind", "")) == F.TREATMENT_VENDA:
			status = "venda: sangrado detenido (queda $%d, sangre %s)" % [
				int(run.money), run.p1().blood_text()]
		else:
			status = "botiquín en %s: +%.1f vida (queda $%d)" % [
				String(res.get("part", "")), float(res.get("healed", 0.0)),
				int(run.money)]
	else:
		status = "tratar: " + String(res.get("error", "?"))
	_refresh_hud()
	return res


func open_recruit() -> void:
	offer = LOOP.recruit_offer(run)
	if not bool(offer.get("ok", false)):
		mode = "camp"
		status = "reclutar: " + String(offer.get("error", "?"))
		_refresh_hud()
		return
	mode = "recruit"
	status = "recluta: %s por $%d" % [String(offer.get("name", "?")),
			int(offer.get("price", 0))]
	_refresh_hud()


func recruit_npc() -> Dictionary:
	var res: Dictionary = LOOP.recruit(run, offer)
	if bool(res.get("ok", false)):
		status = "se une %s · queda $%d · roster %d/%d" % [
			String(offer.get("name", "?")), int(run.money), run.roster.size(),
			MAX_SLOTS]
		_spawn_roster_visuals()
		mode = "camp"
	else:
		status = "reclutar: " + String(res.get("error", "?"))
	_refresh_hud()
	return res


func save_run() -> Dictionary:
	var res: Dictionary = run.save(SAVE_PATH)
	if bool(res.get("ok", false)):
		status = "guardado: %s (%d luchadores, %d bytes)" % [SAVE_PATH,
				int(res.get("fighters", 0)), int(res.get("bytes", 0))]
	else:
		status = "guardar: " + String(res.get("message", res.get("error", "?")))
	_refresh_hud()
	return res


func load_run() -> Dictionary:
	var res: Dictionary = RUN.load_run(SAVE_PATH)
	if not bool(res.get("ok", false)):
		status = "cargar: " + String(res.get("message", res.get("error", "?")))
		_refresh_hud()
		return res
	run = res.get("run")
	mode = "camp" if not bool(run.over) else "over"
	shop = LOOP.shop_offers(run)
	offer = {}
	_spawn_roster_visuals()
	status = "cargada la partida guardada · día %d · %s" % [int(run.day),
			run.money_text()]
	_refresh_hud()
	return res


# --- Pelea --------------------------------------------------------------------

## Lanza la arena con el equipo y la condición del activo. La escuadra enemiga
## es la de `arena_model.tscn` (berserkers/default); su set se re-calibra con la
## calidad del día (`RunLoop.battle_setup`). La aventura no reescribe la arena.
func start_battle() -> Dictionary:
	if run == null:
		return {"ok": false, "error": "sin partida"}
	if run.over:
		status = "la partida terminó: 7 carga otra o ESC sale"
		_refresh_hud()
		return {"ok": false, "error": "partida terminada"}
	var active = run.p1()
	if active == null or active.is_ko():
		status = "P1 está KO: no puede pelear"
		_refresh_hud()
		return {"ok": false, "error": "P1 está KO"}
	var setup: Dictionary = LOOP.battle_setup(run)
	if not bool(setup.get("ok", false)):
		status = "pelear: " + String(setup.get("error", "?"))
		_refresh_hud()
		return setup

	var packed: PackedScene = load(ARENA_SCENE)
	if packed == null:
		status = "no se pudo cargar la arena"
		_refresh_hud()
		return {"ok": false, "error": "arena no encontrada"}
	arena = packed.instantiate()
	add_child(arena)

	# El activo ES el luchador de la arena: una sola verdad mientras dure la pelea.
	var gear: Dictionary = setup.get("p1", {}).get("gear", {})
	var combat: Dictionary = setup.get("p1", {}).get("combat", {})
	arena.f1.load_state(gear)
	arena.f1.load_combat(combat)
	# La arena crea su P1 con la plantilla de la demo (`ninja_40`): el modo
	# partida manda. Se copian skills y facción del miembro activo para que el
	# luchador de la arena SEA el de la partida (si no, el primer combate
	# cambiaría el personaje).
	var preset := String(setup.get("p1", {}).get("preset", ""))
	if preset != "":
		arena.f1.skills = F.preset_values(preset, F.load_presets())
	else:
		arena.f1.skills = {}
	arena.f1.faction_id = String(setup.get("p1", {}).get("faction", ""))
	if arena.f1.faction_id != "":
		arena.f1.set_faction(arena.f1.faction_id, false)
	var short_name := String(setup.get("p1", {}).get("name", "P1"))
	arena.f1.label = short_name
	run.roster[0]["fighter"] = arena.f1
	# La arena arranca sola con una técnica de demo (`_ready` -> `_new_attack`).
	# En el modo partida la primera técnica la decide el jugador: se descarta la
	# de la demo para no golpear con el equipo/plantilla de la arena.
	arena.tl = null
	arena.feint_timer = 0.0
	arena.hit_stop = 0.0
	if arena.p1 != null:
		arena.p1.ap.play("idle")

	# Calidad del set enemigo según el día (DISEÑO: no hay dato de progresión) y
	# plantilla medida del día. También se recorta la escuadra: día 1 pelea uno,
	# luego entran más (`RunLoop.battle_setup`).
	var enemy_preset := String(setup.get("enemy_preset", ""))
	for unit in arena.enemy_units:
		var pieces: Array = []
		for piece_id in F.DEFAULT_ARMOR_SET:
			pieces.append({"id": String(piece_id),
					"quality": float(setup.get("enemy_quality", 30.0))})
		unit.fighter.equip_set(pieces)
		if enemy_preset != "":
			unit.fighter.skills = F.preset_values(enemy_preset, F.load_presets())
	var wanted := clampi(int(setup.get("enemies", arena.enemy_units.size())), 1,
			arena.enemy_units.size())
	while arena.enemy_units.size() > wanted:
		var popped: Dictionary = arena.enemy_units.pop_back()
		if popped.get("visual") != null and is_instance_valid(popped.visual.root):
			popped.visual.root.queue_free()
	arena.target_index = 0
	arena._sync_target()
	arena._layout_squad()

	battle = {"setup": setup, "active": true, "reserve_used": 0,
			"start_day": int(run.day)}
	mode = "battle"
	camp_root.visible = false
	hud.visible = false
	status = "pelea: " + String(setup.get("label", ""))
	return {"ok": true, "setup": setup}


func _process(_delta: float) -> void:
	if arena == null or not bool(battle.get("active", false)):
		return
	_check_battle()


## Fin de la pelea: muerte del activo, KO sin relevos, o escuadra enemiga caída.
func _check_battle() -> void:
	if arena == null or arena.f1 == null:
		return
	if arena.f1.is_dead():
		_finish_battle("derrota")
		return
	if arena.f1.is_ko():
		if _send_reserve():
			return
		_finish_battle("derrota")
		return
	if arena.alive_enemies() == 0:
		_finish_battle("victoria")


## Relevo: si el activo cayó KO (no muerto) y hay un recluta sano, entra al combate
## ocupando el slot `p1`. Devuelve `true` si entró. Anotado como LÍMITE: la arena
## no tiene aliados simultáneos, así que pelean de uno en uno.
func _send_reserve() -> bool:
	for i in range(1, run.roster.size()):
		var entry: Dictionary = run.roster[i]
		var fighter = entry.get("fighter")
		if fighter == null or fighter.is_ko() or fighter.is_dead():
			continue
		var fallen: Dictionary = run.roster[0]
		fallen["slot"] = run.free_slot()
		entry["slot"] = RUN.ACTIVE_SLOT
		run.roster.remove_at(i)
		run.roster.push_front(entry)
		arena.f1 = fighter
		arena.ko_timer = 0.0
		arena.tl = null
		arena.feint_timer = 0.0
		arena.p1.model.rotation_degrees.z = 0.0
		arena.p1.ap.play("idle")
		arena.status = "entra el relevo %s (queda %d en el campamento)" % [
			String(entry.get("name", "?")), run.reserves().size()]
		arena._refresh_hud()
		battle["reserve_used"] = int(battle.get("reserve_used", 0)) + 1
		return true
	return false


func _finish_battle(outcome: String) -> void:
	battle["active"] = false
	# El luchador que quedó en la arena es el activo del roster.
	if arena != null and arena.f1 != null:
		run.roster[0]["fighter"] = arena.f1
	var res: Dictionary = LOOP.finish_battle(run, outcome)
	var label := String(battle.get("setup", {}).get("label", ""))
	if arena != null:
		arena.queue_free()
		arena = null
	camp_root.visible = true
	if cam != null:
		cam.make_current()
	hud.visible = true
	_spawn_roster_visuals()
	shop = LOOP.shop_offers(run)
	offer = {}
	if run.over:
		mode = "over"
		status = "%s · %s" % [label, run.summary_text()]
	else:
		mode = "camp"
		var loot: Dictionary = res.get("loot", {})
		var wounds: Dictionary = res.get("wounds", {})
		status = "%s: %s · día %d · bolsa $%d · botín %d · heridas %d parte(s)" % [
			label, outcome, int(run.day), int(res.get("purse", 0)),
			(loot as Dictionary).size(),
			int((wounds as Dictionary).get("parts_damaged", 0))]
	_refresh_hud()
