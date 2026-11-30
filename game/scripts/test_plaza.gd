extends SceneTree
## Test headless de la PLAZA JUGABLE (carril CB).
##
##   godot --headless --path game -s scripts/test_plaza.gd
##
## Cubre:
##   - los datos del sitio (Quebrada Verde / El Bajo Monte / La Banda del Sur)
##     contra `world_names.json` y `world_theme.json`;
##   - que la escena carga, con suelo que colisiona, tres materiales de terreno
##     y colisiones de edificios/cerca;
##   - P1 con el maniquí propio, `WalkCycle` instalado y movimiento real con
##     `CharacterBody3D` (incluido parar);
##   - los 3 NPC con facción válida y el saludo del grafo + pack de texto;
##   - el gatillo de encuentro: dispara UNA vez, no en bucle, y deja el pending
##     con la escuadra de `Travel` (misma facción y rol);
##   - el cierre de la pelea sin arena: el botín pasa al baúl, las heridas se
##     conservan, sube el día y la plaza vuelve a estar visible.

const RUN := preload("res://scripts/run_state.gd")
const F := preload("res://scripts/fighter.gd")
const FP := preload("res://scripts/faction_profile.gd")
const TR := preload("res://scripts/travel.gd")
const TEXT := preload("res://scripts/text_pack.gd")
const WC := preload("res://scripts/walk_cycle.gd")
const PLAZA_SCENE := preload("res://scenes/plaza.tscn")

var failures := 0
var checks := 0


func _initialize() -> void:
	print("== plaza jugable (carril CB) ==")
	_test_data()
	var plaza = await _make_plaza()
	if plaza != null:
		_test_scene(plaza)
		await _test_movement(plaza)
		await _test_npcs(plaza)
		await _test_encounter(plaza)
		_test_return(plaza)
		plaza.queue_free()
		await process_frame
		_check(not is_instance_valid(plaza), "la plaza se libera sin dejar nodos")
	if failures == 0:
		print("\n== PLAZA OK (%d checks) ==" % checks)
	else:
		print("\n== FALLOS PLAZA: %d de %d checks ==" % [failures, checks])
	quit(0 if failures == 0 else 1)


# --- datos -------------------------------------------------------------------

func _test_data() -> void:
	print("\n-- datos del sitio --")
	var file := FileAccess.open("res://data/plaza.json", FileAccess.READ)
	_check(file != null, "plaza.json se puede abrir")
	var doc = JSON.parse_string(file.get_as_text()) if file != null else null
	_check(doc is Dictionary, "plaza.json es un objeto JSON")
	var site: Dictionary = (doc as Dictionary).get("site", {}) if doc is Dictionary else {}
	_check(String(site.get("town_id", "")) == "trade_outpost",
			"el sitio es la colocación medida trade_outpost")
	_check(String(site.get("name", "")) == "Quebrada Verde",
			"el nombre propio es Quebrada Verde")
	_check(TR.name_of("trade_outpost") == String(site.get("name", "")),
			"el nombre coincide con world_names.json")
	_check(String(site.get("region_name", "")) == TR.region_name("amazonia"),
			"la región es El Bajo Monte (world_names.json)")
	_check(FP.has_faction(String(site.get("theme_faction", ""))),
			"la facción del sitio existe en world_theme.json")
	_check(FP.faction_name(String(site.get("theme_faction", ""))) == "La Banda del Sur",
			"la facción del sitio es La Banda del Sur")
	var npcs: Array = (doc as Dictionary).get("npcs", []) if doc is Dictionary else []
	_check(npcs.size() == 3, "el sitio declara 3 NPC")
	var valid := true
	for raw in npcs:
		var entry: Dictionary = raw
		if not FP.has_faction(String(entry.get("theme_faction", ""))):
			valid = false
		if not TEXT.has_faction(String(entry.get("theme_faction", ""))):
			valid = false
	_check(valid, "los 3 NPC tienen facción del tema con pack de texto")
	var enc: Dictionary = (doc as Dictionary).get("encounter", {}) if doc is Dictionary else {}
	_check(String(enc.get("town_id", "")) == "scout_post",
			"el encuentro usa el destino medido La Chagra (scout_post)")
	_check(float(site.get("ground_m", 0.0)) == 64.0,
			"el terreno es de 64 x 64 m")


func _make_plaza():
	var plaza = PLAZA_SCENE.instantiate()
	get_root().add_child(plaza)
	await process_frame
	await process_frame
	return plaza


# --- escena ------------------------------------------------------------------

func _test_scene(plaza) -> void:
	print("\n-- escena y colisión --")
	_check(plaza != null, "la escena plaza.tscn se instancia")
	_check(plaza.world_root != null, "hay un nodo World con el sitio")
	_check(plaza.run != null, "la plaza crea su partida (Sin nada)")
	_check(String(plaza.run.current_town) == "trade_outpost",
			"la partida arranca en Quebrada Verde")

	var ground = plaza.world_root.get_node_or_null("GroundBody")
	_check(ground is StaticBody3D, "el suelo es un StaticBody3D")
	if ground is StaticBody3D:
		_check(ground.collision_layer == 1, "el suelo está en la capa de colisión 1")
		var shape = ground.get_child(0)
		_check(shape is CollisionShape3D, "el suelo tiene CollisionShape3D")
		if shape is CollisionShape3D and shape.shape is BoxShape3D:
			_check((shape.shape as BoxShape3D).size == Vector3(64, 0.5, 64),
					"la caja del suelo mide 64 x 0,5 x 64 m")

	var patches := 0
	for child in plaza.world_root.get_children():
		if child is MeshInstance3D and String(child.name).begins_with("Ground_"):
			patches += 1
	_check(patches == 3, "hay 3 parches de terreno (pasto, tierra, arena)")
	_check(plaza._terrain_materials.size() == 3,
			"el terreno usa 3 materiales")
	if plaza._terrain_materials.size() == 3:
		_check(String(plaza._terrain_materials[0].resource_name) == "pasto"
				and String(plaza._terrain_materials[1].resource_name) == "tierra"
				and String(plaza._terrain_materials[2].resource_name) == "arena",
				"los materiales son pasto, tierra y arena")

	var bodies := 0
	var stack: Array = [plaza.world_root]
	while not stack.is_empty():
		var node = stack.pop_back()
		if node is StaticBody3D:
			bodies += 1
		for child in node.get_children():
			stack.append(child)
	_check(bodies >= 11, "suelo, bordes, edificios y cerca tienen colisión (%d)" % bodies)

	_check(plaza.p1_body is CharacterBody3D, "P1 es un CharacterBody3D")
	if plaza.p1_body is CharacterBody3D:
		_check(plaza.p1_body.collision_mask == 5,
				"P1 colisiona con suelo/edificios (1) y NPC (4)")
		var cap = plaza.p1_body.get_node_or_null("CollisionShape3D")
		_check(cap is CollisionShape3D and cap.shape is CapsuleShape3D,
				"P1 tiene cápsula de colisión")
	_check(plaza.p1_visual.get("skeleton") is Skeleton3D,
			"el maniquí de P1 trae Skeleton3D")
	var ap: AnimationPlayer = plaza.p1_visual.get("ap")
	_check(ap != null, "P1 tiene AnimationPlayer")
	if ap != null:
		_check(ap.has_animation("idle"), "P1 tiene animación idle")
		_check(ap.has_animation("walk"), "P1 tiene la animación walk de WalkCycle")
		var walk := ap.get_animation("walk")
		_check(walk != null and is_equal_approx(walk.length, WC.LENGTH_S),
				"el clip de andar dura el ciclo nominal de WalkCycle")
		_check(walk != null and walk.loop_mode == Animation.LOOP_LINEAR,
				"el clip de andar es un bucle lineal")

	_check(plaza.cam != null and plaza.cam.current,
			"la cámara 3/4 de la plaza es la activa")
	_check(plaza.hud != null, "hay HUD de la plaza")
	if plaza.hud != null:
		var text: String = plaza.hud.text
		_check(text.contains("QUEBRADA VERDE"), "el HUD pinta el nombre del sitio")
		_check(text.contains("El Bajo Monte"), "el HUD pinta la región")
		_check(text.contains("La Banda del Sur"), "el HUD pinta la facción")
		_check(text.contains("WASD") and text.contains("T hablar")
				and text.contains("ESC"), "el HUD pinta la ayuda de teclas")
		_check(text.contains("día 1"), "el HUD pinta el día de la partida")


# --- movimiento --------------------------------------------------------------

func _test_movement(plaza) -> void:
	print("\n-- P1 se mueve con el controlador --")
	var start: Vector3 = plaza.p1_body.global_position
	plaza.set_test_move(Vector2(0, -1))
	for i in 15:
		await physics_frame
	var moved: float = start.distance_to(plaza.p1_body.global_position)
	_check(moved > 0.05, "P1 avanza con la entrada de movimiento (%.2f m)" % moved)
	_check(plaza.p1_speed > 0.0, "el controlador calcula una velocidad > 0")
	_check(plaza.p1_visual.get("ap") != null
			and String(plaza.p1_visual["ap"].current_animation) == "walk",
			"mientras anda reproduce el clip walk")
	_check(plaza.p1_body.is_on_floor(), "P1 está apoyado en el suelo con colisión")

	var phase_before: float = plaza.p1_phase
	for i in 5:
		await physics_frame
	_check(plaza.p1_phase != phase_before,
			"la fase del paso avanza con la distancia")

	plaza.clear_test_move()
	for i in 6:
		await physics_frame
	_check(plaza.p1_speed == 0.0, "al soltar, la velocidad vuelve a 0")
	_check(String(plaza.p1_visual["ap"].current_animation) == "idle",
			"al parar vuelve a idle")


# --- NPC ---------------------------------------------------------------------

func _test_npcs(plaza) -> void:
	print("\n-- NPC y saludo --")
	_check(plaza.npc_nodes.size() == 3, "hay 3 NPC montados en la plaza")
	var valid := true
	var all_speech := true
	var all_pack := true
	var all_ok := true
	for i in plaza.npc_nodes.size():
		var entry: Dictionary = plaza.npc_nodes[i]["entry"]
		var theme := String(entry.get("theme_faction", ""))
		if not FP.has_faction(theme):
			valid = false
		var res: Dictionary = plaza.greet_npc(i)
		if not bool(res.get("ok", false)):
			all_ok = false
		if String(res.get("speech", "")) == "":
			all_speech = false
		if String(res.get("speech_faction", "")) != theme \
				or String(res.get("speech_context", "")) != "greeting":
			all_pack = false
	_check(valid, "los 3 NPC tienen una facción válida del tema")
	_check(all_ok, "los 3 NPC encuentran un nodo de diálogo medido")
	_check(all_speech, "los 3 saludos traen frase del pack propio")
	_check(all_pack, "la frase es del pack de su facción y contexto greeting")
	var last: Dictionary = plaza.greet_npc(0)
	_check(plaza.dialogue_text.contains(String(last.get("speech", ""))),
			"el HUD guarda la frase real del saludo")
	_check(plaza.hud.text.contains("hablaste con"),
			"el HUD anuncia la conversación")

	# Acercarse a un NPC cambia el aviso de T.
	var npc_root: Node3D = plaza.npc_nodes[1]["root"]
	plaza.p1_body.position = npc_root.position + Vector3(0.8, 0, 0)
	await process_frame
	await process_frame
	_check(plaza.nearest_npc() == 1, "el NPC más cercano se detecta por distancia")
	_check(plaza.hud.text.contains("T: hablar con"),
			"el HUD ofrece hablar cuando hay un NPC cerca")
	_check(plaza.greet_npc(-1).is_empty(), "un índice de NPC inválido no saluda")


# --- encuentro ----------------------------------------------------------------

func _test_encounter(plaza) -> void:
	print("\n-- gatillo de encuentro --")
	plaza.battle_enabled = false
	var spec: Dictionary = plaza.encounter_spec()
	var spawn: Dictionary = spec.get("setup", {})
	var squad: Dictionary = spec.get("squad", {})
	_check(bool(squad.get("ok", false)), "la escuadra del encuentro sale del árbitro")
	_check(String(spawn.get("theme_faction", "")) == "cortocircuito",
			"el encuentro es de Los Tóxicos (La Chagra)")
	_check(String(squad.get("faction", "")) == "flotsam_ninjas",
			"la facción medida de Los Tóxicos es flotsam_ninjas")
	_check(int(squad.get("size", 0)) >= 1 and int(squad.get("size", 0)) <= 4,
			"la escuadra se recorta a 1..4 rivales")
	_check(String(spawn.get("town", "")) == "scout_post",
			"el destino medido es scout_post")
	_check(String(spawn.get("loot_tier", "")) in ["low", "mid", "high"],
			"el tier de botín del destino es válido")
	_check(plaza.encounter_armed and not plaza.encounter_used,
			"el gatillo arranca armado y sin usar")

	# Entrar en la zona dispara el encuentro por sí solo.
	var zone: Vector3 = plaza._zone_position()
	_check(plaza._zone_distance() > float(plaza.data["encounter"]["radius_m"]),
			"desde el spawn la zona de arena está lejos")
	plaza.p1_body.position = zone
	await process_frame
	await process_frame
	_check(plaza.encounter_triggers == 1,
			"entrar en la zona dispara el encuentro UNA vez")
	_check(not plaza.encounter_armed and plaza.encounter_used,
			"el gatillo queda desarmado tras disparar")
	_check(not plaza.run.pending_encounter.is_empty(),
			"el encuentro queda pendiente para la arena")
	_check(String(plaza.encounter_setup.get("theme_faction", "")) == "cortocircuito",
			"el pending lleva la facción del destino")
	_check(plaza.arena == null, "en modo test no se monta la arena")

	# Volver a entrar (o llamar otra vez) no lo repite.
	var again: Dictionary = plaza._trigger_encounter()
	await process_frame
	_check(again.is_empty(), "el gatillo no se repite si ya se usó")
	_check(plaza.encounter_triggers == 1,
			"el contador de disparos se queda en 1 (no hay bucle)")


# --- vuelta de la pelea -------------------------------------------------------

func _test_return(plaza) -> void:
	print("\n-- vuelta de la pelea: vida y botín --")
	var fighter = plaza.run.p1()
	_check(fighter != null, "hay un P1 de partida antes de cerrar la pelea")
	fighter.take_hit({"total": 8.0, "cut": 3.0, "blunt": 5.0,
			"pierce": 0.0, "stun": 0.0}, "chest")
	fighter.inventory["cactus_rum"] = 2
	var day_before: int = int(plaza.run.day)
	var money_before: int = int(plaza.run.money)
	var res: Dictionary = plaza._finish_encounter("victoria")
	_check(bool(res.get("ok", false)), "cerrar la pelea devuelve un resultado válido")
	_check(plaza.run.p1() == fighter,
			"el P1 de la plaza es el mismo luchador tras la pelea")
	_check(plaza.run.stash_count("cactus_rum") == 2,
			"el botín de la pelea pasa al baúl de la partida")
	_check(fighter.inventory.is_empty(), "el inventario del luchador se vacía al baúl")
	_check(not fighter.is_dead(), "P1 sigue vivo (no murió en la pelea)")
	_check(fighter.hp > 0.0, "P1 conserva vida tras volver")
	var wounds: Dictionary = res.get("wounds", {})
	_check(int(wounds.get("parts_damaged", 0)) > 0,
			"las heridas de la pelea se conservan en el luchador")
	_check(plaza.run.pending_encounter.is_empty(),
			"el encuentro pendiente se consume al terminar")
	_check(int(plaza.run.day) == day_before + 1, "la pelea sube el día")
	_check(int(plaza.run.money) > money_before, "la pelea paga la bolsa")
	_check(plaza.arena == null and plaza.battle.is_empty(),
			"la arena se libera y la plaza vuelve a su estado normal")
	_check(plaza.world_root.visible, "la plaza vuelve a estar visible")
	_check(plaza.hud_layer.visible, "el HUD de la plaza vuelve a estar visible")
	_check(plaza.hud.text.contains("botín"), "el HUD resume el botín de la pelea")
	_check(plaza.encounter_used, "el encuentro sigue usado: no se rearma en bucle")


# --- utilidades ---------------------------------------------------------------

func _check(ok: bool, label: String) -> void:
	checks += 1
	if ok:
		print("  [OK] " + label)
	else:
		failures += 1
		print("  [FALLO] " + label)
