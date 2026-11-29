extends SceneTree
## Test headless del luchador (game/scripts/fighter.gd) y del combate con
## consecuencias de la arena (M2).
##
##   godot --headless --path game -s scripts/test_fighter.gd
##
## Comprueba INVARIANTES, no numeros de balance (la vida y la reduccion por
## bloqueo son PROVISIONALES, ver docs/m2-combate.md):
##   - la vida baja exactamente lo que dice `Damage.hit()` si no hay bloqueo
##   - un bloqueo perfecto no baja la vida; el provisional la baja menos
##   - a 0 de vida el luchador esta KO y nunca baja de 0
##   - `reset()` devuelve la vida y limpia el ultimo golpe
##   - `block_roll` usa `Damage.block_chance` y se queda en 0..100
##   - las skills y el equipo salen del JSON medido, no de constantes locales

const F := preload("res://scripts/fighter.gd")
const DMG := preload("res://scripts/damage.gd")

const TOL := 1e-4

var failures := 0
var consts: Dictionary
var weapons: Array
var armors: Array
var presets: Array


func _initialize() -> void:
	print("== luchador (combate minimo) ==")
	consts = DMG.load_constants()
	weapons = DMG.load_weapons()
	armors = DMG.load_armors()
	presets = F.load_presets()
	if consts.is_empty() or weapons.is_empty() or armors.is_empty() or presets.is_empty():
		_fail("no cargan constants.json / weapons.json / armors.json / stat_presets.json")
		quit(1)
		return
	await process_frame
	_test_build()
	_test_damage_applied()
	_test_block_reduction()
	_test_ko_reset()
	_test_block_roll()
	if failures == 0:
		print("\n== LUCHADOR OK ==")
	else:
		print("\n== FALLOS LUCHADOR: %d ==" % failures)
	quit(0 if failures == 0 else 1)


## Luchador de prueba: preset medido, katana y armadura del JSON.
func _fighter(preset_id := "ninja_40", armour_id := "armoured_rags",
		seed := 1):
	var skills := F.preset_values(preset_id, presets)
	return F.new(preset_id, "katana", armour_id, skills, F.PROVISIONAL_MAX_HP, seed)


func _test_build() -> void:
	print("\n-- construccion (skills y equipo medidos) --")
	var values := F.preset_values("ninja_40", presets)
	_check_eq(float(values.get("katana", -1.0)), 50.0, "plantilla ninja_40: katana 50")
	_check_eq(float(values.get("defence", -1.0)), 10.0, "plantilla ninja_40: defence 10")

	var f = _fighter()
	_check(String(f.weapon_id) == "katana", "el arma se resuelve por id del JSON")
	_check(String(f.weapon.get("category", "")) == "katanas",
			"la katana es categoria katanas")
	_check(not f.armor.is_empty(), "la armadura se resuelve por id del JSON")
	_check_eq(f.attack_skill(), 50.0, "attack_skill usa la skill katana (50)")
	_check_eq(f.defence_skill(), 10.0, "defence_skill lee defence (10)")
	_check_eq(f.max_hp, F.PROVISIONAL_MAX_HP, "vida inicial = constante provisional")
	_check_eq(f.hp, f.max_hp, "empieza con la vida llena")
	_check(not f.is_ko(), "no empieza KO")

	# sin plantilla: skill de relleno provisional, pero sigue siendo jugable
	var plain = F.new("X", "katana", "")
	_check_eq(plain.attack_skill(), F.PROVISIONAL_SKILL,
			"sin plantilla usa la skill de relleno")
	_check(plain.armor.is_empty(), "sin id de armadura no hay armadura")
	# sin arma: puños
	var bare = F.new("X", "", "")
	_check(bare.weapon.is_empty(), "sin id de arma no hay arma")
	_check_eq(bare.attack_skill(), F.PROVISIONAL_SKILL,
			"sin arma se usa la skill unarmed (relleno aqui)")


func _test_damage_applied() -> void:
	print("\n-- dano aplicado (sin bloqueo) --")
	var f = _fighter()
	var katana := DMG.weapon_by_id(weapons, "katana")
	var dmg := DMG.hit(katana, f.armor_for("chest"), "chest", f.attack_skill(), consts)
	_check(float(dmg["total"]) > 0.0, "un golpe de katana hace dano (>0)")
	_check(String(dmg["model_status"]) == DMG.MODEL_STATUS,
			"el golpe usa el estado del modelo de dano")

	var before: float = f.hp
	var res: Dictionary = f.take_hit(dmg)
	_check_eq(float(res["applied"]), float(dmg["total"]),
			"lo aplicado coincide con Damage.hit().total")
	_check_eq(f.hp, before - float(dmg["total"]), "hp baja exactamente ese total")
	_check_eq(float(f.last_damage.get("total", -1.0)), float(dmg["total"]),
			"guarda el ultimo golpe aplicado")

	# un dict vacio no hace nada (no revienta ni cura)
	var hp_antes: float = f.hp
	f.take_hit({})
	_check_eq(f.hp, hp_antes, "un golpe vacio no cambia la vida")

	# el dano no puede dejar la vida negativa
	var g = _fighter()
	var lethal := DMG.hit(katana, {}, "chest", 99.0, consts)
	lethal["total"] = 1000.0
	var res2: Dictionary = g.take_hit(lethal)
	_check_eq(g.hp, 0.0, "la vida se recorta a 0, nunca negativa")
	_check_eq(float(res2["applied"]), F.PROVISIONAL_MAX_HP,
			"lo aplicado no supera la vida que habia")
	_check(g.is_ko(), "con 0 de vida esta KO")


func _test_block_reduction() -> void:
	print("\n-- dano con bloqueo (factor provisional) --")
	var f = _fighter()
	var katana := DMG.weapon_by_id(weapons, "katana")
	var dmg := DMG.hit(katana, f.armor_for("chest"), "chest", f.attack_skill(), consts)
	var total: float = float(dmg["total"])

	# bloqueo perfecto: no entra nada
	var perfect: Dictionary = F.scale_damage(dmg, 0.0)
	_check_eq(float(perfect["total"]), 0.0, "bloqueo perfecto: total 0")
	var hp0: float = f.hp
	f.take_hit(perfect)
	_check_eq(f.hp, hp0, "un bloqueo perfecto NO baja la vida")

	# bloqueo provisional: entra una fraccion, menos que sin bloquear
	var reduced: Dictionary = F.scale_damage(dmg, F.PROVISIONAL_BLOCK_DAMAGE_MULT)
	_check_eq(float(reduced["total"]), total * F.PROVISIONAL_BLOCK_DAMAGE_MULT,
			"el bloqueo escala el total por el factor provisional")
	_check(String(reduced["model_status"]) == DMG.MODEL_STATUS,
			"el golpe bloqueado conserva model_status")
	var hp1: float = f.hp
	var res: Dictionary = f.take_hit(reduced)
	_check(float(res["applied"]) > 0.0, "el bloqueo no anula el golpe del todo")
	_check(float(res["applied"]) < total, "el bloqueo aplica menos que sin bloquear")
	_check_eq(f.hp, hp1 - total * F.PROVISIONAL_BLOCK_DAMAGE_MULT,
			"hp baja la parte que atraviesa el bloqueo")

	# scale_damage no muta el golpe original
	_check_eq(float(dmg["total"]), total, "scale_damage no modifica el golpe original")


func _test_ko_reset() -> void:
	print("\n-- KO y reset --")
	var f = _fighter()
	var katana := DMG.weapon_by_id(weapons, "katana")
	var dmg := DMG.hit(katana, {}, "chest", 99.0, consts)
	# se pega solo a extremidades (sin bandera `death`): asi el KO llega por la
	# vida total a 0 y no por destruir una parte mortal
	var limbs := ["left_leg", "right_leg", "left_arm", "right_arm"]
	var i := 0
	while not f.is_ko():
		f.take_hit(dmg, limbs[i % limbs.size()])
		i += 1
	_check_eq(f.hp, 0.0, "tras varios golpes la vida total llega a 0")
	_check(f.is_ko(), "a 0 de vida el luchador esta KO")

	f.reset()
	_check_eq(f.hp, f.max_hp, "reset devuelve la vida al maximo")
	_check(not f.is_ko(), "tras reset ya no esta KO")
	_check(f.last_damage.is_empty(), "reset limpia el ultimo golpe")
	_check_eq(f.last_block_chance, 0.0, "reset limpia la ultima tirada de bloqueo")


func _test_block_roll() -> void:
	print("\n-- tirada de bloqueo (Damage.block_chance) --")
	# sin plantilla: defensor y atacante a 10 -> 70 % (constante medida)
	var plain = F.new("X", "katana", "", {}, F.PROVISIONAL_MAX_HP, 7)
	var chance: float = plain.block_chance(plain.attack_skill(), consts)
	_check_eq(chance, 70.0, "misma skill: 70 % (delega en Damage.block_chance)")

	# defensor 10 vs atacante 0 -> 82 ; defensor 10 vs atacante 20 -> 55
	var def10 = F.new("X", "katana", "", {"defence": 10.0}, 100.0, 7)
	_check_eq(def10.block_chance(0.0, consts), 82.0, "defensor +10 niveles: 82 %")
	_check_eq(def10.block_chance(20.0, consts), 55.0, "defensor -10 niveles: 55 %")

	# topes 0..100 en los extremos
	var weak = F.new("X", "katana", "", {"defence": 1.0}, 100.0, 3)
	var strong = F.new("X", "katana", "", {"defence": 99.0}, 100.0, 3)
	_check(weak.block_chance(999.0, consts) >= 0.0, "la probabilidad no baja de 0")
	_check(strong.block_chance(0.0, consts) <= 100.0, "la probabilidad no pasa de 100")

	# extremos deterministas: 0 % nunca bloquea, 100 % siempre
	var never := 0
	for i in 200:
		if weak.block_roll(999.0, consts):
			never += 1
	_check_eq(float(never), 0.0, "0 %: no bloquea ninguna de 200 tiradas")
	var always := 0
	for i in 200:
		if strong.block_roll(0.0, consts):
			always += 1
	_check_eq(float(always), 200.0, "100 %: bloquea las 200 tiradas")
	_check_eq(strong.last_block_chance, 100.0, "guarda la probabilidad usada")

	# frecuencia empirica con semilla fija: ~70 % (tolerancia 5 puntos)
	var roller = F.new("X", "katana", "", {"defence": 10.0}, 100.0, 2026)
	var n := 4000
	var blocked := 0
	for i in n:
		if roller.block_roll(10.0, consts):
			blocked += 1
	var rate := float(blocked) / float(n)
	print("  bloqueos=%d/%d  tasa=%.3f" % [blocked, n, rate])
	_check(absf(rate - 0.70) <= 0.05, "tasa empirica ~70 % (+/-0.05)")
	_check(roller.last_block_chance >= 0.0 and roller.last_block_chance <= 100.0,
			"la probabilidad usada esta en 0..100")

	# semilla fija = misma secuencia (la arena es reproducible)
	var a = F.new("X", "katana", "", {"defence": 10.0}, 100.0, 99)
	var b = F.new("X", "katana", "", {"defence": 10.0}, 100.0, 99)
	var same := true
	for i in 50:
		if a.block_roll(10.0, consts) != b.block_roll(10.0, consts):
			same = false
	_check(same, "misma semilla: misma secuencia de bloqueos")


func _check(cond: bool, label: String) -> void:
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func _check_eq(got: float, want: float, label: String) -> void:
	_check(absf(got - want) <= TOL, "%s (%.3f)" % [label, got])


func _fail(label: String) -> void:
	print("  [XX] " + label)
	failures += 1
