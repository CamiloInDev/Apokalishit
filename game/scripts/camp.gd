extends Node3D
## Campamento entre peleas (carril BO, "modo partida: inicio solo").
##
##   re game -Camp                     (o: godot --path game scenes/camp.tscn)
##   godot --path game scenes/camp.tscn -- --origin=deudor
##
## El campamento es la capa de partida POR ENCIMA de la arena: mismo rig, misma
## cámara y misma luz que `arena_model.tscn`, pero aquí se administra el roster.
##
##   día · dinero · roster (vida por partes y amputaciones) · baúl con peso ·
##   reputación con la facción del pueblo
##
##   tecla 1  VENDER el botín del baúl    (precio de venta de `Economy`)
##   tecla 2  COMPRAR (tienda del pueblo) (listas de `economy.json` + `Economy`)
##   tecla 3  TRATAR al activo            (venda / botiquín de `Fighter`)
##   tecla 4  RECLUTAR (NPC neutral del tema; paga y entra al roster)
##   tecla 5  PELEAR (lanza `arena_model.tscn` con tu equipo y tu condición)
##   tecla 6  GUARDAR   ·   tecla 7  CARGAR
##   tecla 8  VIAJAR (4..6 destinos medidos; gasta días y tira encuentro)
##   tecla 9  PRÓTESIS: instala una del origen o del baúl en el miembro amputado
##            (solo parte amputada, `engineer` mínimo; el HUD pinta la activa y
##            su penalización)
##   tecla T  HABLAR con la facción del pueblo (grafo medido + frase propia);
##            las opciones que no pasan sus condiciones NO se ofrecen y lo que
##            dan (dinero, ítems, reputación) se aplica a la partida
##   ESC      salir (o cerrar el modo abierto)
##
## Carril BU: la pelea da XP por uso (`progression.gd`) y la facción del destino
## (o del origen, si no se viajó) manda en la arena con su doctrina y su arma
## (`travel.gd`, `docs/m3-progresion.md`, `docs/m3-viaje.md`).
##
## En la pelea, si el activo cae KO y hay un recluta sano, el recluta entra como
## RELEVO (la arena no tiene aliados simultáneos). Si el activo MUERE, la partida
## termina con el resumen. Al volver: el botín pasa al baúl, las heridas siguen
## (viven en el `Fighter`), sube el día y se descansa la noche.
##
## LÍMITES: sin movimiento libre, sin mundo, sin aliados simultáneos. Las prótesis
## se instalan en campaña (tecla 9) con la API de `fighter.gd`. Ver
## `docs/m3-partida.md`.

const RUN := preload("res://scripts/run_state.gd")
const LOOP := preload("res://scripts/run_loop.gd")
const ORIGINS := preload("res://scripts/origins.gd")
const F := preload("res://scripts/fighter.gd")
const FP := preload("res://scripts/faction_profile.gd")
const GP := preload("res://scripts/guard_pose.gd")   # CG: guardia con arma
const WVIS := preload("res://scripts/weapon_visual.gd")
const PROG := preload("res://scripts/progression.gd")
const TRAVEL := preload("res://scripts/travel.gd")
const NPC := preload("res://scripts/npc_talk.gd")
const DLG := preload("res://scripts/dialogue.gd")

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
## "camp" | "shop" | "recruit" | "travel" | "prosthetic" | "talk" | "over" | "battle"
var mode := "camp"
var shop: Array = []
## Libro de existencias de la tienda abierta: `stored_id -> unidades`. Se
## conserva mientras dure el campamento (Kenshi rellena por horas; aquí se
## rellena al volver a entrar en la partida). No se guarda: es de la visita.
var shop_stock := {}
var offer: Dictionary = {}
## Destinos del viaje abiertos con la tecla 8 (`Travel.destinations`).
var destinations: Array = []
## Descuento de la tienda abierta (0 = plaza; 0.8 = buhonero del camino).
var shop_discount := 0.0
## Prótesis que la partida puede instalar (tecla 9): origen pendiente + baúl.
var prosthetic_options: Array = []
## Diálogo abierto con `T`: saludo de `NpcTalk`, estado de mundo de la partida,
## opciones que pasan sus condiciones y texto del pack propio.
var talk: Dictionary = {}
var talk_options: Array = []
var talk_world: Dictionary = {}
var talk_faction := ""
var talk_line := ""
## Arena instanciada mientras dura la pelea (`null` en el campamento).
var arena = null
var battle: Dictionary = {}


func _ready() -> void:
	_build_camp()
	run = _initial_run()
	shop = LOOP.shop_offers(run, {"stock": shop_stock})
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
		var fighter = run.roster[i].get("fighter")
		visuals.append(_spawn_model(color, offset, yaw, fighter))


func _spawn_model(color: Color, pos: Vector3, yaw: float,
		fighter = null) -> Dictionary:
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
		# CG: el miembro lleva SU arma del roster (el maniqui de serie solo trae
		# la katana integrada, que `WeaponVisual` oculta). Con arma, guardia.
		var wv = WVIS.new()
		if wv.attach(fighter, model, String(visual["skel_path"])):
			visual["weapon_visual"] = wv
		visual["fighter"] = fighter
		GP.install_idle(ap, sk, String(visual["skel_path"]), fighter)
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
	var here := String(run.current_town)
	if here == "":
		here = String(run.home_town)
	lines.append("acampada: %s (%s) · viajes %d" % [
		TRAVEL.name_of(here) if here != "" else "?",
		TRAVEL.region_name(TRAVEL.region_of(here)) if here != "" else "?",
		int(run.trips)])
	lines.append("reputación: %s" % _reputation_text(here))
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
	lines.append("prótesis activas: %s" % LOOP.prosthetics_text(run))
	lines.append("prótesis por instalar (tecla 9): %s" % _prosthetics_text())
	if active != null:
		lines.append("skills: %s" % PROG.snapshot_text(run, active))
	if not (run.last_gains as Array).is_empty():
		lines.append("última pelea: subió %s" % PROG.levelups_text(run.last_gains))
	if mode == "camp":
		lines.append("próxima pelea: %s" % _next_fight_text())
	if mode == "travel":
		lines.append("")
		lines.append("VIAJAR — 1..%d elige · ESC vuelve al campamento" % destinations.size())
		for entry in destinations:
			var mark := ">" if int(entry.get("index", 0)) == 0 else " "
			lines.append(" %s %d) %s (%s) · %s · %.2f km · %d día(s) · botín %s" % [
					mark, int(entry.get("index", 0)) + 1, String(entry.get("name", "")),
					String(entry.get("region_name", "")),
					String(entry.get("faction_name", "")), float(entry.get("km", 0.0)),
					int(entry.get("days", 1)), String(entry.get("loot_tier", "low"))])
		lines.append("  marcha: %.1f km/día · hasta %d destinos · sin dos encuentros seguidos" % [
				TRAVEL.MARCH_KM_PER_DAY, TRAVEL.MAX_DESTINATIONS])
	if mode == "prosthetic":
		lines.append("")
		lines.append("PRÓTESIS — 1..%d instala en el miembro amputado · ESC vuelve"
				% prosthetic_options.size())
		for entry in prosthetic_options:
			var option: Dictionary = entry
			var mark := ">" if int(option.get("index", 0)) == 0 else " "
			var tag := "" if bool(option.get("can_attach", false)) \
					else "  ✗ " + String(option.get("reason", ""))
			lines.append(" %s %d) %s → %s [%s ×%d]%s" % [mark,
					int(option.get("index", 0)) + 1, String(option.get("name", "")),
					String(option.get("part_short", "")),
					String(option.get("source", "")), int(option.get("qty", 1)), tag])
		lines.append("  reglas: solo miembro amputado · %s mínimo · una por parte" % "engineer")
	if mode == "shop":
		lines.append("")
		lines.append("%s — tecla 1..%d compra · ESC vuelve" % [
				"BUHONERO DEL CAMINO (-20 %)" if shop_discount > 0.0 else "TIENDA",
				shop.size()])
		for entry in shop:
			var mark := ">" if int(entry.get("index", 0)) == 0 else " "
			lines.append(" %s %d) %s  $%d%s%s" % [mark, int(entry.get("index", 0)) + 1,
					String(entry.get("label", "")), int(entry.get("total", 0)),
					"" if bool(entry.get("affordable", false)) else "  (no alcanza)",
					"" if int(entry.get("stock", 9)) > 1 else "  (última)"])
	if mode == "talk":
		lines.append("")
		lines.append("HABLAR — %s%s" % [
				talk_faction if talk_faction != "" else "sin facción",
				"" if talk_line == "" else " · " + talk_line])
		if String(talk.get("speech", "")) != "":
			lines.append("  «%s»" % String(talk.get("speech", "")))
		for i in talk_options.size():
			var option: Dictionary = talk_options[i]
			lines.append("  %d) %s%s" % [i + 1,
					String((option as Dictionary).get("label", "")),
					String((option as Dictionary).get("note", ""))])
		var hidden: Array = talk.get("blocked_choices", [])
		if not hidden.is_empty():
			lines.append("  (%d opción(es) no disponibles por sus condiciones)" % hidden.size())
		lines.append("  1..%d responde · ESC corta la charla" % talk_options.size())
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
	lines.append("1 vender · 2 comprar · 3 tratar · 4 reclutar · 5 pelear · 6 guardar · 7 cargar · 8 viajar · 9 prótesis · T hablar · ESC salir")
	lines.append("» " + status)
	hud.text = "\n".join(lines)


## Reputación con la facción del pueblo: `Los Velados +25 (amistosa)`, o `-` si
## el pueblo no declara facción del tema (`world_names.json`).
func _reputation_text(town_id: String) -> String:
	var theme := TRAVEL.theme_faction(town_id) if town_id != "" else ""
	if theme == "":
		return "- (el pueblo no declara facción)"
	var value := int(run.reputation_of(theme))
	var mood := "neutral"
	if value <= NPC.REP_HOSTILE_AT:
		mood = "hostil"
	elif value >= NPC.REP_FRIENDLY_AT:
		mood = "amistosa"
	return "%s %+d (%s)" % [FP.faction_name(theme), value, mood]


## Prótesis PENDIENTES (origen) con el id de catálogo ya resuelto, para que se
## vea qué se va a instalar con la tecla 9.
func _prosthetics_text() -> String:
	if run.prosthetics.is_empty():
		return "-"
	var bits: Array = []
	for item in run.prosthetics:
		if not (item is Dictionary):
			continue
		var slot := String((item as Dictionary).get("slot", ""))
		var resolved := LOOP.prosthetic_id_for(item)
		bits.append("%s → %s (%s)" % [
			String((item as Dictionary).get("name", "prótesis")),
			resolved if resolved != "" else "id desconocido",
			String(F.PART_SHORT.get(slot, slot))])
	return " · ".join(bits)


func _next_fight_text() -> String:
	var setup: Dictionary = LOOP.battle_setup(run)
	if not bool(setup.get("ok", false)):
		return "-"
	var faction := String(setup.get("enemy_faction", ""))
	var faction_text := ""
	if faction != "":
		faction_text = " · contra %s" % FP.faction_name(faction)
	return "%s%s · %d rival(es) · set %d · relevos %d" % [
			String(setup.get("label", "")), faction_text,
			int(setup.get("enemies", 1)), int(setup.get("enemy_quality", 0)),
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
		"travel":
			_travel_key(key)
		"prosthetic":
			_prosthetic_key(key)
		"talk":
			_talk_key(key)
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
		KEY_8:
			open_travel()
		KEY_9:
			open_prosthetics()
		KEY_T:
			open_talk()
		_:
			status = "teclas: 1 vender · 2 comprar · 3 tratar · 4 reclutar · 5 pelear · 6 guardar · 7 cargar · 8 viajar · 9 prótesis · T hablar"
			_refresh_hud()


func _shop_key(key: int) -> void:
	var index := key - KEY_1
	if index >= 0 and index < shop.size():
		buy_offer(index)
		return


func _recruit_key(key: int) -> void:
	if key == KEY_1:
		recruit_npc()


func _travel_key(key: int) -> void:
	var index := key - KEY_1
	if index >= 0 and index < destinations.size():
		choose_destination(index)


func _talk_key(key: int) -> void:
	var index := key - KEY_1
	if index >= 0 and index < talk_options.size():
		choose_talk_option(index)


func _prosthetic_key(key: int) -> void:
	var index := key - KEY_1
	if index >= 0 and index < prosthetic_options.size():
		choose_prosthetic(index)


func _over_key(key: int) -> void:
	if key == KEY_7:
		load_run()


func _on_escape() -> void:
	if mode == "battle":
		# Durante la pelea no se sale con ESC: la pelea la cierra el resultado (y
		# así no se pierde la partida por pulsar la tecla equivocada).
		return
	if mode == "shop" or mode == "recruit" or mode == "travel" or mode == "talk" \
			or mode == "prosthetic":
		mode = "camp"
		shop_discount = 0.0
		talk = {}
		talk_options = []
		talk_line = ""
		prosthetic_options = []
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
	shop = LOOP.shop_offers(run, {"stock": shop_stock})
	_refresh_hud()
	return res


func open_shop() -> void:
	shop = LOOP.shop_offers(run, {"stock": shop_stock})
	shop_discount = 0.0
	mode = "shop"
	status = "tienda: elige con 1..%d" % shop.size()
	_refresh_hud()


func buy_offer(index: int) -> Dictionary:
	if index < 0 or index >= shop.size():
		status = "compra: oferta fuera de la lista"
		_refresh_hud()
		return {"ok": false, "error": "índice fuera de la lista"}
	var chosen: Dictionary = shop[index]
	var res: Dictionary = LOOP.buy(run, chosen, {"stock": shop_stock})
	if bool(res.get("ok", false)):
		status = "comprado %s ×%d por $%d%s · queda $%d" % [
			String(chosen.get("label", "")), int(chosen.get("qty", 1)),
			int(chosen.get("total", 0)),
			" (equipado)" if bool(res.get("equipped", false)) else "",
			int(run.money)]
		shop = TRAVEL.merchant_offers(run, {"stock": shop_stock}) \
				if shop_discount > 0.0 else LOOP.shop_offers(run, {"stock": shop_stock})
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
	shop_stock = {}
	shop = LOOP.shop_offers(run, {"stock": shop_stock})
	shop_discount = 0.0
	destinations = []
	offer = {}
	_spawn_roster_visuals()
	status = "cargada la partida guardada · día %d · %s" % [int(run.day),
			run.money_text()]
	_refresh_hud()
	return res


# --- Viaje (carril BU) --------------------------------------------------------

## Tecla 8: lista de 4..6 destinos cercanos con distancia, región y facción.
func open_travel() -> void:
	if run == null:
		return
	if run.over:
		status = "la partida terminó: 7 carga otra o ESC sale"
		_refresh_hud()
		return
	destinations = TRAVEL.destinations(run)
	for i in destinations.size():
		destinations[i]["index"] = i
	if destinations.is_empty():
		mode = "camp"
		status = "viajar: no hay destinos con posición y facción cerca"
		_refresh_hud()
		return
	mode = "travel"
	status = "viaje desde %s: elige con 1..%d" % [
			TRAVEL.name_of(TRAVEL.origin_town(run)), destinations.size()]
	_refresh_hud()


## Viaja al destino elegido: gasta días, da atletismo y tira el encuentro. Si
## sale pelea, la arena se monta en el acto con la facción del destino; si sale
## buhonero, se abre su tienda con descuento.
func choose_destination(index: int) -> Dictionary:
	if index < 0 or index >= destinations.size():
		status = "viaje: destino fuera de la lista"
		_refresh_hud()
		return {"ok": false, "error": "índice fuera de la lista"}
	var dest: Dictionary = destinations[index]
	var res: Dictionary = TRAVEL.travel_to(run, dest)
	destinations = []
	if not bool(res.get("ok", false)):
		mode = "camp"
		status = "viajar: " + String(res.get("error", "?"))
		_refresh_hud()
		return res
	var gains := String(res.get("text", ""))
	var base := "viaje a %s · %d día(s) · día %d" % [String(dest.get("name", "")),
			int(res.get("days", 0)), int(run.day)]
	match String(res.get("encounter", "nada")):
		"pelea":
			mode = "camp"
			status = "%s · ENCUENTRO con %s" % [base,
					String(dest.get("faction_name", ""))]
			_refresh_hud()
			start_battle()
		"comerciante":
			shop = res.get("offers", [])
			shop_discount = TRAVEL.MERCHANT_DISCOUNT
			mode = "shop"
			status = "%s · un buhonero vende en el camino (-20 %%)" % base
			_refresh_hud()
		_:
			mode = "camp"
			status = "%s · sin novedad%s" % [base,
					"" if gains == "" else " · subió " + gains]
			_refresh_hud()
	return res


# --- Prótesis (carril CE) -----------------------------------------------------

## Tecla `9`: lista las prótesis instalables (las del origen que siguen
## pendientes y las que están en el baúl) con el miembro al que van y si el
## activo puede llevarlas. La instalación la hace `RunLoop.install_prosthetic`,
## que valida parte amputada, lado y `engineer` mínimo con `fighter.gd`.
func open_prosthetics() -> void:
	if run == null:
		return
	if run.over:
		status = "la partida terminó: 7 carga otra o ESC sale"
		_refresh_hud()
		return
	prosthetic_options = LOOP.prosthetic_offers(run)
	if prosthetic_options.is_empty():
		mode = "camp"
		status = "prótesis: no hay ninguna pendiente ni en el baúl"
		_refresh_hud()
		return
	mode = "prosthetic"
	status = "prótesis: elige con 1..%d" % prosthetic_options.size()
	_refresh_hud()


## Instala la opción `index`. Si no se puede (parte sana, `engineer` corto, ya
## lleva una), NO se toca nada y el motivo queda en `status`.
func choose_prosthetic(index: int) -> Dictionary:
	if index < 0 or index >= prosthetic_options.size():
		status = "prótesis: opción fuera de la lista"
		_refresh_hud()
		return {"ok": false, "error": "índice fuera de la lista"}
	var option: Dictionary = prosthetic_options[index]
	var res: Dictionary = LOOP.install_prosthetic(run, String(option.get("id", "")))
	if bool(res.get("ok", false)):
		status = "prótesis %s en %s (%s) · capacidad %.0f→%.0f" % [
			String(res.get("name", res.get("id", ""))),
			String(F.PART_SHORT.get(String(res.get("part", "")),
					String(res.get("part", "")))),
			String(res.get("source", "")),
			float(res.get("part_max_before", 0.0)),
			float(res.get("part_max_after", 0.0))]
		prosthetic_options = LOOP.prosthetic_offers(run)
		mode = "camp"
	else:
		status = "prótesis: " + String(res.get("error", "no se pudo instalar"))
	_refresh_hud()
	return res


# --- Diálogo (carril CE) ------------------------------------------------------

## Tecla `T`: habla con la facción del pueblo donde se acampa. Usa el grafo
## MEDIDO (`Dialogue.pick`), el estado de mundo de la partida
## (`NpcTalk.world_state`) y la frase PROPIA del pack (`world_text.json`). Solo
## se ofrecen las opciones que pasan sus condiciones.
func open_talk() -> void:
	if run == null:
		return
	if run.over:
		status = "la partida terminó: 7 carga otra o ESC sale"
		_refresh_hud()
		return
	var town := String(run.current_town)
	if town == "":
		town = String(run.home_town)
	var theme := TRAVEL.theme_faction(town)
	var measured := TRAVEL.measured_faction(theme)
	var player_name := String(run.active_member().get("name", "usted"))
	var npc_label := "voz_de_" + (theme if theme != "" else town)
	var npc := {"label": npc_label, "faction": measured if measured != "" else theme}
	var opts := {
		"run": run,
		"faction": measured if measured != "" else theme,
		"theme": theme,
		"town": town,
		"npc": npc_label,
		"text_ctx": {
			"player": player_name,
			"town": TRAVEL.name_of(town),
			"faction": FP.faction_name(theme) if theme != "" else "esta gente",
		},
	}
	if theme != "":
		opts["text_faction"] = theme
	var seed_value := int(run.seed) + int(run.day) * 7 + int(run.trips) * 13
	talk = NPC.greeting(npc, seed_value, opts)
	talk_faction = FP.faction_name(theme) if theme != "" else "sin facción"
	if not bool(talk.get("ok", false)) or String(talk.get("line", "")) == "":
		mode = "camp"
		talk_options = []
		talk_line = ""
		status = "hablar: " + String(talk.get("note", "sin diálogo para esa facción"))
		_refresh_hud()
		return
	talk_world = NPC.world_state(run, {"faction": theme, "town": town})
	talk_options = _talk_options(String(talk.get("line", "")), talk_world)
	talk_line = "nodo %s · %d condición(es)" % [NPC.short_id(String(talk.get("line", ""))),
			int(talk.get("conditions", 0))]
	mode = "talk"
	status = "habla %s: %d opción(es)" % [talk_faction, talk_options.size()]
	_refresh_hud()


## Opciones que el juego puede ofrecer: id, etiqueta corta propia (ids y nombres
## de enum medidos, nunca texto de Kenshi) y nota con lo que harían.
func _talk_options(line_id: String, world_state: Dictionary) -> Array:
	var out: Array = []
	var split: Dictionary = NPC.choices_visible(line_id, world_state)
	for choice_id in split.get("visible", []):
		var node: Dictionary = DLG.node(String(choice_id))
		var kind := DLG.node_kind(String(choice_id))
		var effects: Array = []
		for name in _effect_names(String(choice_id)):
			effects.append(String(name))
		var note := ""
		if not effects.is_empty():
			note = "  · " + ", ".join(effects)
		out.append({
			"id": String(choice_id),
			"label": "%s (%s)" % [NPC.short_id(String(choice_id)), kind],
			"note": note,
			"node": node,
		})
	return out


## Nombres medidos de los efectos de un nodo (los mismos que pinta el saludo).
func _effect_names(node_id: String) -> Array:
	var out: Array = []
	for effect in DLG.effects(node_id):
		if not (effect is Dictionary):
			continue
		var action_id := String((effect as Dictionary).get("action", ""))
		var name := DLG.action_name(int(DLG.effect(action_id).get("name", -1)))
		if name != "":
			out.append(name)
	for ref in DLG.refs(node_id).get("give_item", []):
		if ref is Dictionary:
			out.append("give_item:%s" % String((ref as Dictionary).get("id", "")))
	for ref in DLG.refs(node_id).get("change_relations", []):
		if ref is Dictionary:
			out.append("rel:%s" % String((ref as Dictionary).get("id", "")))
	return out


## Responde la opción `index` del diálogo abierto: `NpcTalk.apply_choice` aplica
## los efectos del nodo y los devuelve a la partida (dinero, ítems, reputación).
func choose_talk_option(index: int) -> Dictionary:
	if index < 0 or index >= talk_options.size():
		status = "diálogo: opción fuera de la lista"
		_refresh_hud()
		return {"ok": false, "error": "índice fuera de la lista"}
	var option: Dictionary = talk_options[index]
	var line_id := String(talk.get("line", ""))
	var res: Dictionary = NPC.apply_choice(line_id, String(option.get("id", "")),
			{"run": run, "world": talk_world})
	status = "diálogo: " + String(res.get("summary", "?"))
	if bool(res.get("ok", false)) and not bool(res.get("end", true)) \
			and String(res.get("next", "")) != "":
		# La charla sigue en el nodo siguiente, con el mundo ya actualizado.
		talk["line"] = String(res.get("next", ""))
		talk_options = _talk_options(String(talk["line"]), talk_world)
		talk_line = "nodo %s" % NPC.short_id(String(talk["line"]))
		mode = "talk"
		_refresh_hud()
		return res
	mode = "camp"
	talk = {}
	talk_options = []
	talk_line = ""
	shop = LOOP.shop_offers(run, {"stock": shop_stock})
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
	# Escuadra del día / del destino ANTES de `add_child`: `_ready` monta los
	# rivales con estos valores (carril BU). Sin encuentro, la facción del origen.
	var setup_faction := String(setup.get("enemy_faction", ""))
	if setup_faction != "":
		arena.enemy_faction = setup_faction
	arena.enemy_role = String(setup.get("enemy_role", "default"))
	var setup_seed := int(setup.get("enemy_seed", 0))
	if setup_seed != 0:
		arena.enemy_seed = setup_seed
	# La plantilla la reparte el campamento por unidad después (la dificultad es
	# del día, no del preset de la facción); el arma también.
	arena.enemy_preset = ""
	add_child(arena)

	# El activo ES el luchador de la arena: una sola verdad mientras dure la pelea.
	var gear: Dictionary = setup.get("p1", {}).get("gear", {})
	var combat: Dictionary = setup.get("p1", {}).get("combat", {})
	arena.f1.load_state(gear)
	arena.f1.load_combat(combat)
	# La arena crea su P1 con la plantilla de la demo (`ninja_40`): el modo
	# partida manda. Se copian las SKILLS del miembro activo (con la progresión
	# por uso, carril BU: si no, cada pelea devolvería la plantilla del preset),
	# su facción y su condición para que el luchador de la arena SEA el de la
	# partida.
	var carried: Dictionary = setup.get("p1", {}).get("skills", {})
	if carried.is_empty():
		var preset := String(setup.get("p1", {}).get("preset", ""))
		if preset != "":
			carried = F.preset_values(preset, F.load_presets())
	arena.f1.skills = carried.duplicate(true)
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
	arena.reset_combat_stats()
	if arena.p1 != null:
		arena.p1.ap.play("idle")

	# Calidad del set enemigo según el día (DISEÑO: no hay dato de progresión),
	# plantilla medida del día, doctrina/arma de la facción que manda y recorte
	# de la escuadra (`RunLoop.battle_setup`).
	var enemy_preset := String(setup.get("enemy_preset", ""))
	var enemy_theme := String(setup.get("enemy_faction", ""))
	for i in arena.enemy_units.size():
		var unit: Dictionary = arena.enemy_units[i]
		var pieces: Array = []
		for piece_id in F.DEFAULT_ARMOR_SET:
			pieces.append({"id": String(piece_id),
					"quality": float(setup.get("enemy_quality", 30.0))})
		unit.fighter.equip_set(pieces)
		if enemy_theme != "":
			# Doctrina (multiplicadores y slots) de la facción del destino. Sin
			# preset: la dificultad la marca el día.
			unit.fighter.set_faction(enemy_theme, false)
		if enemy_preset != "":
			unit.fighter.skills = F.preset_values(enemy_preset, F.load_presets())
		var weapon_id := _faction_weapon(enemy_theme, i)
		if weapon_id != "":
			unit.fighter.equip_weapon(weapon_id)
	var wanted := clampi(int(setup.get("enemies", arena.enemy_units.size())), 1,
			arena.enemy_units.size())
	while arena.enemy_units.size() > wanted:
		var popped: Dictionary = arena.enemy_units.pop_back()
		if popped.get("visual") != null and is_instance_valid(popped.visual.root):
			popped.visual.root.queue_free()
	arena.target_index = 0
	arena._sync_target()
	arena._layout_squad()

	# Botín del destino (carril BU) y voz del saludo de la facción que manda.
	var tier := String(setup.get("loot_tier", ""))
	if tier in ["low", "mid", "high"]:
		arena.loot_tier = tier
		if bool(setup.get("encounter", false)):
			arena.loot_tier_source = "travel:" + String(setup.get("label", ""))
		else:
			arena.loot_tier_source = "role:" + String(setup.get("enemy_role",
					"default"))
	if enemy_theme != "":
		arena.talk_text_faction = enemy_theme
	var measured := String(setup.get("enemy_measured", ""))
	if measured != "":
		arena.talk_faction = measured

	battle = {"setup": setup, "active": true, "reserve_used": 0,
			"start_day": int(run.day)}
	mode = "battle"
	camp_root.visible = false
	hud.visible = false
	status = "pelea: " + String(setup.get("label", ""))
	return {"ok": true, "setup": setup}


## Arma del catálogo para una facción del tema (carril BU). El tema declara
## etiquetas de arma (`gear.weapons`, p. ej. `machete_de_penitencia`); se traduce
## a la CATEGORÍA medida con `FactionProfile.weapon_class` y se elige un arma de
## esa categoría de `weapons.json` de forma determinista (hash de facción y
## miembro). `""` si la facción no declara ninguna categoría; entonces el rival
## conserva la katana de la demo. LIMITE: no se modela la calidad del arma.
func _faction_weapon(theme: String, index: int) -> String:
	if theme == "":
		return ""
	var profile: Dictionary = FP.profile(theme)
	if profile.is_empty():
		return ""
	var classes: Dictionary = {}
	for label in (profile.get("gear", {}) as Dictionary).get("weapons", []):
		var category := FP.weapon_class(String(label))
		if category != "":
			classes[category] = true
	if classes.is_empty():
		return ""
	var categories: Array = classes.keys()
	categories.sort()
	var category := String(categories[_hash(theme) % categories.size()])
	var pool: Array = []
	for record in F.data()["weapons"]:
		if record is Dictionary and String(record.get("category", "")) == category \
				and float(record.get("value", 0)) > 0.0:
			pool.append(String(record.get("id", "")))
	if pool.is_empty():
		return ""
	pool.sort()
	return String(pool[(index + _hash(theme)) % pool.size()])


## FNV-1a de 32 bits (determinismo propio, el mismo de `run_loop.gd`).
func _hash(text: String) -> int:
	var value := 2166136261
	for byte in text.to_utf8_buffer():
		value = (value ^ int(byte)) & 0xFFFFFFFF
		value = (value * 16777619) & 0xFFFFFFFF
	return value


func _sync_roster_look() -> void:
	for visual in visuals:
		var fighter = visual.get("fighter")
		if fighter == null or visual.get("ap") == null:
			continue
		if visual.has("weapon_visual"):
			visual["weapon_visual"].refresh(fighter)
		var sk: Skeleton3D = visual.get("skeleton")
		if sk != null:
			GP.sync_idle(visual["ap"], sk,
					String(visual.get("skel_path", "")), fighter)


func _process(_delta: float) -> void:
	# CG: equipar desde el inventario o el botin cambia el arma y el idle.
	_sync_roster_look()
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
	# Contadores de la pelea -> progresión por uso (carril BU).
	var stats: Dictionary = {}
	if arena != null:
		stats = (arena.combat_stats as Dictionary).duplicate(true)
	var res: Dictionary = LOOP.finish_battle(run, outcome, stats)
	var label := String(battle.get("setup", {}).get("label", ""))
	if arena != null:
		arena.queue_free()
		arena = null
	camp_root.visible = true
	if cam != null:
		cam.make_current()
	hud.visible = true
	_spawn_roster_visuals()
	shop = LOOP.shop_offers(run, {"stock": shop_stock})
	offer = {}
	if run.over:
		mode = "over"
		status = "%s · %s" % [label, run.summary_text()]
	else:
		mode = "camp"
		var loot: Dictionary = res.get("loot", {})
		var wounds: Dictionary = res.get("wounds", {})
		var gains := String(res.get("text", ""))
		status = "%s: %s · día %d · bolsa $%d · botín %d · heridas %d parte(s)%s" % [
			label, outcome, int(run.day), int(res.get("purse", 0)),
			(loot as Dictionary).size(),
			int((wounds as Dictionary).get("parts_damaged", 0)),
			"" if gains == "" else " · subió " + gains]
	_refresh_hud()
