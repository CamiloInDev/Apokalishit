extends SceneTree
## Test headless de los EFECTOS DE DIALOGO (suite 29, carril AY):
## `game/scripts/dialogue_effects.gd` + `NpcTalk.apply_choice`.
##
##   godot --headless --path game -s scripts/test_dialogue_effects.gd
##
## QUE COMPRUEBA
##   1. la tabla de acciones cableadas: 4, 8, 9, 36 y 59, con su evidencia;
##      una desconocida, `DA_NONE`, una sin cuerpo medido (22) y una con cuerpo
##      pero sin sistema (6) NO mutan y dicen por que;
##   2. `ref.give item` de lineas REALES: entra al inventario del jugador y la
##      direccion `T_TARGET` (sintetica, el volcado solo trae `T_ME`) lo saca;
##   3. `ref.change relations` de lineas REALES: cambia la pareja con la faccion
##      del jugador, se recorta a -100..100 y sin `player_faction` no muta;
##      `DA_AFFECT_RELATIONS` se delega a los refs (no se aplica dos veces);
##   4. `DA_TAKE_MONEY` / `DA_GIVE_MONEY` sobre `world.money`, con falta de
##      fondos y sin modelo de dinero -> sin mutar;
##   5. `DA_LOCK_THIS_DIALOG` bloquea `apply_choice` y `DA_END` cierra el hilo;
##   6. `treat()`: venda/botiquin con items reales, gasta UNA unidad y no gasta
##      nada si el tratamiento falla (no hay accion de curar en el enum);
##   7. `apply_node` es transaccional: si algo falla no aplica nada;
##   8. `NpcTalk.apply_choice` usa el grafo (`choices`/`next`) y devuelve resumen;
##   9. ley: cero texto de Kenshi, nombres de enum cortos y ningun `text`.

const EF := preload("res://scripts/dialogue_effects.gd")
const NT := preload("res://scripts/npc_talk.gd")
const DLG := preload("res://scripts/dialogue.gd")
const F := preload("res://scripts/fighter.gd")
const FACTION := preload("res://scripts/faction.gd")

## Lineas REALES del volcado usadas en el test (ids, sin texto).
const GIVE_LINE := "60137-Dialogue.mod"          # building_material x5, T_ME
const GIVE_LINE_2 := "53870-Dialogue.mod"        # ration_pack x1, T_ME
const GIVE_LINE_MANY := "53936-Dialogue.mod"     # bread/meatwrap/greenfruit
const LOCK_GIVE_LINE := "1534124-__Fixes.mod"    # grog+sake x1 y lock
const REL_LINE := "51005-Dialogue.mod"           # flotsam -75, holy +75
const REL_DELEGATED := "58826-Dialogue.mod"      # DA_AFFECT_RELATIONS + 3 refs
const TAKE_MONEY_LINE := "15319-Dialogue.mod"    # DA_TAKE_MONEY 300
const GIVE_MONEY_LINE := "6940-Dialogue.mod"     # DA_GIVE_MONEY 100

const PLAYER_FACTION := "united_cities"

var failures := 0


func _initialize() -> void:
	print("== efectos de dialogo ==")
	await process_frame
	_test_table()
	_test_give_items()
	_test_relations()
	_test_money()
	_test_lock_and_end()
	_test_treat()
	_test_unknown_no_mutation()
	_test_node_transaction()
	_test_choice()
	_test_sweep()
	if failures == 0:
		print("\n== EFECTOS OK ==")
	else:
		print("\n== FALLOS EFECTOS: %d ==" % failures)
	quit(0 if failures == 0 else 1)


func _fighter(medic := 10.0):
	var f = F.new("P1", "katana", "",
			{"medic": medic, "defence": 10.0, "toughness2": 25.0, "katana": 50.0},
			F.PROVISIONAL_MAX_HP, 11)
	f.equip_default_set()
	return f


func _ctx(world := {}, fighter = null, extra := {}) -> Dictionary:
	var out := {"world": world, "fighter": fighter if fighter != null else _fighter(),
			"player_faction": PLAYER_FACTION, "relation": 0, "npc": "P2-1"}
	for key in extra:
		out[key] = extra[key]
	return out


# --- 1. tabla -----------------------------------------------------------------
func _test_table() -> void:
	print("\n-- tabla de acciones cableadas --")
	var modeled: Dictionary = EF.modeled_actions()
	_check(modeled.size() == 5, "5 acciones cableadas (%d)" % modeled.size())
	for id in [4, 8, 9, 36, 59]:
		_check(modeled.has(id), "cableada la accion %d" % id)
		var info: Dictionary = modeled[id]
		_check(String(info.get("name", "")) == DLG.action_name(id),
				"%d -> %s (nombre medido)" % [id, info.get("name", "?")])
		_check(String(info.get("evidence", "")).length() > 20,
				"%d trae evidencia escrita" % id)
	_check(EF.action_evidence("DA_TAKE_MONEY") != "", "action_evidence por nombre")
	_check(EF.action_evidence(8) != "", "action_evidence por entero")
	_check(EF.action_evidence("DA_NO_EXISTE") == "", "nombre inexistente -> \"\"")

	var unknown: Dictionary = EF.apply("999-no-existe.mod")
	_check(not bool(unknown.get("ok", true)) and unknown.get("reason") == "desconocida",
			"accion desconocida -> ok=false, desconocida")
	_check((unknown.get("changes", []) as Array).is_empty(),
			"accion desconocida no trae cambios")
	var none: Dictionary = EF.apply(0)
	_check(none.get("reason") == "descartada_por_el_constructor",
			"DA_NONE la descarta el constructor (%s)" % none.get("reason", "?"))
	var no_body: Dictionary = EF.apply(22)
	_check(no_body.get("reason") == "sin_cuerpo",
			"DA_MATES_KILL_ME (22) -> sin_cuerpo")
	var unmodeled: Dictionary = EF.apply(6)
	_check(unmodeled.get("reason") == "sin_modelo",
			"DA_ATTACK_CHASE_FOREVER (6) -> sin_modelo")
	_check(String(unmodeled.get("evidence", "")) == "",
			"sin_modelo no finge evidencia de aplicacion")
	var no_action: Dictionary = EF.apply({"action": null})
	_check(not bool(no_action.get("ok", true)) and no_action.get("reason") == "desconocida",
			"efecto con action null -> desconocida, sin reventar")
	var line := EF.summary(EF.apply(8))
	_check(line.begins_with("efecto:") and line.find("DA_TAKE_MONEY") >= 0,
			"summary de apply() no revienta (%s)" % line)


# --- 2. items -----------------------------------------------------------------
func _test_give_items() -> void:
	print("\n-- ref.give item: entra al inventario --")
	var f = _fighter()
	var world := {}
	var res: Dictionary = EF.apply_node(GIVE_LINE, _ctx(world, f))
	_check(bool(res.get("ok", false)), "60137 aplica (%s)" % res.get("note", ""))
	_check(int(f.inventory_count("building_material")) == 5,
			"building_material x5 en el inventario (%d)"
			% int(f.inventory_count("building_material")))
	_check((res.get("applied", []) as Array).size() == 1, "1 efecto aplicado")
	_check(String(res.get("summary", "")).find("give_item") >= 0,
			"el resumen nombra el ref aplicado (%s)" % res.get("summary", ""))

	var f2 = _fighter()
	var res2: Dictionary = EF.apply_node(GIVE_LINE_2, _ctx({}, f2))
	_check(bool(res2.get("ok", false)), "53870 aplica")
	_check(int(f2.inventory_count("ration_pack")) == 1, "ration_pack x1")

	var f3 = _fighter()
	var res3: Dictionary = EF.apply_node(GIVE_LINE_MANY, _ctx({}, f3))
	_check(bool(res3.get("ok", false)), "53936 aplica")
	_check(int(f3.inventory_count("bread")) == 1, "bread x1")
	_check(int(f3.inventory_count("meatwrap")) == 1, "meatwrap x1")
	_check(int(f3.inventory_count("greenfruit")) == 1, "greenfruit x1")

	# item que no existe: ni entra ni aborta el inventario
	var f4 = _fighter()
	var before: Dictionary = f4.inventory.duplicate()
	var bad: Dictionary = EF.apply({
		"ref": "give_item", "id": "no_such_item", "params": [1],
	}, _ctx({}, f4, {"speaker": 0}))
	_check(not bool(bad.get("ok", true)) and bad.get("reason") == "item_desconocido",
			"item desconocido -> item_desconocido")
	_check(JSON.stringify(before) == JSON.stringify(f4.inventory),
			"item desconocido no muta el inventario")

	var null_item: Dictionary = EF.apply({
		"ref": "give_item", "id": null, "params": [1],
	}, _ctx({}, f4, {"speaker": 0}))
	_check(null_item.get("reason") == "item_no_resuelto", "id null -> item_no_resuelto")
	var zero: Dictionary = EF.apply({
		"ref": "give_item", "id": "bread", "params": [0],
	}, _ctx({}, f4, {"speaker": 0}))
	_check(zero.get("reason") == "cantidad_invalida", "cantidad 0 -> invalida")

	# el volcado solo trae T_ME; T_TARGET (sintetico) saca del inventario
	var f5 = _fighter()
	f5.pick_up({"id": "ration_pack", "qty": 2})
	var take: Dictionary = EF.apply({
		"ref": "give_item", "id": "ration_pack", "params": [1],
	}, _ctx({}, f5, {"speaker": 1}))
	_check(bool(take.get("ok", false)), "T_TARGET aplica la entrega")
	_check(int(f5.inventory_count("ration_pack")) == 1, "sale 1 -> quedan 1")
	_check(_change_direction(take) == "sale", "el cambio dice 'sale'")
	var take2: Dictionary = EF.apply({
		"ref": "give_item", "id": "ration_pack", "params": [2],
	}, _ctx({}, f5, {"speaker": 1}))
	_check(not bool(take2.get("ok", true)) and take2.get("reason") == "sin_item",
			"no hay 2 -> sin_item")
	_check(int(f5.inventory_count("ration_pack")) == 1, "sin_item no muta")
	var speaker2: Dictionary = EF.apply({
		"ref": "give_item", "id": "ration_pack", "params": [1],
	}, _ctx({}, f5, {"speaker": 2}))
	_check(speaker2.get("reason") == "hablante_no_modelado",
			"hablante interjector -> hablante_no_modelado")


# --- 3. relaciones ------------------------------------------------------------
func _test_relations() -> void:
	print("\n-- ref.change relations: cambia la pareja y recorta --")
	var world := {}
	var res: Dictionary = EF.apply_node(REL_LINE, _ctx(world))
	_check(bool(res.get("ok", false)), "51005 aplica relaciones (%s)" % res.get("note", ""))
	_check((res.get("applied", []) as Array).size() == 1, "1 grupo de relaciones")
	_check((res.get("changes", []) as Array).size() == 2, "2 facciones cambiadas")
	var relations: Dictionary = world.get("faction_relations", {})
	var flotsam := _pair("flotsam_ninjas", PLAYER_FACTION)
	var holy := _pair("the_holy_nation", PLAYER_FACTION)
	_check(relations.has(flotsam), "la pareja de flotsam queda en el mundo")
	_check(relations.has(holy), "la pareja holy queda en el mundo")
	var base_flotsam := FACTION.relation("flotsam_ninjas", PLAYER_FACTION)
	var base_holy := FACTION.relation("the_holy_nation", PLAYER_FACTION)
	_check(int(relations.get(flotsam, 0)) == clampi(base_flotsam - 75, -100, 100),
			"flotsam -75 -> %d" % int(relations.get(flotsam, 0)))
	_check(int(relations.get(holy, 0)) == clampi(base_holy + 75, -100, 100),
			"holy +75 -> %d" % int(relations.get(holy, 0)))

	# recorte por arriba y por abajo
	var world2 := {"faction_relations": {holy: 90, flotsam: -90}}
	var res2: Dictionary = EF.apply_node(REL_LINE, _ctx(world2))
	_check(bool(res2.get("ok", false)), "segunda pasada aplica")
	_check(int(world2["faction_relations"][holy]) == 100, "recorta a +100")
	_check(int(world2["faction_relations"][flotsam]) == -100, "recorta a -100")
	var clipped := 0
	for change in res2.get("changes", []):
		if bool(change.get("clipped", false)):
			clipped += 1
	_check(clipped == 2, "las dos se marcan clipped (%d)" % clipped)

	# sin faccion del jugador no muta
	var world3 := {}
	var no_player: Dictionary = EF.apply_node(REL_LINE,
			{"world": world3, "player_faction": ""})
	_check(not bool(no_player.get("ok", true))
			and no_player.get("note", "").begins_with("change_relations"),
			"sin player_faction -> falla")
	_check((world3.get("faction_relations", {}) as Dictionary).is_empty(),
			"sin player_faction no crea relaciones")

	# linea con DA_AFFECT_RELATIONS + refs: el parametro no se aplica dos veces
	var world4 := {}
	var delegated: Dictionary = EF.apply_node(REL_DELEGATED, _ctx(world4))
	_check(bool(delegated.get("ok", false)), "58826 aplica")
	_check((delegated.get("applied", []) as Array).size() == 1,
			"1 grupo (no 2) aplicado")
	_check((delegated.get("skipped", []) as Array).size() == 1,
			"DA_AFFECT_RELATIONS se omite como delegado")
	var skipped_plan: Dictionary = (delegated.get("skipped", []) as Array)[0]
	_check(skipped_plan.get("reason") == "delegado_a_refs", "razon delegado_a_refs")
	_check(int((world4["faction_relations"] as Dictionary).get(
			_pair("slave_traders", PLAYER_FACTION), 0))
			== clampi(FACTION.relation("slave_traders", PLAYER_FACTION) + 3, -100, 100),
			"slave_traders +3")
	_check(int((world4["faction_relations"] as Dictionary).get(
			_pair("anti_slavers", PLAYER_FACTION), 0))
			== clampi(FACTION.relation("anti_slavers", PLAYER_FACTION) - 3, -100, 100),
			"anti_slavers -3")

	# ref suelto
	var world5 := {}
	var single: Dictionary = EF.apply({
		"ref": "change_relations",
		"entries": [{"id": "the_holy_nation", "params": [-5]}],
	}, {"world": world5, "player_faction": PLAYER_FACTION})
	_check(bool(single.get("ok", false)), "ref suelto aplica")
	_check(int((world5["faction_relations"] as Dictionary).get(holy, 0))
			== clampi(FACTION.relation("the_holy_nation", PLAYER_FACTION) - 5, -100, 100),
			"ref suelto -5")


# --- 4. dinero ----------------------------------------------------------------
func _test_money() -> void:
	print("\n-- dinero medido (DA_TAKE_MONEY / DA_GIVE_MONEY) --")
	var world := {"money": 1000}
	var res: Dictionary = EF.apply_node(TAKE_MONEY_LINE, _ctx(world))
	_check(bool(res.get("ok", false)), "15319 cobra (%s)" % res.get("note", ""))
	_check(int(world.get("money", 0)) == 700, "1000 - 300 = 700 (%d)" % int(world["money"]))
	_check((res.get("applied", []) as Array).size() == 1, "1 efecto aplicado")

	var world2 := {"money": 500}
	var gift: Dictionary = EF.apply_node(GIVE_MONEY_LINE, _ctx(world2))
	_check(bool(gift.get("ok", false)), "6940 da dinero")
	_check(int(world2.get("money", 0)) == 600, "500 + 100 = 600 (%d)" % int(world2["money"]))

	var world3 := {"money": 100}
	var poor: Dictionary = EF.apply_node(TAKE_MONEY_LINE, _ctx(world3))
	_check(not bool(poor.get("ok", true)), "sin fondos -> falla")
	_check(poor.get("reason") == "sin_dinero",
			"la razon es sin_dinero (%s)" % poor.get("reason", ""))
	_check(int(world3.get("money", -1)) == 100, "sin fondos no muta")

	var world4 := {}
	var no_model: Dictionary = EF.apply_node(TAKE_MONEY_LINE, _ctx(world4))
	_check(not bool(no_model.get("ok", true)), "sin world.money -> falla")
	_check(not world4.has("money"), "sin modelo de dinero no aparece la clave")
	_check(no_model.get("reason") == "sin_dinero_en_el_mundo",
			"la razon avisa de que no hay modelo de dinero")

	var effect: Dictionary = DLG.effects(TAKE_MONEY_LINE)[0].duplicate()
	effect.erase("params")
	var no_amount: Dictionary = EF.apply(effect, _ctx({"money": 100}))
	_check(no_amount.get("reason") == "sin_importe", "efecto sin importe -> sin_importe")


# --- 5. bloqueo y fin ---------------------------------------------------------
func _test_lock_and_end() -> void:
	print("\n-- DA_LOCK_THIS_DIALOG y DA_END --")
	var f = _fighter()
	var world := {}
	var res: Dictionary = EF.apply_node(LOCK_GIVE_LINE, _ctx(world, f))
	_check(bool(res.get("ok", false)), "1534124 aplica (%s)" % res.get("note", ""))
	_check(bool(world.get("dialogue_locked", false)), "el dialogo queda bloqueado")
	_check(int(f.inventory_count("grog")) == 1, "grog entra")
	_check(int(f.inventory_count("sake")) == 1, "sake entra")
	_check((res.get("applied", []) as Array).size() == 3, "3 efectos (lock + 2 items)")

	var end: Dictionary = EF.apply(59)
	_check(bool(end.get("ok", false)) and bool(end.get("end", true)),
			"DA_END -> ok y end")
	_check(end.get("name") == "DA_END", "DA_END se llama por su nombre medido")

	# el bloqueo impide la siguiente eleccion
	var blocked: Dictionary = NT.apply_choice(REL_LINE, "", _ctx(world))
	_check(not bool(blocked.get("ok", true)), "apply_choice bloqueado")
	_check(String(blocked.get("note", "")).begins_with("dialogo_bloqueado"),
			"la nota dice dialogo_bloqueado")


# --- 6. curar -----------------------------------------------------------------
func _test_treat() -> void:
	print("\n-- treat(): venda y botiquin, gasta UNA unidad --")
	var f = _fighter()
	f.take_hit({"total": float(f.part_max["left_leg"]) + 1.0, "cut": 20.0},
			"left_leg", 1.2)
	_check(f.bleed_rate > 0.0, "control: sangra")
	f.pick_up({"id": "basic_first_aid_kit", "qty": 1})
	var bandage: Dictionary = EF.treat({"fighter": f}, "basic_first_aid_kit")
	_check(bool(bandage.get("ok", false)), "la venda aplica (%s)" % bandage.get("reason", ""))
	_check(bandage.get("kind") == "venda", "se clasifica como venda")
	_check(absf(float(f.bleed_rate)) < 1e-6, "el sangrado se corta")
	_check(int(f.inventory_count("basic_first_aid_kit")) == 0, "gasta la venda")

	f.take_hit({"total": 10.0, "cut": 5.0}, "chest")
	var before := float(f.part_damage["chest"])
	f.pick_up({"id": "standard_first_aid_kit", "qty": 1})
	var medkit: Dictionary = EF.treat({"fighter": f}, "standard_first_aid_kit", "chest")
	_check(bool(medkit.get("ok", false)), "el botiquin aplica")
	_check(medkit.get("kind") == "botiquin", "se clasifica como botiquin")
	_check(float(f.part_damage["chest"]) < before, "cura la parte (%.1f -> %.1f)"
			% [before, float(f.part_damage["chest"])])
	_check(int(f.inventory_count("standard_first_aid_kit")) == 0, "gasta el botiquin")

	var f2 = _fighter()
	var no_item: Dictionary = EF.treat({"fighter": f2}, "basic_first_aid_kit")
	_check(not bool(no_item.get("ok", true)) and no_item.get("reason") == "sin_item",
			"sin item -> sin_item")
	_check(not bool(no_item.get("consumed", true)), "sin item no consume")

	var f3 = _fighter()
	f3.pick_up({"id": "bread", "qty": 1})
	var not_treat: Dictionary = EF.treat({"fighter": f3}, "bread")
	_check(not_treat.get("reason") == "no_es_tratamiento", "bread no es tratamiento")
	_check(int(f3.inventory_count("bread")) == 1, "bread no se gasta")

	var no_fighter: Dictionary = EF.treat({}, "basic_first_aid_kit")
	_check(no_fighter.get("reason") == "sin_luchador", "sin fighter -> sin_luchador")

	# sin accion de curar en el enum: no se inventa una
	var heal_names := []
	for value in DLG.enum_table("action"):
		var name := String(DLG.enum_table("action")[value])
		if name.find("HEAL") >= 0 or name.find("BANDAGE") >= 0:
			heal_names.append(name)
	_check(heal_names.is_empty(), "no hay DA_HEAL/DA_BANDAGE en los 60 nombres")


# --- 7. nada muta al fallar ---------------------------------------------------
func _test_unknown_no_mutation() -> void:
	print("\n-- fallo = cero mutaciones --")
	var f = _fighter()
	f.pick_up({"id": "bread", "qty": 1})
	var world := {"money": 100, "faction_relations": {"a|b": 10}}
	var before_inv := JSON.stringify(f.inventory)
	var before_world := JSON.stringify(world)
	var probes := [
		EF.apply("999-no-existe.mod", _ctx(world, f)),
		EF.apply(0, _ctx(world, f)),
		EF.apply(22, _ctx(world, f)),
		EF.apply(6, _ctx(world, f)),
		EF.apply({"ref": "give_item", "id": "no_such_item", "params": [1]},
				_ctx(world, f, {"speaker": 0})),
		EF.apply({"ref": "give_item", "id": "bread", "params": [5]},
				_ctx(world, f, {"speaker": 1})),
	]
	var all_failed := true
	for probe in probes:
		if bool(probe.get("ok", true)) or not (probe.get("changes", []) as Array).is_empty():
			all_failed = false
	_check(all_failed, "6 sondas fallidas sin cambios")
	_check(JSON.stringify(f.inventory) == before_inv, "inventario intacto")
	_check(JSON.stringify(world) == before_world, "mundo intacto")


# --- 8. transaccion del nodo --------------------------------------------------
func _test_node_transaction() -> void:
	print("\n-- apply_node: transaccional --")
	var world := {}
	var f = _fighter()
	var bad: Dictionary = EF.apply_node(REL_LINE,
			{"world": world, "fighter": f, "player_faction": ""})
	_check(not bool(bad.get("ok", true)), "nodo con relacion fallida -> ok=false")
	_check((bad.get("changes", []) as Array).is_empty(), "no commitea cambios")
	_check((world.get("faction_relations", {}) as Dictionary).is_empty(),
			"el mundo no cambia")
	_check((bad.get("failed", []) as Array).size() == 1, "1 plan fallido listado")

	var missing: Dictionary = EF.apply_node("no-existe.mod", _ctx({}, f))
	_check(not bool(missing.get("ok", true)) and missing.get("note") == "nodo_desconocido",
			"nodo desconocido -> nodo_desconocido")
	_check(String(missing.get("summary", "")).begins_with("efectos: 0"),
			"el resumen del nodo desconocido no finge efectos")

	# nodo real con dinero y sin refs de item: ok
	var plain: Dictionary = EF.apply_node(GIVE_MONEY_LINE, _ctx({"money": 0}, f))
	_check(bool(plain.get("ok", true)), "nodo de dinero con monedero sigue ok")


# --- 9. NpcTalk.apply_choice --------------------------------------------------
func _test_choice() -> void:
	print("\n-- NpcTalk.apply_choice sobre el grafo --")
	var npc = _fighter()
	npc.label = "P2-1"
	var greet: Dictionary = NT.greeting(npc, 42, {"faction": "berserkers", "relation": -1})
	_check(bool(greet.get("ok", false)), "hay saludo para berserkers")
	var line := String(greet.get("line", ""))
	var options: Array = greet.get("choices", [])
	_check(not options.is_empty(), "el saludo trae opciones (%d)" % options.size())
	var choice := String(options[0])
	var world := {}
	var player = _fighter()
	var res: Dictionary = NT.apply_choice(line, choice,
			{"world": world, "fighter": player, "player_faction": PLAYER_FACTION})
	_check(res.get("next") == choice, "avanza al nodo elegido (%s)" % res.get("next", "?"))
	_check(String(res.get("summary", "")).begins_with("efectos:"),
			"devuelve resumen de efectos (%s)" % res.get("summary", ""))
	_check(NT.effects_summary(res) == res.get("summary"), "effects_summary coincide")

	var again: Dictionary = NT.apply_choice(line, choice,
			{"world": {}, "fighter": _fighter(), "player_faction": PLAYER_FACTION})
	_check(again.get("next") == res.get("next"), "la eleccion es determinista")
	_check(again.get("summary") == res.get("summary"), "el resumen es determinista")

	var by_index: Dictionary = NT.apply_choice(line, 0,
			{"world": {}, "fighter": _fighter(), "player_faction": PLAYER_FACTION})
	_check(by_index.get("choice") == choice, "el indice 0 es la primera opcion")

	var unknown: Dictionary = NT.apply_choice(line, "999-no-existe.mod", _ctx({}))
	_check(not bool(unknown.get("ok", true))
			and unknown.get("note") == "opcion_desconocida",
			"opcion desconocida -> opcion_desconocida")
	var bad_line: Dictionary = NT.apply_choice("no-existe.mod", "", _ctx({}))
	_check(bad_line.get("note") == "linea_desconocida", "linea desconocida")

	# una eleccion cuyo destino no tiene salidas -> fin del hilo
	var end_case := _find_choice_to_end()
	if not end_case.is_empty():
		var fin: Dictionary = NT.apply_choice(String(end_case["line"]),
				String(end_case["choice"]), _ctx({}))
		_check(bool(fin.get("end", false)), "destino sin salidas -> end")
		_check(String(fin.get("summary", "")).find("fin") >= 0, "el resumen dice fin")
	else:
		_check(true, "no habia eleccion a un nodo final en el volcado")


# --- 10. barrido de acciones y ley -------------------------------------------
func _test_sweep() -> void:
	print("\n-- barrido de las 60 acciones y ley --")
	var allowed := ["desconocida", "sin_cuerpo", "sin_modelo", "sin_dinero",
			"sin_dinero_en_el_mundo", "sin_faccion_jugador", "destino_no_declarado",
			"descartada_por_el_constructor", "sin_importe", "sin_mundo", ""]
	var names: Array = []
	var bad := 0
	for value in DLG.enum_table("action"):
		var result: Dictionary = EF.apply(int(value))
		if not (result is Dictionary):
			bad += 1
			continue
		var reason := String(result.get("reason", ""))
		if reason != "" and not allowed.has(reason):
			bad += 1
			print("    motivo raro en %s: %s" % [result.get("name", value), reason])
		var name := String(result.get("name", ""))
		if name.length() > 48 or name.find(" ") >= 0:
			bad += 1
		names.append(name)
		if JSON.stringify(result).find("\"text\"") >= 0:
			bad += 1
	_check(bad == 0, "60 acciones: motivos conocidos, nombres cortos, sin text (%d)" % bad)
	_check(names.has("DA_TAKE_MONEY") and names.has("DA_END"),
			"el barrido ve los 60 nombres")

	# todos los refs reales del volcado: 45 give_item + 151 change_relations
	var give := 0
	var rel := 0
	var errors := 0
	for line in DLG.data().get("lines", []):
		if not (line is Dictionary):
			continue
		var refs: Dictionary = line.get("refs", {})
		for item_ref in refs.get("give_item", []):
			give += 1
			var result: Dictionary = EF.apply_node(String(line.get("id", "")),
					{"world": {}, "fighter": _fighter(),
					"player_faction": PLAYER_FACTION})
			if not (result is Dictionary):
				errors += 1
		for relation in refs.get("change_relations", []):
			rel += 1
	_check(give == 45, "45 refs give_item recorridos (%d)" % give)
	_check(rel == 151, "151 refs change_relations recorridos (%d)" % rel)
	_check(errors == 0, "ningun apply_node revienta")


# --- utilidades ---------------------------------------------------------------
func _pair(a: String, b: String) -> String:
	return a + "|" + b if a < b else b + "|" + a


func _change_direction(result: Dictionary) -> String:
	for change in result.get("changes", []):
		if change is Dictionary and String(change.get("type", "")) == "item":
			return String(change.get("direction", ""))
	return ""


## Busca una linea real con una salida cuyo destino no tenga salidas propias.
func _find_choice_to_end() -> Dictionary:
	for line_id in DLG.line_ids():
		var options: Array = DLG.choices(String(line_id))
		if options.is_empty():
			continue
		var target := String(options[0])
		if DLG.node(target).is_empty():
			continue
		if DLG.choices(target).is_empty():
			return {"line": String(line_id), "choice": target}
	return {}


func _check(cond: bool, label: String) -> void:
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1
