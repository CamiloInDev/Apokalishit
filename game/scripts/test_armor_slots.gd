extends SceneTree
## Test headless de la armadura POR PIEZAS (slots de `armors.json`).
##
##   godot --headless --path game -s scripts/test_armor_slots.gd
##
## Kenshi equipa por slots (`head`, `body`, `legs`, `feet`, `shirt`) y cada pieza
## cubre unas partes (`coverage_groups`). Aqui se comprueba:
##   - el set por defecto tiene una pieza real por slot y cubre las 7 partes
##   - cada parte resuelve a SU pieza (mayor cobertura; empate -> body primero)
##   - una parte sin cobertura no tiene resistencia ni `cut into stun`
##   - la resistencia y el stun son los de la pieza de esa parte
##   - el slot 8 (`shirt`) aplica su correctivo medido 0.8 / 0.8 / 0.5
##   - `reset()` no toca el equipo y la arena muestra el set y la pieza

const F := preload("res://scripts/fighter.gd")
const DMG := preload("res://scripts/damage.gd")
const DATA := preload("res://scripts/combat_data.gd")
const ARENA := preload("res://scenes/arena_model.tscn")

const TOL := 1e-4
const STEP := 1.0 / 240.0


class FixedSelector:
	var tech: Dictionary

	func _init(t: Dictionary) -> void:
		tech = t

	func pick(_weapon: String, _distance: float, _skill: float) -> Dictionary:
		return tech


var failures := 0
var consts: Dictionary
var weapons: Array
var armors: Array
var techs: Array


func _initialize() -> void:
	print("== armadura por piezas ==")
	consts = DMG.load_constants()
	weapons = DMG.load_weapons()
	armors = DMG.load_armors()
	techs = DATA.load_all()
	if consts.is_empty() or weapons.is_empty() or armors.is_empty():
		_fail("no cargan constants.json / weapons.json / armors.json")
		quit(1)
		return
	await process_frame
	_test_default_set()
	_test_resolution()
	_test_tie_break()
	_test_uncovered()
	_test_resistance_per_piece()
	_test_slot8()
	_test_stun_per_piece()
	_test_equip_variants()
	_test_reset_keeps_set()
	await _test_arena()
	if failures == 0:
		print("\n== ARMADURA OK ==")
	else:
		print("\n== FALLOS ARMADURA: %d ==" % failures)
	quit(0 if failures == 0 else 1)


func _fighter(preset := "retired_soldier", max_hp := F.PROVISIONAL_MAX_HP, seed := 7):
	var presets := F.load_presets()
	var f = F.new(preset, "katana", "", F.preset_values(preset, presets), max_hp, seed)
	f.equip_default_set()
	return f


func _test_default_set() -> void:
	print("\n-- set por defecto --")
	_check(F.DEFAULT_ARMOR_SET.size() == 5, "el set por defecto tiene 5 piezas")
	var f = _fighter()
	_check(f.armor_by_slot.size() == 5, "las 5 piezas estan equipadas (%d)"
			% f.armor_by_slot.size())
	var slots := []
	for slot in f.armor_by_slot:
		slots.append(String(slot))
		_check(String(f.armor_by_slot[slot].get("slot", "")) == String(slot),
				"la pieza del slot '%s' declara ese slot" % slot)
	for slot in F.ARMOR_SLOTS:
		_check(slots.has(slot), "el slot '%s' esta cubierto por una pieza" % slot)
	_check(String(f.armor_by_slot["head"].get("id", "")) == "armoured_hood",
			"cabeza: armoured_hood")
	_check(String(f.armor_by_slot["body"].get("id", "")) == "armoured_rags",
			"cuerpo: armoured_rags")
	_check(String(f.armor_by_slot["legs"].get("id", "")) == "drifter_s_leather_pants",
			"piernas: drifter_s_leather_pants")
	_check(String(f.armor_by_slot["feet"].get("id", "")) == "drifter_s_boots",
			"pies: drifter_s_boots")
	_check(String(f.armor_by_slot["shirt"].get("id", "")) == "chain_shirt",
			"camisa: chain_shirt")
	_check(f.armor_set_text().contains("armoured_hood")
			and f.armor_set_text().contains("chain_shirt"),
			"el resumen del set lista las piezas")
	# cada pieza del set es real en armors.json
	for id in F.DEFAULT_ARMOR_SET:
		var found := false
		for a in armors:
			if String(a.get("id", "")) == String(id):
				found = true
		_check(found, "'%s' existe en armors.json" % id)


func _test_resolution() -> void:
	print("\n-- cada parte usa su pieza (mayor cobertura) --")
	var f = _fighter()
	var expected := {
		"head": "armoured_hood",        # head 90
		"chest": "chain_shirt",         # chest 100 (la camisa gana al cuerpo 90)
		"stomach": "chain_shirt",       # stomach 100 (el cuerpo solo 20)
		"left_arm": "armoured_rags",    # arms 80 (la camisa 25)
		"right_arm": "armoured_rags",
		"left_leg": "drifter_s_leather_pants",   # legs 90 (las botas 40)
		"right_leg": "drifter_s_leather_pants",
	}
	for part in F.PARTS:
		var piece := f.armor_for(part)
		_check(not piece.is_empty(), "la parte '%s' tiene pieza" % part)
		_check(String(piece.get("id", "")) == String(expected[part]),
				"'%s' -> %s (esperado %s)" % [part, piece.get("id", "?"), expected[part]])
		_check(String(f.armor_id_for(part)) == String(expected[part]),
				"armor_id_for('%s') coincide" % part)
	# las 7 partes usan 4 de las 5 piezas (las botas quedan por debajo del pantalon)
	var used := {}
	for part in F.PARTS:
		used[String(f.armor_for(part).get("id", ""))] = true
	_check(used.size() == 4, "las 7 partes usan 4 piezas distintas (%d)" % used.size())
	_check(not used.has("drifter_s_boots"),
			"las botas (legs 40) pierden contra el pantalon (legs 90): no hay capas")


func _test_tie_break() -> void:
	print("\n-- desempate de cobertura --")
	var f = _fighter()
	# crab_armour (body, chest 100) y blackened_chain_shirt (shirt, chest 100):
	# empate -> gana `body` por ARMOR_PRIORITY
	f.equip_set(["crab_armour", "blackened_chain_shirt"])
	_check(String(f.armor_for("chest").get("id", "")) == "crab_armour",
			"empate a 100 en el pecho: gana el cuerpo")
	f.equip_set(["blackened_chain_shirt", "crab_armour"])
	_check(String(f.armor_for("chest").get("id", "")) == "crab_armour",
			"el orden del array no cambia el desempate")
	# con el cuerpo a 90 y la camisa a 100 no hay empate: gana la camisa
	f.equip_set(["armoured_rags", "chain_shirt"])
	_check(String(f.armor_for("chest").get("id", "")) == "chain_shirt",
			"100 > 90: gana la camisa")


func _test_uncovered() -> void:
	print("\n-- parte sin cobertura --")
	var f = _fighter()
	f.equip_set(["drifter_s_boots"])   # solo legs 40
	_check(f.armor_for("left_leg").get("id", "") == "drifter_s_boots",
			"la pierna la cubren las botas")
	_check(f.armor_for("head").is_empty(), "la cabeza no tiene pieza")
	_check(String(f.armor_id_for("head")) == "-", "armor_id_for dice '-' si no hay pieza")
	var katana := DMG.weapon_by_id(weapons, "katana")
	var with_armor := DMG.hit(katana, f.armor_for("left_leg"), "left_leg", 50.0, consts)
	var without := DMG.hit(katana, f.armor_for("head"), "head", 50.0, consts)
	_check(float(without.total) > float(with_armor.total),
			"sin cobertura llega mas dano (%.1f > %.1f)" % [
				float(without.total), float(with_armor.total)])
	_check(absf(float(without.resistance.cut)) <= TOL,
			"sin pieza: resistencia de corte 0")
	_check(absf(float(without.stun)) <= TOL, "sin pieza: cut into stun 0 (no hay stun)")
	var d := {"cut": 10.0, "total": 10.0}
	_check(absf(f.stun_for(d, "head")) <= TOL,
			"sin pieza no se acumula aturdimiento (la via es la armadura)")


func _test_resistance_per_piece() -> void:
	print("\n-- resistencia distinta por pieza --")
	var f = _fighter()
	var res := {}
	for part in ["head", "chest", "right_arm", "left_leg"]:
		var piece := f.armor_for(part)
		var r := DMG.armor_resistance(piece, part, "cut", consts)
		res[part] = r
		_check(r > 0.0 and r <= 0.9, "'%s' (%s): corte %.2f en 0..0.9" % [
				part, piece.get("id", "?"), r])
	var values := [res["head"], res["chest"], res["right_arm"], res["left_leg"]]
	var distinct := {}
	for v in values:
		distinct[snappedf(float(v), 0.0001)] = true
	_check(distinct.size() >= 3, "al menos 3 resistencias distintas entre piezas (%d)"
			% distinct.size())
	# el pecho (camisa, slot 8) resiste menos que las piernas (pantalon de cuero)
	_check(float(res["chest"]) != float(res["left_leg"]),
			"la camisa y el pantalon no resisten igual")


func _test_slot8() -> void:
	print("\n-- correctivo del slot 8 (shirt) --")
	var f = _fighter()
	var shirt := f.armor_for("chest")
	_check(int(shirt.get("slot_raw", -1)) == DMG.SLOT_SHIRT,
			"la pieza del pecho es del slot 8 (shirt)")
	var with_slot := DMG.armor_resistance(shirt, "chest", "cut", consts)
	var plain: Dictionary = shirt.duplicate(true)
	plain["slot_raw"] = -1
	var without := DMG.armor_resistance(plain, "chest", "cut", consts)
	_check(without > 0.0, "control: la misma pieza sin slot 8 resiste (>0)")
	_check(absf(with_slot - without * DMG.slot_factor("cut", DMG.SLOT_SHIRT, consts)) <= TOL,
			"el slot 8 multiplica el corte por 0.8 (%.3f)" % with_slot)
	_check(absf(DMG.slot_factor("cut", 5, consts) - 1.0) <= TOL,
			"un slot normal no cambia la resistencia")


func _test_stun_per_piece() -> void:
	print("\n-- el stun sale del cut_into_stun de la pieza --")
	var f = _fighter()
	var d := {"cut": 10.0, "total": 10.0}   # sin "stun": se usa el de la pieza
	for part in ["head", "chest", "left_leg", "right_arm"]:
		var piece := f.armor_for(part)
		var cis := DMG.cut_into_stun(piece, part)
		var expected := 10.0 * cis * f.part_coef(part, "ko_mult") * f.ko_skill_factor()
		_check(cis > 0.0, "'%s' tiene cut into stun (%.2f)" % [part, cis])
		_check(absf(f.stun_for(d, part) - expected) <= TOL,
				"'%s': stun %.3f = cut x %.2f (pieza %s) x KO mult" % [
					part, expected, cis, piece.get("id", "?")])
	# la cabeza amortigua el corte pero su KO mult 2.0 compensa en parte
	_check(f.stun_for(d, "head") != f.stun_for(d, "chest"),
			"el stun no es igual en todas las zonas")


func _test_equip_variants() -> void:
	print("\n-- equipar: array, dict y una sola pieza --")
	var f = _fighter()
	f.equip_set({"head": "crab_helmet", "body": "crab_armour"})
	_check(f.armor_by_slot.size() == 2, "equip_set con Dictionary equipa 2 piezas")
	_check(String(f.armor_for("head").get("id", "")) == "crab_helmet",
			"el dict manda en la cabeza")
	f.equip_set(["armoured_hood", "flared_helmet"])
	_check(f.armor_by_slot.size() == 1, "una pieza por slot (la ultima gana)")
	_check(String(f.armor_for("head").get("id", "")) == "flared_helmet",
			"la segunda cabeza sustituye a la primera")
	f.equip_set([])
	_check(f.armor_by_slot.is_empty(), "equip_set([]) deja sin armadura")
	_check(f.armor_for("chest").is_empty(), "sin set no hay pieza para el pecho")
	_check(f.armor_set_text() == "sin armadura", "el resumen dice 'sin armadura'")
	# compatibilidad: `equip` con un id equipa esa pieza sola en su slot
	f.equip("katana", "armoured_rags")
	_check(f.armor_by_slot.size() == 1, "equip(id) equipa una sola pieza")
	_check(String(f.armor.get("id", "")) == "armoured_rags",
			"`armor` sigue apuntando a la pieza del cuerpo")


func _test_reset_keeps_set() -> void:
	print("\n-- reset no borra el equipo --")
	var f = _fighter()
	var before := f.armor_set_text()
	var katana := DMG.weapon_by_id(weapons, "katana")
	f.take_hit(DMG.hit(katana, f.armor_for("chest"), "chest", 50.0, consts), "chest")
	f.take_hit(DMG.hit(katana, f.armor_for("head"), "head", 50.0, consts), "head")
	_check(f.hp < f.max_hp, "estado sucio antes del reset")
	f.reset()
	_check(f.armor_by_slot.size() == 5, "reset mantiene las 5 piezas")
	_check(f.armor_set_text() == before, "reset mantiene el mismo set")
	_check(String(f.armor_for("head").get("id", "")) == "armoured_hood",
			"reset mantiene la resolucion por parte")


func _test_arena() -> void:
	print("\n-- la arena lleva el set y muestra la pieza --")
	var arena = ARENA.instantiate()
	root.add_child(arena)
	await process_frame
	if arena.tl == null:
		_fail("la arena no arranco su tecnica")
		return
	var tech := DATA.by_id(techs, "Cut left")
	arena.selector = FixedSelector.new(tech)
	arena.p2_block = false
	arena.f2.reset()
	arena.f1.reset()
	arena.f2.skills["defence"] = 1.0     # 0 % de bloqueo
	arena.hit_index = 0
	_check(arena.f2.armor_by_slot.size() == 5, "P2 lleva el set por defecto")
	_check(arena.f1.armor_by_slot.size() == 5, "P1 lleva el set por defecto")
	_check(arena.hud.text.contains("P2 arm:"), "el HUD muestra el set de P2")
	arena._new_attack()
	var hp_before: float = arena.f2.hp
	# se llama al handler del impacto (la senal real; con `advance` el status se
	# pisaria con "done" porque en `Cut left` impact_s == playback_s)
	arena._on_impact(1)
	_check(arena.status.contains("chain_shirt"),
			"el HUD nombra la pieza del pecho (%s)" % arena.status)
	var katana: Dictionary = arena.f1.weapon   # P1 lleva una INSTANCIA (grada de demo)
	var expected := DMG.hit(katana, arena.f2.armor_for("chest"), "chest",
			arena.f1.attack_skill_effective(), arena.consts)
	_check(absf((hp_before - arena.f2.hp) - float(expected.total)) <= TOL,
			"el impacto usa la pieza del pecho (%.1f)" % float(expected.total))
	# la cabeza tiene otra pieza y otro dano
	var head_expected := DMG.hit(katana, arena.f2.armor_for("head"), "head",
			arena.f1.attack_skill_effective(), arena.consts)
	_check(float(head_expected.total) != float(expected.total),
			"la cabeza (armoured_hood) no recibe el mismo dano que el pecho")


func _check(cond: bool, label: String) -> void:
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func _fail(label: String) -> void:
	print("  [XX] " + label)
	failures += 1
