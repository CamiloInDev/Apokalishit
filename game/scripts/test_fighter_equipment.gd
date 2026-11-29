extends SceneTree
## Test headless del EQUIPO INSTANCIADO en el luchador (suite 24, carril AO).
##
##   godot --headless --path game -s scripts/test_fighter_equipment.gd
##
## `equipment.gd` ya sabia crear instancias (arma tipo x fabricante x modelo;
## armadura con calidad 0-100), pero `fighter.gd` seguia equipando los registros
## base. Aqui se comprueba el cableado:
##   - set con calidad (`{slot: {id, quality}}` y `[{id, quality}]`) pasa por
##     `Equipment.armor_instance` y `armor_for(part)` devuelve la pieza
##     instanciada: la resistencia cambia respecto del registro base
##   - calidad 0 / 50 / 100 y el recorte fuera de rango (0..100)
##   - un id pelado sigue el camino base (registro del catalogo, calidad 1.0)
##   - arma instanciada (`equip_weapon_instance`, `equip_weapon_grade`): corte,
##     peso y `strength_required` de la grada, consumidos por `Damage` tal cual
##   - `equip("katana@marca/modelo")` tambien resuelve la instancia
##   - ids desconocidos / parejas imposibles: `false`, sin romper el equipo
##   - los JSON del catalogo NO se mutan (ni el arma ni las piezas del set)
##   - HUD: `armor_set_text()` con `id@calidad` y `weapon_text()` con la grada
##   - la arena usa el equipo determinista de la demo (katana Ancient/Refitted
##     Blade, armadura a calidad 70) y el golpe sale con esa instancia
## Los numeros salen de `weapons.json` / `weapon_grades.json` /
## `armor_grades.json` y se pueden rehacer a mano:
##   katana base: corte 1.0, 2.0 kg, 4.0 de fuerza -> corte 30.0 a skill 50
##   katana Ancient/Refitted Blade: corte 0.9, 1.4 kg, 2.8 de fuerza -> 28.5
##   armoured_rags (plate medium, sin bonus): corte 0.090 a grado 0 y 0.765 a
##   grado 100 -> 27.30 / 7.05 de dano contra la katana base.

const F := preload("res://scripts/fighter.gd")
const DMG := preload("res://scripts/damage.gd")
const EQ := preload("res://scripts/equipment.gd")
const ARENA := preload("res://scenes/arena_model.tscn")
const ARENA_SCRIPT := preload("res://scripts/arena_model.gd")

const TOL := 1e-4
const INSTANCE_ID := "katana@ancient/refitted_blade"

var failures := 0
var consts: Dictionary
var weapons: Array
var armors: Array
var katana: Dictionary
var base_rags: Dictionary
## Copia textual de los JSON al arrancar: si el equipo los muta, cambia.
var weapons_snapshot := ""
var armors_snapshot := ""


func _initialize() -> void:
	print("== equipo instanciado en el luchador ==")
	consts = DMG.load_constants()
	weapons = DMG.load_weapons()
	armors = DMG.load_armors()
	if consts.is_empty() or weapons.is_empty() or armors.is_empty():
		_fail("no cargan constants.json / weapons.json / armors.json")
		quit(1)
		return
	katana = DMG.weapon_by_id(weapons, "katana")
	base_rags = DMG.armor_by_id(armors, "armoured_rags")
	if katana.is_empty() or base_rags.is_empty():
		_fail("faltan la katana o armoured_rags en el catalogo")
		quit(1)
		return
	weapons_snapshot = JSON.stringify(weapons)
	armors_snapshot = JSON.stringify(armors)
	await process_frame
	_test_set_quality()
	_test_quality_ladder()
	_test_array_form()
	_test_base_path()
	_test_weapon_instance()
	_test_weapon_grade()
	_test_instance_through_equip()
	_test_take_hit_instance()
	_test_unknown()
	_test_no_mutation()
	_test_hud()
	await _test_arena()
	if failures == 0:
		print("\n== EQUIPO LUCHADOR OK ==")
	else:
		print("\n== FALLOS EQUIPO LUCHADOR: %d ==" % failures)
	quit(0 if failures == 0 else 1)


func _fighter(seed := 7):
	var presets := F.load_presets()
	return F.new("T", "katana", "", F.preset_values("retired_soldier", presets),
			F.PROVISIONAL_MAX_HP, seed)


# --- set con calidad ---------------------------------------------------------

func _test_set_quality() -> void:
	print("\n-- set con calidad: la pieza se instancia --")
	var f = _fighter()
	f.equip_set({
		"head": {"id": "armoured_hood", "quality": 100},
		"body": {"id": "armoured_rags", "quality": 0},
	})
	_check(f.armor_by_slot.size() == 2, "equipa las 2 piezas del dict (%d)"
			% f.armor_by_slot.size())
	var hood: Dictionary = f.armor_by_slot["head"]
	var rags: Dictionary = f.armor_for("left_arm")   # arms 80: manda el cuerpo
	_check(hood.has("level") and int(hood["level"]) == 100,
			"armoured_hood@100 trae level 100")
	_check(String(hood.get("instance_id", "")) == "armoured_hood@100",
			"instance_id de la calidad 100")
	_check(String(rags.get("id", "")) == "armoured_rags",
			"la parte sigue resolviendo a armoured_rags")
	_check(String(rags.get("instance_id", "")) == "armoured_rags@0",
			"instance_id = armoured_rags@0")
	_check(absf(float(rags.get("quality", -1.0))) <= TOL, "quality = 0.0")
	_check(int(rags.get("level", -1)) == 0, "level = 0")
	_check(not is_same(rags, base_rags),
			"la pieza instanciada es una copia, no el registro del catalogo")
	_check(not base_rags.has("level"), "el registro base sigue sin level")

	# resistencia y dano: grado 0 protege mucho menos que el registro base
	# (base = quality 1.0 = grado 100).
	var r0 := DMG.armor_resistance(rags, "left_arm", "cut", consts)
	var r100 := DMG.armor_resistance(base_rags, "left_arm", "cut", consts)
	_check(r0 > 0.0 and r0 < r100, "grado 0 resiste menos que el base (%.3f < %.3f)"
			% [r0, r100])
	_check(absf(DMG.quality_t(rags, consts)) <= TOL, "quality_t = 0 en grado 0")
	_check(absf(DMG.quality_t(base_rags, consts) - 1.0) <= TOL,
			"quality_t = 1 en el registro base (calidad por defecto)")
	var hit0 := DMG.hit(katana, rags, "left_arm", 50.0, consts)
	var hit1 := DMG.hit(katana, base_rags, "left_arm", 50.0, consts)
	_check(hit0.total > hit1.total, "el golpe duele MAS con la pieza de grado 0 "
			+ "(%.2f > %.2f)" % [float(hit0.total), float(hit1.total)])
	_check(absf(float(hit1.total) - 7.05) <= 0.05,
			"grado 100: 7.05 de dano (%.2f)" % float(hit1.total))
	_check(absf(float(hit0.total) - 27.30) <= 0.05,
			"grado 0: 27.30 de dano (%.2f)" % float(hit0.total))
	# el stun tambien sale de la pieza de la parte (cut into stun de armoured_rags)
	_check(f.stun_for({"cut": 10.0, "total": 10.0}, "left_arm") > 0.0,
			"el stun usa la pieza instanciada de esa parte")


func _test_quality_ladder() -> void:
	print("\n-- calidad 0 / 50 / 100 y recorte 0..100 --")
	var f = _fighter()
	var r := {}
	for q in [0.0, 50.0, 100.0]:
		f.equip_set({"body": {"id": "armoured_rags", "quality": q}})
		var piece: Dictionary = f.armor_for("left_arm")
		_check(int(piece.get("level", -1)) == int(q), "calidad %d -> level %d"
				% [int(q), int(piece.get("level", -1))])
		r[q] = DMG.armor_resistance(piece, "left_arm", "cut", consts)
	_check(float(r[0.0]) < float(r[50.0]) and float(r[50.0]) < float(r[100.0]),
			"la resistencia sube con la calidad (%.3f < %.3f < %.3f)"
			% [float(r[0.0]), float(r[50.0]), float(r[100.0])])
	# fuera de rango: se recorta a 0..100 (Equipment.armor_instance)
	f.equip_set({"body": {"id": "armoured_rags", "quality": 150}})
	_check(int(f.armor_for("left_arm").get("level", -1)) == 100,
			"calidad 150 se recorta a 100")
	f.equip_set({"body": {"id": "armoured_rags", "quality": -20}})
	_check(int(f.armor_for("left_arm").get("level", -1)) == 0,
			"calidad -20 se recorta a 0")
	# id guardado de la instancia ("armoured_rags@50")
	f.equip_set({"body": "armoured_rags@50"})
	var piece: Dictionary = f.armor_for("left_arm")
	_check(int(piece.get("level", -1)) == 50,
			"el id guardado armoured_rags@50 se reconstruye (level 50)")


func _test_array_form() -> void:
	print("\n-- array de {id, quality} y mezcla con ids pelados --")
	var f = _fighter()
	f.equip_set([
		{"id": "armoured_hood", "quality": 25},
		"armoured_rags",
		{"id": "chain_shirt", "quality": 80},
	])
	_check(f.armor_by_slot.size() == 3, "3 piezas de 3 slots distintos")
	_check(int(f.armor_by_slot["head"].get("level", -1)) == 25,
			"la cabeza lleva la calidad 25")
	_check(not f.armor_by_slot["body"].has("level"),
			"armoured_rags pelada sigue siendo el registro base")
	_check(int(f.armor_by_slot["shirt"].get("level", -1)) == 80,
			"la camisa lleva la calidad 80")
	_check(String(f.armor_for("chest").get("id", "")) == "chain_shirt",
			"la camisa (slot 8) sigue ganando el pecho por cobertura")
	var shirt: Dictionary = f.armor_for("chest")
	_check(int(shirt.get("slot_raw", -1)) == DMG.SLOT_SHIRT,
			"la pieza instanciada conserva slot_raw 8")


func _test_base_path() -> void:
	print("\n-- camino base: ids pelados sin cambios --")
	var f = _fighter()
	f.equip_default_set()
	_check(f.armor_by_slot.size() == 5, "el set por defecto equipa 5 piezas")
	for slot in f.armor_by_slot:
		_check(not f.armor_by_slot[slot].has("level"),
				"la pieza '%s' pelada no trae level" % slot)
	_check(not f.armor_set_text().contains("@"),
			"sin calidad el resumen no inventa '@calidad'")
	_check(String(f.armor_for("head").get("id", "")) == "armoured_hood",
			"la resolucion por parte no cambia")
	_check(String(f.weapon_id) == "katana" and f.weapon.get("grade", {}).is_empty(),
			"el arma del catalogo no trae grade")
	_check(f.weapon_text() == "Katana", "el HUD del arma pelada es su nombre")


# --- arma instanciada --------------------------------------------------------

func _test_weapon_instance() -> void:
	print("\n-- arma instanciada (Ancient / Refitted Blade) --")
	var f = _fighter()
	_check(String(f.weapon_id) == "katana", "arranca con la katana del catalogo")
	_check(f.equip_weapon_instance(INSTANCE_ID), "equip_weapon_instance devuelve true")
	_check(String(f.weapon_id) == INSTANCE_ID,
			"weapon_id guarda el id de instancia (%s)" % f.weapon_id)
	_check(String(f.weapon.get("instance_id", "")) == INSTANCE_ID, "instance_id")
	_check(absf(float(f.weapon.damage.cut) - 0.9) <= TOL, "corte 1.0 x 0.9 = 0.9")
	_check(absf(float(f.weapon.weight_kg) - 1.4) <= TOL, "peso 2.0 x 0.7 = 1.4 kg")
	_check(absf(float(f.weapon.strength_required) - 2.8) <= TOL,
			"strength_required recalculado = 2 x 1.4 = 2.8")
	_check(absf(DMG.strength_required(f.weapon) - 2.8) <= TOL,
			"Damage.strength_required la lee tal cual")
	_check(absf(DMG.cut_damage(f.weapon, 50.0, consts) - 28.5) <= 0.05,
			"cut_damage = 28.5 a skill 50 (%.2f)" % DMG.cut_damage(f.weapon, 50.0, consts))
	var grade: Dictionary = f.weapon.get("grade", {})
	_check(String(grade.get("manufacturer_name", "")) == "Ancient", "grada: Ancient")
	_check(String(grade.get("model_name", "")) == "Refitted Blade",
			"grada: Refitted Blade")
	_check(int(grade.get("level", -1)) == 25, "grada: nivel 25")
	# el golpe completo usa la instancia y pega menos que la base
	var hit := DMG.hit(f.weapon, {}, "chest", 50.0, consts)
	var base_hit := DMG.hit(katana, {}, "chest", 50.0, consts)
	_check(float(hit.total) < float(base_hit.total),
			"el golpe de la instancia es menor que el base (%.2f < %.2f)"
			% [float(hit.total), float(base_hit.total)])
	_check(absf(float(base_hit.total) - 30.0) <= 0.05,
			"control: katana base = 30.0 a skill 50")


func _test_weapon_grade() -> void:
	print("\n-- equip_weapon_grade: Edgewalkers y multiplicadores 1.0 --")
	var f = _fighter()
	_check(f.equip_weapon_grade("katana", "edgewalkers", "edge_type_1"),
			"Edgewalkers / Edge Type 1 se equipa")
	_check(absf(float(f.weapon.damage.cut) - 1.1) <= TOL, "corte 1.0 x 1.1 = 1.1")
	_check(DMG.cut_damage(f.weapon, 50.0, consts)
			> DMG.cut_damage(katana, 50.0, consts),
			"y Damage.cut_damage lo nota (sube)")
	_check(f.equip_weapon_grade("katana", "unknown", "rusted_junk"),
			"Unknown / Rusted Junk se equipa")
	_check(String(f.weapon_id) == "katana@unknown/rusted_junk", "id de instancia")
	_check(absf(float(f.weapon.damage.cut) - 1.0) <= TOL, "corte x1.0 = 1.0")
	_check(absf(float(f.weapon.weight_kg) - 2.0) <= TOL, "peso x1.0 = 2.0")
	_check(absf(float(f.weapon.strength_required) - 4.0) <= TOL, "fuerza 4.0")
	var hit := DMG.hit(f.weapon, {}, "chest", 50.0, consts)
	var base_hit := DMG.hit(katana, {}, "chest", 50.0, consts)
	_check(absf(float(hit.total) - float(base_hit.total)) <= TOL,
			"con multiplicadores 1.0 la instancia pega EXACTAMENTE igual que la base")


func _test_instance_through_equip() -> void:
	print("\n-- equip() acepta el id de instancia --")
	_check(not F.is_instance_id("katana"), "'katana' no es un id de instancia")
	_check(F.is_instance_id(INSTANCE_ID), "el id con @ y / si lo es")
	_check(not F.is_instance_id("@x/y"), "sin tipo delante no lo es")
	var f = _fighter()
	f.equip(INSTANCE_ID, "")
	_check(String(f.weapon_id) == INSTANCE_ID, "equip() resolvio la instancia")
	_check(absf(float(f.weapon.damage.cut) - 0.9) <= TOL, "y trae su corte")
	_check(f.armor_by_slot.is_empty(), "equip(id, '') deja sin armadura")
	# equip con instancia + una pieza suelta sigue funcionando
	f.equip(INSTANCE_ID, "armoured_rags")
	_check(f.armor_by_slot.size() == 1, "equip(id, pieza) equipa la pieza")
	_check(String(f.armor.get("id", "")) == "armoured_rags", "`armor` es el cuerpo")


func _test_take_hit_instance() -> void:
	print("\n-- el golpe del luchador sale de la instancia --")
	var f = _fighter()
	f.equip_weapon_instance(INSTANCE_ID)
	f.equip_set([])   # sin armadura: el numero es solo el del arma
	var dmg := DMG.hit(f.weapon, f.armor_for("chest"), "chest",
			f.attack_skill_effective(), consts)
	var before: float = f.hp
	var res: Dictionary = f.take_hit(dmg, "chest",
			float(f.weapon.get("bleed_mult", 1.0)))
	_check(absf((before - f.hp) - float(dmg.total)) <= TOL,
			"la vida baja exactamente el Damage.hit de la instancia")
	_check(absf(float(res.get("applied", 0.0)) - float(dmg.total)) <= TOL,
			"applied coincide con el total")
	_check(float(dmg.total) < float(DMG.hit(katana, {}, "chest",
			f.attack_skill_effective(), consts).total),
			"y es menor que con la katana del catalogo")


# --- ids desconocidos --------------------------------------------------------

func _test_unknown() -> void:
	print("\n-- ids desconocidos / parejas imposibles --")
	var f = _fighter()
	f.equip_weapon_instance(INSTANCE_ID)
	var kept: Dictionary = f.weapon
	_check(not f.equip_weapon_instance("basura"), "id de instancia mal formado -> false")
	_check(is_same(f.weapon, kept), "el arma anterior sigue equipada")
	_check(not f.equip_weapon_instance("katana@nope/mk_i"),
			"fabricante desconocido -> false")
	_check(not f.equip_weapon_grade("katana", "unknown", "edge_type_1"),
			"pareja fabricante/modelo imposible -> false")
	_check(is_same(f.weapon, kept), "y no sustituye el arma buena")
	_check(not f.equip_weapon_grade("no_existe", "ancient", "refitted_blade"),
			"tipo de arma desconocido -> false")

	f.equip_set({"body": {"id": "no_existe", "quality": 50}})
	_check(f.armor_by_slot.is_empty(), "armadura desconocida -> no se equipa")
	_check(f.armor_set_text() == "sin armadura", "y el set queda vacio")
	f.equip_set({"body": {"id": "", "quality": 50}})
	_check(f.armor_by_slot.is_empty(), "id vacio se ignora")
	f.equip_set(["no_existe", "armoured_hood"])
	_check(f.armor_by_slot.size() == 1 and f.armor_by_slot.has("head"),
			"en un array, el id malo se salta y el bueno entra")


# --- los JSON no se mutan ----------------------------------------------------

func _test_no_mutation() -> void:
	print("\n-- el catalogo no se muta --")
	var f = _fighter()
	f.equip_set({"body": {"id": "armoured_rags", "quality": 0},
			"head": {"id": "armoured_hood", "quality": 100}})
	f.equip_weapon_instance(INSTANCE_ID)
	_check(not katana.has("grade"), "la katana base no gana grade")
	_check(not katana.has("instance_id"), "ni instance_id")
	_check(not base_rags.has("level"), "armoured_rags base no gana level")
	_check(not base_rags.has("quality"), "ni quality")
	_check(not is_same(f.armor_by_slot["body"], base_rags),
			"la pieza equipada no es el dict del catalogo")
	_check(JSON.stringify(DMG.load_weapons()) == weapons_snapshot,
			"weapons.json sigue igual tras equipar la instancia")
	_check(JSON.stringify(DMG.load_armors()) == armors_snapshot,
			"armors.json sigue igual tras equipar con calidad")
	# y el indice cacheado de Equipment tampoco cambia
	var cat: Dictionary = EQ.armor_by_id("armoured_rags")
	_check(not cat.has("level"), "Equipment.data()['armors'] sigue pelado")


# --- HUD ---------------------------------------------------------------------

func _test_hud() -> void:
	print("\n-- HUD: id@calidad y grada del arma --")
	var f = _fighter()
	f.equip_set({
		"head": {"id": "armoured_hood", "quality": 100},
		"shirt": {"id": "chain_shirt", "quality": 0},
	})
	var txt := f.armor_set_text()
	_check(txt.contains("armoured_hood@100"), "el set muestra armoured_hood@100 (%s)" % txt)
	_check(txt.contains("chain_shirt@0"), "y chain_shirt@0")
	_check(not txt.contains("armoured_rags"), "solo las piezas equipadas")
	_check(String(f.armor_id_for("chest")) == "chain_shirt@0",
			"la pieza del pecho en el HUD lleva su calidad")
	f.equip_weapon_instance(INSTANCE_ID)
	var wt := f.weapon_text()
	_check(wt.contains(INSTANCE_ID), "el arma muestra su id de instancia (%s)" % wt)
	_check(wt.contains("Ancient"), "y el fabricante")
	_check(wt.contains("Refitted Blade"), "y el modelo")
	_check(wt.contains("nivel 25"), "y el nivel")
	# sin equipo
	f.equip("", "")
	_check(f.armor_set_text() == "sin armadura", "sin piezas: 'sin armadura'")
	_check(f.weapon_text() == "sin arma", "sin arma: 'sin arma'")
	_check(String(f.armor_id_for("head")) == "-", "sin pieza: '-'")


# --- arena -------------------------------------------------------------------

func _test_arena() -> void:
	print("\n-- la arena equipa la instancia de la demo --")
	var arena = ARENA.instantiate()
	root.add_child(arena)
	await process_frame
	if arena.tl == null:
		_fail("la arena no arranco su tecnica")
		return
	_check(String(arena.f1.weapon_id) == INSTANCE_ID,
			"P1 lleva la katana Ancient/Refitted Blade (%s)" % arena.f1.weapon_id)
	_check(arena.f1.weapon.has("grade"), "el arma de P1 trae su grada")
	_check(absf(float(arena.f1.weapon.damage.cut) - 0.9) <= TOL,
			"corte de la grada de demo (0.9)")
	_check(arena.f1.armor_by_slot.size() == 5, "P1 lleva las 5 piezas")
	for slot in arena.f1.armor_by_slot:
		_check(int(arena.f1.armor_by_slot[slot].get("level", -1))
				== int(ARENA_SCRIPT.DEMO_ARMOR_QUALITY),
				"la pieza '%s' lleva calidad %d" % [slot, int(ARENA_SCRIPT.DEMO_ARMOR_QUALITY)])
	_check(arena.f1.armor_set_text().contains("@70"),
			"el resumen del set lleva '@70' (%s)" % arena.f1.armor_set_text())
	_check(arena.hud.text.contains("Refitted Blade"),
			"el HUD muestra la grada del arma")
	_check(arena.hud.text.contains("armoured_hood@70"),
			"y el set con calidad")
	for unit in arena.enemy_units:
		_check(String(unit.fighter.weapon_id) == INSTANCE_ID,
				"%s lleva la misma arma de demo" % unit.fighter.label)
		_check(int(unit.fighter.armor_for("head").get("level", -1)) == 70,
				"%s lleva la armadura a calidad 70" % unit.fighter.label)

	# el golpe real de la arena usa esa instancia
	arena.p2_block = false
	arena.f2.reset()
	arena.f1.reset()
	arena.f2.skills["defence"] = 1.0     # 0 % de bloqueo
	arena.hit_index = 0
	arena._new_attack()
	var hp_before: float = arena.f2.hp
	arena._on_impact(1)
	var applied: float = hp_before - arena.f2.hp
	var part := String(arena.f2.last_damage.get("part", "chest"))
	var expected := DMG.hit(arena.f1.weapon, arena.f2.armor_for(part), part,
			arena.f1.attack_skill_effective(), arena.consts)
	_check(absf(applied - float(expected.total)) <= TOL,
			"el impacto aplica el Damage.hit de la instancia (%.2f)" % applied)
	var base_expected := DMG.hit(katana, arena.f2.armor_for(part), part,
			arena.f1.attack_skill_effective(), arena.consts)
	_check(absf(applied - float(base_expected.total)) > 0.01,
			"y NO es el numero de la katana del catalogo (%.2f vs %.2f)"
			% [applied, float(base_expected.total)])


func _check(cond: bool, label: String) -> void:
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func _fail(label: String) -> void:
	print("  [XX] " + label)
	failures += 1
