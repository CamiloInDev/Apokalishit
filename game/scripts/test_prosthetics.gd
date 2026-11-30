extends SceneTree
## Test headless de PROTESIS DE MIEMBRO (suite nueva, carril BP).
##
##   godot --headless --path game -s scripts/test_prosthetics.gd
##
## Cubre el catalogo (`data/prosthetics.json`), la instalacion sobre una parte
## AMPUTADA, los efectos en combate, la destruccion, la serializacion y el
## guardado. Lo MEDIDO y lo SUPUESTO esta separado en el codigo y en
## `docs/m1-protesis.md` §2:
##   - MEDIDO: las 4 partes amputables (`type_16`), el ancla de precio real
##     (`skeleton_repair_kit`, 500) y el rango de precios de `economy.json`.
##   - SUPUESTO: `hp_bonus`, `strength_factor`, `move_factor`, `skill_penalty`,
##     `weight_kg`, `requires_skill` y que una protesis destruida se PIERDA
##     (vuelve a estar amputada). El volcado no trae protesis.
##
## Invariantes que se prueban aqui:
##   1. catalogo: 12 entradas (4 partes x 3 tiers), ids unicos, precios y stats
##      monotonos y simetricos izquierda/derecha
##   2. instalar SOLO en una parte amputada, con la parte correcta y la
##      ingenieria suficiente; una parte sana o ya protetizada se rechaza
##   3. efectos: skill penalizada (fisicas), fuerza, velocidad y derribo
##   4. el dano va a la protesis; al llegar a su capacidad se pierde
##   5. `serialize_combat()` lleva `prosthetics` y la clave es OPCIONAL al cargar
##      (sin subir `COMBAT_STATE_VERSION`)
##   6. guardar/cargar con `GameState` conserva la protesis y su dano
##   7. instalar desde el inventario consume el item y NO ocupa slot de armadura
##   8. sin protesis NADA cambia (no se rompen las suites anteriores)

const F := preload("res://scripts/fighter.gd")
const PX := preload("res://scripts/prosthetics.gd")
const EQ := preload("res://scripts/equipment.gd")
const GS := preload("res://scripts/game_state.gd")
const DMG := preload("res://scripts/damage.gd")

const TOL := 1e-4
const SAVE := "user://test_prosthetics_save.json"
const SCRAP_ARM := "scrap_left_arm"
const SCRAP_R_ARM := "scrap_right_arm"
const SCRAP_LEG := "scrap_left_leg"
const SCRAP_R_LEG := "scrap_right_leg"
const INDUSTRIAL_ARM := "industrial_left_arm"
const INDUSTRIAL_R_ARM := "industrial_right_arm"
const MILITARY_ARM := "military_right_arm"
const MILITARY_LEG := "military_left_leg"

var failures := 0
var checks := 0
var skills: Array


func _initialize() -> void:
	print("== protesis de miembro (carril BP) ==")
	_cleanup()
	var doc = DMG.load_json("res://data/skills.json")
	skills = doc.get("skills", []) if doc is Dictionary else []
	await process_frame
	_test_catalog()
	_test_attach_rules()
	_test_effects()
	_test_damage_destruction()
	_test_detach()
	_test_serialization()
	_test_save_load()
	_test_inventory()
	_test_no_regression()
	_cleanup()
	if failures == 0:
		print("\n== PROTESIS OK (%d checks) ==" % checks)
	else:
		print("\n== FALLOS PROTESIS: %d de %d checks ==" % [failures, checks])
	quit(0 if failures == 0 else 1)


func _fighter(overrides := {}):
	var base := {"engineer": 10.0, "dexterity": 40.0, "strength": 40.0,
			"athletics": 40.0, "defence": 40.0, "katana": 50.0,
			"toughness2": 25.0, "medic": 10.0}
	if overrides is Dictionary:
		for key in overrides:
			base[key] = overrides[key]
	var f = F.new("T", "katana", "", base, F.PROVISIONAL_MAX_HP, 7)
	f.equip_default_set()
	return f


## Amputa la parte con un golpe por encima de su capacidad (usa las banderas
## reales de `take_hit`, no toca el diccionario a mano).
func _sever(f, part: String) -> void:
	var dmg := {"total": float(f.part_max[part]) + 1.0, "cut": 0.0}
	f.take_hit(dmg, part, 1.0)


func _total_damage(f) -> float:
	var total := 0.0
	for part in F.PARTS:
		total += float(f.part_damage[part])
	return total


func _cleanup() -> void:
	if FileAccess.file_exists(SAVE):
		DirAccess.remove_absolute(SAVE)


func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(text)
		file.close()


# --- 1. catalogo -------------------------------------------------------------

func _test_catalog() -> void:
	print("\n-- catalogo (prosthetics.json) --")
	var ids: Array = PX.entry_ids()
	_check(ids.size() == 12, "12 protesis (4 partes x 3 tiers): %d" % ids.size())
	_check(PX.parts() == F.PROSTHETIC_PARTS,
			"PX.parts == Fighter.PROSTHETIC_PARTS %s" % str(F.PROSTHETIC_PARTS))
	_check(PX.PARTS == F.PROSTHETIC_PARTS, "Prosthetics.PARTS == Fighter.PROSTHETIC_PARTS")
	_check(GS.PROSTHETIC_PARTS == F.PROSTHETIC_PARTS,
			"GameState.PROSTHETIC_PARTS == Fighter.PROSTHETIC_PARTS")
	_check(PX.tiers().size() == 3, "3 tiers (chatarra/industrial/militar)")
	var ranks: Array = []
	for t in PX.tiers():
		ranks.append(int(t.get("rank", 0)))
	ranks.sort()
	_check(ranks == [1, 2, 3], "los rangos de tier son 1..3 (%s)" % str(ranks))
	_check(PX.skill_id() == "engineer", "la skill de instalacion es engineer")

	var seen := {}
	var unique := true
	for id in ids:
		if seen.has(id):
			unique = false
		seen[id] = true
	_check(unique, "los ids son unicos")

	for part in F.PROSTHETIC_PARTS:
		var rows: Array = PX.for_part(part)
		_check(rows.size() == 3, "%s tiene sus 3 tiers (%d)" % [part, rows.size()])
		var last_bonus := -1.0
		var last_price := -1
		for i in rows.size():
			var rec: Dictionary = rows[i]
			var rid := String(rec.get("id", ""))
			_check(rid == "%s_%s" % [String(rec.get("tier", "")), part],
					"%s: id = tier_parte" % rid)
			_check(PX.part_of(rid) == part, "%s declara la parte %s" % [rid, part])
			_check(float(rec.get("hp_bonus", 0.0)) > last_bonus,
					"%s: hp_bonus sube con el tier (%.2f)" % [rid, rec.get("hp_bonus", 0.0)])
			_check(int(rec.get("price", 0)) > last_price,
					"%s: precio sube con el tier (%d)" % [rid, rec.get("price", 0)])
			last_bonus = float(rec.get("hp_bonus", 0.0))
			last_price = int(rec.get("price", 0))
			_check(PX.weight_of(rid) > 0.0, "%s: peso > 0" % rid)
			_check(String(rec.get("name", "")) != "", "%s: nombre no vacio" % rid)
	for part in F.PROSTHETIC_PARTS:
		var left: Array = PX.for_part(part)
		var right_part: String = String(part).replace("left", "right")
		var right: Array = PX.for_part(right_part)
		var mirror := true
		for i in mini(left.size(), right.size()):
			for key in ["hp_bonus", "strength_factor", "move_factor",
					"skill_penalty", "price", "weight_kg"]:
				if left[i].get(key) != right[i].get(key):
					mirror = false
		_check(mirror, "%s y %s son simetricas (mismos stats)" % [part, right_part])

	_check(PX.by_id("no_existe").is_empty(), "by_id desconocido -> {}")
	_check(not PX.has("no_existe"), "has(desconocido) -> false")
	_check(PX.capacity_multiplier(SCRAP_ARM) == 1.5,
			"chatarra: capacidad x1.5 (hp_bonus 0.5)")
	_check(PX.capacity_multiplier(MILITARY_LEG) == 2.6,
			"militar: capacidad x2.6 (hp_bonus 1.6)")
	_check(PX.strength_factor(SCRAP_ARM) == 0.85, "chatarra: fuerza x0.85")
	_check(PX.move_factor(MILITARY_LEG) == 1.1, "militar: velocidad x1.10")
	_check(absf(PX.skill_penalty(SCRAP_ARM) - 0.15) <= TOL,
			"chatarra: -15 % de skill (pedido del encargo)")
	_check(PX.requires_skill_level(SCRAP_ARM) == 0, "chatarra: ingenieria 0")
	_check(PX.requires_skill_level(INDUSTRIAL_ARM) == 25, "industrial: ingenieria 25")
	_check(PX.requires_skill_level(MILITARY_ARM) == 50, "militar: ingenieria 50")

	# el ancla de precio es un item REAL de economy.json
	var anchor := F.item_by_id("skeleton_repair_kit")
	_check(not anchor.is_empty(), "el ancla skeleton_repair_kit existe en economy.json")
	_check(int(anchor.get("base_value", 0)) == 500, "el ancla vale 500 cats")
	for id in ids:
		_check(PX.price_of(id) == 500 * int(PX.by_id(id).get("price_mult", 0)),
				"%s: precio = ancla x price_mult" % id)

	# la skill de ingenieria existe en skills.json
	var skill_found := false
	for s in skills:
		if s is Dictionary and String(s.get("id", "")) == PX.skill_id():
			skill_found = true
	_check(skill_found, "engineer existe en skills.json")


# --- 2. reglas de instalacion ------------------------------------------------

func _test_attach_rules() -> void:
	print("\n-- instalacion: solo en parte amputada, correcta y con ingenieria --")
	var f = _fighter()
	var healthy: Dictionary = f.attach_prosthetic("left_arm", SCRAP_ARM)
	_check(not bool(healthy.get("ok", true)), "parte SANA: no se instala")
	_check(String(healthy.get("error", "")).contains("sana"),
			"el error dice que la parte esta sana")
	_check(not f.has_prosthetic("left_arm"), "la parte sana queda intacta")

	var unknown: Dictionary = f.attach_prosthetic("left_arm", "no_existe")
	_check(not bool(unknown.get("ok", true)), "protesis desconocida -> false")
	var bad_part: Dictionary = f.attach_prosthetic("chest", SCRAP_ARM)
	_check(not bool(bad_part.get("ok", true)), "el pecho no admite protesis")

	_sever(f, "left_arm")
	_check(f.is_severed("left_arm"), "control: el brazo queda amputado")
	var before_max: float = f.part_max["left_arm"]
	var before_hp: float = f.hp
	var res: Dictionary = f.attach_prosthetic("left_arm", SCRAP_ARM)
	_check(bool(res.get("ok", false)), "en una parte amputada SI se instala (%s)"
			% str(res.get("error", "")))
	_check(f.prosthetic_of("left_arm") == SCRAP_ARM, "prosthetic_of devuelve el id")
	_check(f.has_prosthetic("left_arm"), "has_prosthetic() true")
	_check(absf(float(f.part_max["left_arm"]) - before_max * 1.5) <= TOL,
			"la capacidad sube x1.5 (%.2f -> %.2f)" % [before_max, f.part_max["left_arm"]])
	_check(absf(float(f.part_damage["left_arm"])) <= TOL,
			"el miembro nuevo llega sin dano")
	_check(absf(f.hp - minf(f.max_hp, before_hp + before_max + 1.0)) <= TOL,
			"la vida del muñon se recupera al instalar (%.1f)" % f.hp)
	_check(f.is_usable("left_arm"), "la parte con protesis es USABLE")
	_check(f.is_severed("left_arm"), "sigue marcada como amputada (anatomia)")
	_check(String(res.get("name", "")) != "", "el resultado trae nombre legible")

	var twice: Dictionary = f.attach_prosthetic("left_arm", SCRAP_ARM)
	_check(not bool(twice.get("ok", true)), "una segunda protesis en la misma parte -> false")
	_check(String(twice.get("error", "")).contains("ya lleva"), "el error avisa de la protesis previa")

	var g = _fighter()
	_sever(g, "left_arm")
	var wrong: Dictionary = g.attach_prosthetic("left_arm", SCRAP_R_ARM)
	_check(not bool(wrong.get("ok", true)), "la protesis derecha NO vale para el brazo izquierdo")
	_check(String(wrong.get("error", "")).contains("no para"),
			"el error dice para que parte es")

	var low = _fighter({"engineer": 5.0})
	_sever(low, "left_arm")
	var low_res: Dictionary = low.attach_prosthetic("left_arm", INDUSTRIAL_ARM)
	_check(not bool(low_res.get("ok", true)), "ingenieria 5 < 25: industrial rechazada")
	_check(String(low_res.get("error", "")).contains("ingenieria"),
			"el error dice que falta ingenieria (%s)" % str(low_res.get("error", "")))
	var scrap_ok: Dictionary = low.attach_prosthetic("left_arm", SCRAP_ARM)
	_check(bool(scrap_ok.get("ok", false)), "la chatarra (nivel 0) si entra con ingenieria 5")

	var mid = _fighter({"engineer": 30.0})
	_sever(mid, "right_arm")
	_check(bool(mid.attach_prosthetic("right_arm", INDUSTRIAL_R_ARM).get("ok", false)),
			"ingenieria 30: la industrial entra")
	_sever(mid, "left_leg")
	_check(not bool(mid.attach_prosthetic("left_leg", "military_left_leg").get("ok", true)),
			"ingenieria 30 < 50: la militar se rechaza")

	# no ocupa slot de armadura
	var h = _fighter()
	var slots_before: int = h.armor_by_slot.size()
	var set_before: String = h.armor_set_text()
	var slot_before: String = h.armor_slot_for("left_arm")
	_sever(h, "left_arm")
	h.attach_prosthetic("left_arm", SCRAP_ARM)
	_check(h.armor_by_slot.size() == slots_before,
			"la protesis NO ocupa slot de armadura (%d)" % h.armor_by_slot.size())
	_check(h.armor_set_text() == set_before, "el set de armadura no cambia")
	_check(h.armor_slot_for("left_arm") == slot_before,
			"la cobertura de armadura de la parte no cambia (%s)" % slot_before)


# --- 3. efectos --------------------------------------------------------------

func _test_effects() -> void:
	print("\n-- efectos: skill, fuerza, velocidad y derribo --")
	var clean = _fighter()
	var base_attack: float = clean.attack_skill_effective()
	var base_dex: float = clean.effective_skill("dexterity")
	var base_str: float = clean.strength_stat()

	var f = _fighter()
	_sever(f, "right_arm")
	f.attach_prosthetic("right_arm", SCRAP_R_ARM)
	_check(absf(f.attack_skill_effective() - base_attack * 0.85) <= TOL,
			"chatarra en el brazo que empuna: ataque x0.85 (%.2f -> %.2f)"
			% [base_attack, f.attack_skill_effective()])
	_check(absf(f.effective_skill("dexterity") - base_dex * 0.85) <= TOL,
			"destreza x0.85 (-15 %)")
	_check(absf(f.effective_skill("toughness2") - clean.effective_skill("toughness2")) <= TOL,
			"toughness NO se penaliza (no es skill fisica de miembro)")
	_check(absf(f.strength_stat() - base_str * 0.85) <= TOL,
			"fuerza x0.85 (una sola vez: strength_factor)")
	_check(absf(f.move_speed_factor() - clean.move_speed_factor()) <= TOL,
			"un brazo no cambia la velocidad")

	# dos protesis multiplican (SUPUESTO documentado)
	_sever(f, "left_arm")
	f.attach_prosthetic("left_arm", SCRAP_ARM)
	_check(absf(f.effective_skill("dexterity") - base_dex * 0.7225) <= TOL,
			"dos chatarras: destreza x0.85^2 = 0.7225 (%.3f)"
			% f.effective_skill("dexterity"))
	_check(absf(f.strength_stat() - base_str * 0.7225) <= TOL,
			"dos chatarras: fuerza x0.85^2")

	# militar: bonus y sin penalizacion
	var m = _fighter({"engineer": 60.0})
	_sever(m, "right_arm")
	m.attach_prosthetic("right_arm", MILITARY_ARM)
	_check(absf(m.strength_stat() - base_str * 1.15) <= TOL,
			"brazo militar: fuerza x1.15 (%.2f)" % m.strength_stat())
	_check(absf(m.effective_skill("dexterity") - base_dex) <= TOL,
			"brazo militar: sin penalizacion de destreza")
	_check(absf(m.attack_skill_effective() - base_attack) <= TOL,
			"brazo militar: ataque sin penalizacion")

	# piernas: el derribo se levanta y la protesis fija la velocidad
	var h = _fighter()
	_sever(h, "left_leg")
	_check(h.is_collapsed(), "control: sin protesis, una pierna amputada derriba")
	_check(absf(h.move_speed_factor()) <= TOL, "control: velocidad 0 (prono)")
	h.attach_prosthetic("left_leg", SCRAP_LEG)
	_check(not h.is_collapsed(), "con protesis en la pierna ya NO esta derribado")
	_check(absf(h.move_speed_factor() - 0.85) <= TOL,
			"pierna de chatarra: velocidad x0.85 (%.3f)" % h.move_speed_factor())
	_check(absf(h.effective_skill("athletics") - 36.0) <= TOL,
			"pierna de chatarra: athletics x0.90 (-10 %)")
	_sever(h, "right_leg")
	h.attach_prosthetic("right_leg", SCRAP_R_LEG)
	_check(absf(h.move_speed_factor() - 0.7225) <= TOL,
			"dos piernas de chatarra: velocidad x0.85^2")

	var mil = _fighter({"engineer": 60.0})
	_sever(mil, "left_leg")
	mil.attach_prosthetic("left_leg", MILITARY_LEG)
	_check(absf(mil.move_speed_factor() - 1.1) <= TOL,
			"pierna militar: velocidad x1.10 (%.2f)" % mil.move_speed_factor())

	# la parte con protesis vuelve a contar para empunar el arma
	var k = _fighter({"engineer": 30.0})
	_sever(k, "right_arm")
	_check(absf(k.attack_skill_effective()) <= TOL,
			"control: brazo que empuna amputado -> no ataca")
	k.attach_prosthetic("right_arm", INDUSTRIAL_R_ARM)
	_check(k.attack_skill_effective() > 0.0,
			"con protesis el brazo vuelve a atacar (%.2f)" % k.attack_skill_effective())


# --- 4. dano y destruccion ---------------------------------------------------

func _test_damage_destruction() -> void:
	print("\n-- dano a la protesis y perdida al destruirse (SUPUESTO documentado) --")
	var f = _fighter()
	_sever(f, "left_leg")
	f.attach_prosthetic("left_leg", SCRAP_LEG)
	var capacity: float = f.part_max["left_leg"]
	var hp_before: float = f.hp
	_check(absf(capacity - 28.125) <= TOL, "capacidad de la pierna con chatarra: 28.125")

	var first: Dictionary = f.take_hit({"total": 10.0, "cut": 0.0}, "left_leg", 1.2)
	_check(absf(float(first.get("applied", 0.0)) - 10.0) <= TOL,
			"el dano de la protesis se aplica a la vida")
	_check(absf(f.hp - (hp_before - 10.0)) <= TOL, "la vida total baja 10")
	_check(f.has_prosthetic("left_leg"), "con 10 de dano la protesis sigue")
	_check(f.is_usable("left_leg"), "y la parte sigue usable")
	_check(String(first.get("prosthetic_lost", "x")) == "",
			"prosthetic_lost vacio si aguanta")
	_check(absf(f.part_fraction("left_leg") - 10.0 / capacity) <= TOL,
			"la fraccion usa la capacidad con hp_bonus")

	var near: Dictionary = f.take_hit({"total": capacity - 10.0 - 0.1, "cut": 0.0},
			"left_leg", 1.2)
	_check(f.has_prosthetic("left_leg"), "a 0.1 de romperse aguanta")
	_check(f.is_usable("left_leg"), "y sigue usable")
	var last: Dictionary = f.take_hit({"total": 0.2, "cut": 0.0}, "left_leg", 1.2)
	_check(String(last.get("prosthetic_lost", "")) == SCRAP_LEG,
			"el golpe que pasa la capacidad DESTRUYE la protesis")
	_check(not f.has_prosthetic("left_leg"), "la protesis se pierde (se borra del estado)")
	_check(f.prosthetic_of("left_leg") == "", "prosthetic_of vuelve a vacio")
	_check(f.is_severed("left_leg"), "el miembro vuelve a estar amputado")
	_check(not f.is_usable("left_leg"), "y NO es usable")
	_check(f.is_collapsed(), "sin la pierna el personaje vuelve a estar derribado")
	_check(absf(float(f.part_max["left_leg"]) - 18.75) <= TOL,
			"la capacidad vuelve a la base (%.2f)" % f.part_max["left_leg"])
	_check(float(f.part_damage["left_leg"]) >= float(f.part_max["left_leg"]),
			"el dano queda por encima de la capacidad base")
	_check(f.wound_bleed_mult > 0.0, "la herida del munon abre sangrado")
	_check(absf(f.hp - (hp_before - capacity - 0.1)) <= TOL,
			"la vida refleja todo el dano recibido (%.1f)" % f.hp)
	_check(absf(f.hp - (f.max_hp - _total_damage(f))) <= TOL,
			"hp = max_hp - dano total (la suma manda; una parte puede desbordar)")

	# sin protesis, un golpe a la parte amputada no inventa perdida
	var g = _fighter()
	_sever(g, "left_arm")
	var no_pro: Dictionary = g.take_hit({"total": 5.0, "cut": 0.0}, "left_arm", 1.0)
	_check(String(no_pro.get("prosthetic_lost", "x")) == "",
			"sin protesis prosthetic_lost = '' (no hay nada que perder)")

	# la protesis del brazo protege el ataque hasta romperse
	var k = _fighter({"engineer": 30.0})
	_sever(k, "right_arm")
	k.attach_prosthetic("right_arm", INDUSTRIAL_R_ARM)
	var arm_capacity: float = k.part_max["right_arm"]
	k.take_hit({"total": arm_capacity * 0.5, "cut": 0.0}, "right_arm", 1.0)
	_check(k.attack_skill_effective() > 0.0, "brazo a media vida: sigue atacando")
	k.take_hit({"total": arm_capacity * 0.5 + 0.1, "cut": 0.0}, "right_arm", 1.0)
	_check(not k.has_prosthetic("right_arm"), "brazo roto: la protesis se pierde")
	_check(absf(k.attack_skill_effective()) <= TOL,
			"sin protesis el brazo que empuna deshabilita el ataque")


# --- 5. desmontar ------------------------------------------------------------

func _test_detach() -> void:
	print("\n-- desmontar la protesis --")
	var f = _fighter()
	_sever(f, "right_leg")
	var missing: Dictionary = f.detach_prosthetic("right_leg")
	_check(not bool(missing.get("ok", true)), "sin protesis, detach -> false")
	f.attach_prosthetic("right_leg", SCRAP_R_LEG)
	var hp_before: float = f.hp
	var res: Dictionary = f.detach_prosthetic("right_leg")
	_check(bool(res.get("ok", false)), "detach -> ok")
	_check(String(res.get("id", "")) == SCRAP_R_LEG, "detach devuelve el id retirado")
	_check(f.prosthetic_of("right_leg") == "", "la parte queda sin protesis")
	_check(f.is_severed("right_leg") and not f.is_usable("right_leg"),
			"la parte vuelve a ser un munon no usable")
	_check(f.hp < hp_before, "la vida baja al perder el miembro (%.1f -> %.1f)"
			% [hp_before, f.hp])
	_check(absf(float(f.part_max["right_leg"]) - 18.75) <= TOL,
			"la capacidad vuelve a la base")
	_check(not bool(f.detach_prosthetic("right_leg").get("ok", true)),
			"un segundo detach -> false")


# --- 6. serializacion --------------------------------------------------------

func _test_serialization() -> void:
	print("\n-- serialize_combat / load_combat --")
	var f = _fighter()
	_sever(f, "left_arm")
	f.attach_prosthetic("left_arm", SCRAP_ARM)
	f.take_hit({"total": 5.0, "cut": 0.0}, "left_arm", 1.0)
	var state: Dictionary = f.serialize_combat()
	_check(int(state.get("version", 0)) == F.COMBAT_STATE_VERSION,
			"la version del bloque combat NO sube (%d)" % F.COMBAT_STATE_VERSION)
	_check(state.has("prosthetics"), "serialize_combat trae la clave prosthetics")
	var saved: Dictionary = state.get("prosthetics", {})
	_check(saved.size() == 1, "viaja 1 protesis")
	_check(String(saved.get("left_arm", "")) == SCRAP_ARM, "viaja el id de la parte")
	var copy: Dictionary = f.serialize_combat()
	(copy["prosthetics"] as Dictionary)["left_arm"] = "military_left_arm"
	_check(f.prosthetic_of("left_arm") == SCRAP_ARM,
			"serialize_combat devuelve copia (mutarlo no toca al luchador)")

	var g = _fighter()
	_check(g.load_combat(state.duplicate(true)), "load_combat restaura la condicion")
	_check(g.prosthetic_of("left_arm") == SCRAP_ARM, "la protesis vuelve")
	_check(absf(float(g.part_damage["left_arm"]) - 5.0) <= TOL, "el dano vuelve (5)")
	_check(absf(float(g.part_max["left_arm"]) - 22.5) <= TOL,
			"la capacidad con protesis se rehace (22.5)")
	_check(absf(g.hp - f.hp) <= TOL, "la vida vuelve igual (%.1f)" % g.hp)
	_check(JSON.stringify(g.serialize_combat()) == JSON.stringify(f.serialize_combat()),
			"round-trip exacto (serialize_combat)")

	# clave ausente = guardado anterior al carril: se carga sin protesis
	var legacy: Dictionary = state.duplicate(true)
	legacy.erase("prosthetics")
	var h = _fighter()
	_check(h.load_combat(legacy), "sin la clave `prosthetics` TAMBIEN carga (tolerante)")
	_check(not h.has_prosthetic("left_arm"), "sin clave: sin protesis")
	var nulled: Dictionary = state.duplicate(true)
	nulled["prosthetics"] = null
	_check(h.load_combat(nulled), "prosthetics = null se trata como ausente")
	_check(h.load_combat(state.duplicate(true).merged({"prosthetics": {}}, true)),
			"prosthetics = {} es valido")

	# invalidos: NO se aplica nada
	var target = _fighter()
	target.take_hit({"total": 3.0, "cut": 0.0}, "chest", 1.0)
	var before := JSON.stringify(target.serialize_combat())
	var bad_cases: Array = []
	var case_a: Dictionary = state.duplicate(true)
	case_a["prosthetics"] = "x"
	bad_cases.append({"label": "prosthetics texto", "combat": case_a})
	var case_b: Dictionary = state.duplicate(true)
	(case_b["prosthetics"] as Dictionary)["chest"] = SCRAP_ARM
	bad_cases.append({"label": "parte que no admite protesis", "combat": case_b})
	var case_c: Dictionary = state.duplicate(true)
	(case_c["prosthetics"] as Dictionary)["left_arm"] = SCRAP_R_ARM
	bad_cases.append({"label": "protesis de la otra parte", "combat": case_c})
	var case_d: Dictionary = state.duplicate(true)
	(case_d["prosthetics"] as Dictionary)["left_arm"] = "no_existe"
	bad_cases.append({"label": "id desconocido", "combat": case_d})
	var case_e: Dictionary = state.duplicate(true)
	(case_e["part_severed"] as Dictionary)["left_arm"] = false
	bad_cases.append({"label": "protesis en parte sana", "combat": case_e})
	for entry in bad_cases:
		var ok: bool = target.load_combat(entry["combat"])
		_check(not ok, "%s -> load_combat false" % entry["label"])
		_check(JSON.stringify(target.serialize_combat()) == before,
				"%s NO toca al luchador" % entry["label"])


# --- 7. guardado/carga -------------------------------------------------------

func _test_save_load() -> void:
	print("\n-- guardado/carga (GameState) --")
	var f = _fighter()
	_sever(f, "left_leg")
	f.attach_prosthetic("left_leg", SCRAP_LEG)
	f.take_hit({"total": 7.0, "cut": 0.0}, "left_leg", 1.0)
	var res: Dictionary = GS.save(SAVE, f)
	_check(bool(res.get("ok", false)), "save() -> ok (%s)" % str(res.get("message", "")))

	var raw = JSON.parse_string(FileAccess.get_file_as_string(SAVE))
	var root: Dictionary = raw if raw is Dictionary else {}
	var combat: Dictionary = ((root.get("player", {}) as Dictionary).get("combat", {}))
	_check((combat.get("prosthetics", {}) as Dictionary).size() == 1,
			"el archivo guarda la protesis en player.combat.prosthetics")
	_check(String((combat.get("prosthetics", {}) as Dictionary).get("left_leg", "")) == SCRAP_LEG,
			"el archivo guarda el id de la pierna")

	var g = _fighter()
	var loaded: Dictionary = GS.load(SAVE, g)
	_check(bool(loaded.get("ok", false)), "load() -> ok")
	_check(bool(loaded.get("fighter_ok", false)), "load_state() -> true")
	_check(bool(loaded.get("combat_ok", false)), "load_combat() -> true")
	_check(g.prosthetic_of("left_leg") == SCRAP_LEG, "la protesis se restaura")
	_check(absf(float(g.part_damage["left_leg"]) - 7.0) <= TOL, "el dano se restaura (7)")
	_check(absf(float(g.part_max["left_leg"]) - 28.125) <= TOL,
			"la capacidad se restaura (28.125)")
	_check(JSON.stringify(g.serialize_combat()) == JSON.stringify(f.serialize_combat()),
			"condicion identica tras guardar/cargar")

	var meta: Dictionary = GS.metadata(SAVE)
	_check(int(meta.get("prosthetics", -1)) == 1, "metadata cuenta la protesis")
	_check(int(meta.get("parts_severed", 0)) >= 1, "metadata cuenta la parte amputada")

	# v1 (sin bloque combat) se migra a sano: sin protesis y con la vida llena
	var legacy := root.duplicate(true)
	legacy["version"] = 1
	(legacy["player"] as Dictionary).erase("combat")
	_write(SAVE, JSON.stringify(legacy))
	var h = _fighter()
	var migrated: Dictionary = GS.load(SAVE, h)
	_check(bool(migrated.get("ok", false)), "un v1 se sigue leyendo")
	_check(bool(migrated.get("migrated", false)), "el v1 se migra (migrated = true)")
	_check(not h.has_prosthetic("left_leg"), "el migrado no inventa protesis")
	_check(absf(h.hp - h.max_hp) <= TOL, "el migrado esta sano")


# --- 8. inventario -----------------------------------------------------------

func _test_inventory() -> void:
	print("\n-- instalar desde el inventario --")
	var f = _fighter()
	_check(F.is_known_item(SCRAP_ARM), "is_known_item reconoce la protesis")
	var picked: Dictionary = f.pick_up({"id": SCRAP_ARM})
	_check(bool(picked.get("ok", false)) and f.inventory_count(SCRAP_ARM) == 1,
			"pick_up acepta la protesis (count 1)")
	_check(absf(f.item_weight(SCRAP_ARM) - 2.5) <= TOL, "item_weight = 2.5 kg")
	_check(absf(f.inventory_weight() - 2.5) <= TOL, "el peso del inventario lo cuenta")

	# parte sana: el intento falla y NO consume el item
	var healthy: bool = f.equip_from_inventory(SCRAP_ARM)
	_check(not healthy, "parte sana: equip_from_inventory -> false")
	_check(f.inventory_count(SCRAP_ARM) == 1, "el item NO se consume si falla")

	_sever(f, "left_arm")
	var slots_before: int = f.armor_by_slot.size()
	var ok: bool = f.equip_from_inventory(SCRAP_ARM)
	_check(ok, "parte amputada: equip_from_inventory -> true")
	_check(f.inventory_count(SCRAP_ARM) == 0, "consume la unidad del inventario")
	_check(f.prosthetic_of("left_arm") == SCRAP_ARM, "la protesis ocupa la parte")
	_check(f.armor_by_slot.size() == slots_before,
			"NO ocupa slot de armadura (%d)" % f.armor_by_slot.size())

	# ya hay protesis: otra no entra ni se consume
	f.pick_up({"id": INDUSTRIAL_ARM})
	f.skills["engineer"] = 30.0
	_check(not f.equip_from_inventory(INDUSTRIAL_ARM),
			"con protesis ya puesta, otra -> false")
	_check(f.inventory_count(INDUSTRIAL_ARM) == 1, "y no se consume")

	# API explicita: parte + id; sin item en el inventario -> error claro
	var missing: Dictionary = f.install_prosthetic_from_inventory("right_leg", SCRAP_R_LEG)
	_check(not bool(missing.get("ok", true)), "install sin item -> false")
	_check(String(missing.get("error", "")).contains("inventario"),
			"el error dice que no esta en el inventario")
	f.pick_up({"id": SCRAP_R_LEG})
	_sever(f, "right_leg")
	var explicit: Dictionary = f.install_prosthetic_from_inventory("right_leg", SCRAP_R_LEG)
	_check(bool(explicit.get("ok", false)), "install explicito con item -> ok")
	_check(int(explicit.get("consumed", 0)) == 1, "informa del consumo")
	_check(int(explicit.get("inventory_left", -1)) == 0, "informa de lo que queda")
	_check(f.prosthetic_of("right_leg") == SCRAP_R_LEG, "la pierna queda protetizada")
	_check(f.inventory_text().contains(INDUSTRIAL_ARM) or
			f.inventory_count(INDUSTRIAL_ARM) == 1,
			"el inventario conserva lo que no se equipo")
	_check(f.pick_up({"id": "no_existe_protesis"}).has("rejected"),
			"un id basura sigue rechazandose")

	# atajo de Equipment: un solo punto de entrada para el carril de equipo
	var e = _fighter()
	_sever(e, "left_leg")
	e.pick_up({"id": SCRAP_LEG})
	var via_equipment: Dictionary = EQ.install_prosthetic(e, SCRAP_LEG)
	_check(bool(via_equipment.get("ok", false)),
			"Equipment.install_prosthetic instala desde el inventario")
	_check(e.prosthetic_of("left_leg") == SCRAP_LEG, "y ocupa la parte")
	_check(e.inventory_count(SCRAP_LEG) == 0, "y consume la unidad")
	_check(not bool(EQ.install_prosthetic(null, SCRAP_LEG).get("ok", true)),
			"sin luchador -> false, no revienta")
	_check(not bool(EQ.install_prosthetic(e, "katana").get("ok", true)),
			"un arma no es una protesis")


# --- 9. sin protesis nada cambia ---------------------------------------------

func _test_no_regression() -> void:
	print("\n-- sin protesis NADA cambia --")
	var f = _fighter()
	_check(f.prosthetics.is_empty(), "prosthetics arranca vacio")
	_check(f.prosthetic_ids().is_empty(), "prosthetic_ids() vacio")
	_check(f.prosthetic_text() == "-", "prosthetic_text() = '-'")
	_check((f.serialize_combat()["prosthetics"] as Dictionary).is_empty(),
			"serialize_combat lleva prosthetics vacio")
	_check(absf(f.effective_skill("dexterity") - 40.0) <= TOL,
			"effective_skill sin protesis = base (40)")
	_check(absf(f.strength_stat() - 40.0) <= TOL, "strength_stat sin protesis = 40")
	_check(absf(f.move_speed_factor() - 1.0) <= TOL, "move_speed_factor sin protesis = 1")
	_check(absf(f.attack_skill_effective() - 50.0) <= TOL,
			"attack_skill_effective sin protesis = katana 50")
	_check(not f.parts_text().contains("·pro"), "parts_text no marca protesis")
	_check(F.is_known_item("bread"), "los items de economy.json siguen valiendo")
	_check(F.is_known_item("katana"), "las armas siguen valiendo")
	_check(F.is_known_item("armoured_rags@70"), "las armaduras con calidad siguen valiendo")
	_check(not EQ.is_prosthetic("katana"), "is_prosthetic(katana) = false")
	_check(EQ.is_prosthetic(SCRAP_ARM), "is_prosthetic(chatarra) = true")
	_check(EQ.prosthetic_part(SCRAP_ARM) == "left_arm", "Equipment resuelve la parte")
	_check(EQ.prosthetic_display_name(SCRAP_ARM).contains("chatarra"),
			"Equipment da el nombre legible")

	# el arma y la armadura siguen equipandose igual
	var g = _fighter()
	_check(g.equip_from_inventory("nothing") == false, "equip_from_inventory(basura) = false")
	g.pick_up({"id": "wakizashi"})
	_check(g.equip_from_inventory("wakizashi"), "el arma del inventario se sigue equipando")
	_check(g.weapon_id == "wakizashi", "el arma cambio a wakizashi")
	_check(g.prosthetics.is_empty(), "equipar un arma no toca las protesis")


func _check(cond: bool, label: String) -> void:
	checks += 1
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1
