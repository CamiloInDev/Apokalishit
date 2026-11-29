extends SceneTree
## Test headless del esqueleto de dano M1 (game/scripts/damage.gd).
##
##   godot --headless --path game -s scripts/test_damage.gd
##
## Comprueba lo MEDIDO (constantes del GLOBAL CONSTANTS) y las INVARIANTES del
## modelo, no numeros de balance: la formula es una hipotesis (MODEL_STATUS).
## Cuando el carril F confirme la formula en Ghidra, estos checks deben seguir
## pasando aunque cambien los valores.

const DMG := preload("res://scripts/damage.gd")
const DATA := preload("res://scripts/combat_data.gd")

const TOL := 1e-4

var failures := 0
var consts: Dictionary
var weapons: Array
var armors: Array


func _initialize() -> void:
	print("== dano M1 (esqueleto) ==")
	consts = DMG.load_constants()
	weapons = DMG.load_weapons()
	armors = DMG.load_armors()
	if consts.is_empty() or weapons.is_empty() or armors.is_empty():
		_fail("no cargan constants.json / weapons.json / armors.json")
		quit(1)
		return
	await process_frame
	_test_constants()
	_test_skill()
	_test_weapons()
	_test_armor()
	_test_hit()
	_test_block()
	_test_catalog()
	if failures == 0:
		print("\n== DANO OK ==")
	else:
		print("\n== FALLOS DANO: %d ==" % failures)
	quit(0 if failures == 0 else 1)


func _test_constants() -> void:
	print("\n-- constantes medidas --")
	var d: Dictionary = consts["damage"]
	_check_eq(float(d.get("cut_damage_1", 0.0)), 20.0, "cut damage 1 = 20")
	_check_eq(float(d.get("cut_damage_99", 0.0)), 100.0, "cut damage 99 = 100")
	_check_eq(float(d.get("blunt_damage_1", 0.0)), 20.0, "blunt damage 1 = 20")
	_check_eq(float(d.get("blunt_damage_99", 0.0)), 100.0, "blunt damage 99 = 100")
	_check_eq(float(d.get("damage_multiplier", 0.0)), 0.75, "damage multiplier = 0.75")
	_check_eq(float(d.get("resistance_min", 0.0)), -0.5, "resistance min = -0.5")
	_check_eq(float(d.get("resistance_max", 0.0)), 0.5, "resistance max = 0.5")
	_check_eq(float(d.get("unarmed_multiplier", 0.0)), 1.5, "unarmed = 1.5")
	var b: Dictionary = consts["block"]
	_check_eq(float(b.get("base_block_chance", 0.0)), 70.0, "block base = 70")
	_check(String(consts["meta"].get("status", "")) == "medido",
			"las constantes se declaran medidas")


func _test_skill() -> void:
	print("\n-- curva de skill (hipotesis lineal) --")
	_check_eq(DMG.skill_factor(1.0), 0.0, "skill 1 -> 0")
	_check_eq(DMG.skill_factor(99.0), 1.0, "skill 99 -> 1")
	_check_eq(DMG.skill_factor(50.0), 0.5, "skill 50 -> 0.5")
	_check_eq(DMG.skill_factor(0.0), 0.0, "skill 0 se recorta a 0")
	_check_eq(DMG.skill_factor(150.0), 1.0, "skill 150 se recorta a 1")
	_check_eq(DMG.skill_damage("cut", 1.0, consts), 20.0, "dano corte skill 1 = 20")
	_check_eq(DMG.skill_damage("cut", 99.0, consts), 100.0, "dano corte skill 99 = 100")
	_check_eq(DMG.skill_damage("cut", 50.0, consts), 60.0, "dano corte skill 50 = 60")
	_check(DMG.skill_damage("blunt", 40.0, consts)
			> DMG.skill_damage("blunt", 20.0, consts), "mas skill = mas dano")


func _test_weapons() -> void:
	print("\n-- armas --")
	var katana := DMG.weapon_by_id(weapons, "katana")
	_check(not katana.is_empty(), "encuentra la katana por id")
	var d1 := DMG.weapon_damage(katana, 1.0, consts)
	var d99 := DMG.weapon_damage(katana, 99.0, consts)
	# katana: cut 1.0, blunt 0, pierce 0; 20 * 1.0 * 0.75 = 15
	_check_eq(float(d1["cut"]), 15.0, "katana skill 1: 20 * 1.0 * 0.75 = 15")
	_check_eq(float(d1["blunt"]), 0.0, "katana: sin contundente")
	_check_eq(float(d99["cut"]), 75.0, "katana skill 99: 100 * 0.75 = 75")
	_check(float(d99["cut"]) > float(d1["cut"]), "el dano crece con la skill")
	var unarmed := DMG.weapon_damage({}, 1.0, consts)
	_check_eq(float(unarmed["cut"]), 0.0, "sin arma: no hay corte")
	_check_eq(float(unarmed["blunt"]), 22.5, "sin arma: 20 * 0.75 * 1.5 = 22.5")
	_check(float(unarmed["pierce"]) == 0.0, "sin arma: no hay penetracion")


func _test_armor() -> void:
	print("\n-- armaduras --")
	var rags := DMG.armor_by_id(armors, "armoured_rags")
	_check(not rags.is_empty(), "encuentra armoured rags")
	# bonus medido 0 en las 94 + tabla (hipotesis 0.0): no protege en el modelo
	_check_eq(DMG.armor_resistance(rags, "chest", "cut", consts), 0.0,
			"cobertura sin bonus medido: resistencia 0 (tabla pendiente)")
	# el pecho esta cubierto (90) pero la cabeza no
	_check_eq(DMG.armor_resistance(rags, "head", "cut", consts), 0.0,
			"parte no cubierta: resistencia 0")
	# pierce_def_mult = 0.0 -> 1 - 0.0 = 1.0, recortado al maximo 0.5.
	# Se inyecta la armadura para no depender de un valor concreto del JSON
	# (el merge de mods puede cambiarlo).
	var pierce_armor := {"coverage_groups": {"chest": 100}, "pierce_def_mult": 0.0}
	_check_eq(DMG.armor_resistance(pierce_armor, "chest", "pierce", consts), 0.5,
			"penetracion con def_mult 0: recorta a 0.5")
	# armadura inyectada para probar el recorte arriba y abajo
	var hard := {"coverage_groups": {"chest": 100}, "cut_def_bonus": 5.0}
	var soft := {"coverage_groups": {"chest": 100}, "cut_def_bonus": -5.0}
	_check_eq(DMG.armor_resistance(hard, "chest", "cut", consts), 0.5,
			"bonus alto se recorta a +0.5")
	_check_eq(DMG.armor_resistance(soft, "chest", "cut", consts), -0.5,
			"bonus bajo se recorta a -0.5")


func _test_hit() -> void:
	print("\n-- golpe completo --")
	var katana := DMG.weapon_by_id(weapons, "katana")
	var r := DMG.hit(katana, {}, "chest", 1.0, consts)
	_check_eq(float(r["cut"]), 15.0, "sin armadura: corte 15")
	_check_eq(float(r["total"]), 15.0, "total = corte + contundente + penetracion")
	_check(String(r["model_status"]) == "hipotesis", "el modelo se declara hipotesis")
	_check(is_finite(float(r["total"])) and float(r["total"]) >= 0.0,
			"total finito y no negativo")
	var half := {"coverage_groups": {"chest": 100}, "cut_def_bonus": 0.5}
	var r2 := DMG.hit(katana, half, "chest", 1.0, consts)
	_check_eq(float(r2["cut"]), 7.5, "resistencia 0.5: el corte se reduce a la mitad")
	_check(float(r2["total"]) <= float(r["total"]), "la armadura no aumenta el dano")


func _test_block() -> void:
	print("\n-- bloqueo (hipotesis) --")
	_check_eq(DMG.block_chance(10.0, 10.0, consts), 70.0, "misma skill: 70")
	_check_eq(DMG.block_chance(10.0, 20.0, consts), 82.0, "+10 niveles de defensor: 82")
	_check_eq(DMG.block_chance(10.0, 0.0, consts), 55.0, "-10 niveles: 55")
	_check(DMG.block_chance(0.0, 999.0, consts) <= 100.0, "se recorta a 100")
	_check(DMG.block_chance(999.0, 0.0, consts) >= 0.0, "se recorta a 0")


func _test_catalog() -> void:
	print("\n-- catalogo contra tecnicas --")
	var techs := DATA.attacks(DATA.load_all())
	var used := {}
	for t in techs:
		for w in t.get("weapons", []):
			used[String(w)] = true
	var missing := []
	for w in weapons:
		if not bool(w.get("playable", false)):
			continue
		if not used.has(String(w.get("category", ""))):
			missing.append(String(w.get("category", "")))
	_check(missing.is_empty(), "toda categoria jugable tiene tecnicas: %s"
			% ("todas" if missing.is_empty() else ", ".join(missing)))
	_check(techs.size() == 34, "34 tecnicas de ataque (44 registros en total)")


func _check(cond: bool, label: String) -> void:
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func _check_eq(got: float, want: float, label: String) -> void:
	_check(absf(got - want) <= TOL, "%s (%.3f)" % [label, got])


func _fail(label: String) -> void:
	print("  [XX] " + label)
	failures += 1
