extends SceneTree
## Test headless del modelo de dano M1 v2 (game/scripts/damage.gd).
##
##   godot --headless --path game -s scripts/test_damage.gd
##
## Comprueba la ESTRUCTURA confirmada en Ghidra (docs/m1-formula-ghidra.md):
## constantes efectivas (0.75 aplicado al cargar), curva de corte por skill,
## contundente por fuerza, perforante multiplicativo, reparto sin arma, topes
## de armadura 0..0.9 / 0..0.8, stun por `cut_into_stun` y estado del modelo.
## Los valores son calculables a mano; los casos se eligen para que cualquiera
## pueda rehacer la cuenta. Si cambian las entradas de MODEL_INPUTS, los
## invariantes siguen valiendo y solo se mueven los numeros.

const DMG := preload("res://scripts/damage.gd")
const DATA := preload("res://scripts/combat_data.gd")

const TOL := 1e-4

var failures := 0
var consts: Dictionary
var weapons: Array
var armors: Array


func _initialize() -> void:
	print("== dano M1 v2 (estructura confirmada) ==")
	consts = DMG.load_constants()
	weapons = DMG.load_weapons()
	armors = DMG.load_armors()
	if consts.is_empty() or weapons.is_empty() or armors.is_empty():
		_fail("no cargan constants.json / weapons.json / armors.json")
		quit(1)
		return
	await process_frame
	_test_constants()
	_test_model_status()
	_test_cut()
	_test_blunt()
	_test_pierce()
	_test_unarmed()
	_test_armor_caps()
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
	print("\n-- constantes: crudas (_fcs) y efectivas en memoria --")
	var d: Dictionary = consts["damage"]
	_check_eq(float(d.get("cut_damage_1_fcs", 0.0)), 20.0, "cut damage 1 crudo = 20")
	_check_eq(float(d.get("cut_damage_99_fcs", 0.0)), 100.0, "cut damage 99 crudo = 100")
	_check_eq(float(d.get("blunt_damage_1_fcs", 0.0)), 20.0, "blunt damage 1 crudo = 20")
	_check_eq(float(d.get("blunt_damage_99_fcs", 0.0)), 100.0, "blunt damage 99 crudo = 100")
	_check_eq(float(d.get("damage_multiplier", 0.0)), 0.75, "damage multiplier = 0.75")
	_check_eq(float(d.get("cut_damage_1", 0.0)), 15.0, "cut 1 efectivo = 20 x 0.75 = 15")
	_check_eq(float(d.get("cut_damage_99", 0.0)), 75.0, "cut 99 efectivo = 100 x 0.75 = 75")
	_check_eq(float(d.get("blunt_damage_1", 0.0)), 15.0, "blunt 1 efectivo = 15")
	_check_eq(float(d.get("blunt_damage_99", 0.0)), 75.0, "blunt 99 efectivo = 75")
	_check_eq(float(d.get("pierce_multiplier_fcs", 0.0)), 1.0, "pierce global crudo = 1.0")
	_check_eq(float(d.get("pierce_multiplier", 0.0)), 0.75, "pierce global efectivo = 0.75")
	_check_eq(float(d.get("armour_cap_cut", 0.0)), 0.9, "tope de armadura (corte) = 0.9")
	_check_eq(float(d.get("armour_cap_blunt_pierce", 0.0)), 0.8,
			"tope de armadura (contundente/perforante) = 0.8")
	# siguen exportados, pero son dureza/toughness del personaje, no armadura
	_check_eq(float(d.get("resistance_min", 0.0)), -0.5, "resistance min = -0.5 (toughness)")
	_check_eq(float(d.get("resistance_max", 0.0)), 0.5, "resistance max = 0.5 (toughness)")
	_check_eq(float(d.get("unarmed_multiplier", 0.0)), 1.5, "unarmed mult = 1.5")
	var b: Dictionary = consts["block"]
	_check_eq(float(b.get("base_block_chance", 0.0)), 70.0, "bloqueo base = 70")
	_check_eq(float(b.get("block_per_10_up", 0.0)), 12.0, "bloqueo crudo +12 por 10 niveles")
	_check_eq(float(b.get("block_per_10_down", 0.0)), 15.0, "bloqueo crudo -15 por 10 niveles")
	_check_eq(float(b.get("block_per_level_up", 0.0)), 1.2, "bloqueo +1.2 por nivel")
	_check_eq(float(b.get("block_per_level_down", 0.0)), 1.5, "bloqueo -1.5 por nivel")
	var src: Dictionary = consts.get("source_fields", {})
	_check(src.has("cut_damage_1") and src.has("cut_damage_1_fcs"),
			"source_fields cubre crudo y efectivo")
	_check(src.has("armour_cap_cut"), "source_fields cubre el tope de armadura")
	_check(String(consts["meta"].get("status", "")) == "medido",
			"las constantes se declaran medidas")


func _test_model_status() -> void:
	print("\n-- estado del modelo y entradas asumidas --")
	_check(DMG.MODEL_STATUS == "confirmado_parcial",
			"MODEL_STATUS = confirmado_parcial")
	_check(DMG.MODEL_INPUTS.get("status", "") == "asumido",
			"MODEL_INPUTS se declara asumido")
	_check_eq(float(DMG.MODEL_INPUTS.get("weapon_base", -1.0)), 0.0, "weapon_base = 0.0")
	_check_eq(float(DMG.MODEL_INPUTS.get("mul_char", -1.0)), 1.0, "mul_char = 1.0")
	_check_eq(float(DMG.MODEL_INPUTS.get("type_mult", -1.0)), 1.0, "type_mult = 1.0")
	_check(DMG.PENDING.size() >= 4, "PENDING lista lo que falta (%d)" % DMG.PENDING.size())


func _test_cut() -> void:
	print("\n-- corte: t = (weapon_base + skill*cutMult)/200 --")
	var katana := DMG.weapon_by_id(weapons, "katana")
	_check(not katana.is_empty(), "encuentra la katana por id")
	# katana: cut 1.0, peso 2, fuerza requerida 4. t = skill/200
	_check_eq(DMG.cut_damage(katana, 0.0, consts), 15.0, "katana skill 0 -> 15")
	_check_eq(DMG.cut_damage(katana, 50.0, consts), 30.0,
			"katana skill 50: t=0.25 -> 15+60*0.25 = 30")
	_check_eq(DMG.cut_damage(katana, 100.0, consts), 45.0,
			"katana skill 100: t=0.5 -> 45 (no llega al tope)")
	_check(float(DMG.cut_damage(katana, 100.0, consts))
			< DMG.cut_ceiling(consts), "la katana nunca llega a cut 99")
	_check_eq(DMG.cut_damage(katana, 200.0, consts),
			DMG.cut_damage(katana, 100.0, consts), "skill se recorta a 100")
	_check(DMG.cut_damage(katana, 75.0, consts)
			> DMG.cut_damage(katana, 25.0, consts), "mas skill = mas corte")
	# arma de cutMult 2 (=doble filo) si llega al tope con skill 100
	var cut2 := {"damage": {"cut": 2.0}, "weight_kg": 2.0, "strength_required": 4.0}
	_check_eq(DMG.cut_damage(cut2, 100.0, consts), 75.0,
			"cutMult 2 a skill 100: t=1 -> 75")
	# fuerza insuficiente (3 < 2*2kg): el SUELO cae a 0.4 x 15 = 6
	_check(not DMG.strength_ok(katana, 3.0), "fuerza 3 < 4: no llega al requisito")
	_check(DMG.strength_ok(katana, 4.0), "fuerza 4 = 2 x peso: llega")
	_check_eq(DMG.min_cut(katana, 3.0, consts), 6.0, "min_cut sin fuerza = 6 (0.4 x 15)")
	_check_eq(DMG.cut_damage(katana, 0.0, consts, 3.0), 6.0,
			"katana skill 0 sin fuerza -> 6")
	_check_eq(DMG.cut_damage(katana, 100.0, consts, 3.0), 40.5,
			"katana skill 100 sin fuerza -> lerp(6, 75, 0.5) = 40.5")
	_check_eq(DMG.cut_damage(katana, 0.0, consts, 50.0), 15.0,
			"con fuerza de sobra el suelo vuelve a 15")


func _test_blunt() -> void:
	print("\n-- contundente: escala con fuerza, no con skill --")
	var katana := DMG.weapon_by_id(weapons, "katana")
	_check_eq(DMG.blunt_damage(katana, consts, 50.0), 0.0,
			"katana (damage.blunt = 0) no hace contundente")
	# mazo: mercenary_club blunt 1.0, peso 4 kg -> t = 1.5*fuerza*4/200
	var club := DMG.weapon_by_id(weapons, "mercenary_club")
	_check_eq(DMG.blunt_damage(club, consts, 10.0), 33.0,
			"mazo fuerza 10: t=0.3 -> 15+60*0.3 = 33")
	_check_eq(DMG.blunt_damage(club, consts, 2.0), 18.6,
			"mazo fuerza 2: t=0.06 -> 18.6")
	_check_eq(DMG.blunt_damage(club, consts, 50.0), 75.0,
			"mazo fuerza 50: t>1, se recorta al tope 75")
	_check(DMG.blunt_damage(club, consts, 10.0)
			> DMG.blunt_damage(club, consts, 5.0), "mas fuerza = mas contundente")
	# hierro de 2 kg: t = 1.5*50*2/200 = 0.75
	var iron := DMG.weapon_by_id(weapons, "iron_club")
	_check_eq(DMG.blunt_damage(iron, consts, 50.0), 60.0,
			"iron club 2 kg fuerza 50: t=0.75 -> 60")
	var raw := DMG.weapon_damage(club, 0.0, consts, 50.0)
	_check_eq(float(raw["blunt"]), 75.0, "weapon_damage usa la fuerza aunque skill=0")


func _test_pierce() -> void:
	print("\n-- perforante: base de corte x pierce, sin curva 1/99 --")
	var katana := DMG.weapon_by_id(weapons, "katana")
	_check_eq(DMG.pierce_damage(katana, 100.0, consts), 0.0,
			"katana (damage.pierce = 0) no perfora")
	var spear := {"damage": {"cut": 1.0, "blunt": 0.0, "pierce": 0.5},
			"weight_kg": 2.0, "strength_required": 4.0}
	# 0.75*(0 + 50*1.0)*0.5 + 0.5*10 = 18.75 + 5
	_check_eq(DMG.pierce_damage(spear, 50.0, consts), 23.75,
			"skill 50, pierce 0.5 -> 18.75 + 5 = 23.75")
	_check_eq(DMG.pierce_damage(spear, 0.0, consts), 5.0,
			"skill 0 conserva el suelo pierce*10 = 5")
	spear["damage"]["pierce"] = 1.0
	_check_eq(DMG.pierce_damage(spear, 50.0, consts), 47.5,
			"pierce 1.0 -> 37.5 + 10 = 47.5")
	_check(DMG.pierce_damage(spear, 100.0, consts)
			> DMG.pierce_damage(spear, 50.0, consts), "mas skill = mas perforante")


func _test_unarmed() -> void:
	print("\n-- golpe desnudo: reparto corte/contundente --")
	# Con la notacion de F (§2: lerp(a, b, t)) y los argumentos tal cual,
	# r = lerp(skill01, 0.25, 1.0) = 0.25 y mix = lerp(r, 1.0, 0.4) = 0.55:
	# la skill NO entra en la rama desnuda salvo por k (§4.5), aqui k = 1.
	# Esta documentado como suposicion en PENDING; si F corrige el orden de los
	# argumentos, cambian los numeros y el invariante de reparto sigue igual.
	var fists := DMG.weapon_by_id(weapons, "fists")
	var u := DMG.weapon_damage(fists, 50.0, consts, 50.0)
	var bruto := 0.25 * (0.9 + 50.0 * 1.0 + 10.0)  # 15.225
	_check_eq(float(u["blunt"]), 0.55 * bruto, "desnudo: blunt = mix*bruto (mix 0.55)")
	_check_eq(float(u["cut"]), 0.45 * bruto, "desnudo: cut = (1-mix)*bruto")
	_check_eq(float(u["cut"]) + float(u["blunt"]), bruto,
			"desnudo: corte + contundente = bruto (no se pierde nada)")
	_check_eq(float(u["pierce"]), 0.0, "desnudo no perfora")
	_check(float(u["blunt"]) > float(u["cut"]),
			"desnudo: el contundente manda (mix > 0.5)")
	# sin arma del todo ({}): peso 0 -> solo el suelo de 10
	var empty := DMG.weapon_damage({}, 0.0, consts, 50.0)
	var bruto0 := 0.25 * (0.9 + 0.0 + 10.0)
	_check_eq(float(empty["cut"]) + float(empty["blunt"]), bruto0,
			"sin arma skill 0: bruto = r*(0.9+0+10)")
	_check(float(empty["cut"]) + float(empty["blunt"]) >= 1.0,
			"el bruto desnudo nunca baja de 1")
	# la fuerza si mueve el bruto (con peso: 0.9 + fuerza*peso + 10)
	var weak := DMG.weapon_damage(fists, 50.0, consts, 0.0)
	_check(float(weak["blunt"]) < float(u["blunt"]),
			"menos fuerza = menos bruto desnudo")
	var a := DMG.unarmed_damage(0.0, 50.0, fists)
	var b := DMG.unarmed_damage(100.0, 50.0, fists)
	_check(absf(float(a["cut"]) - float(b["cut"])) <= TOL
			and absf(float(a["blunt"]) - float(b["blunt"])) <= TOL,
			"desnudo: la skill no cambia el reparto con las entradas asumidas")
	_check(DMG.is_unarmed(fists) and DMG.is_unarmed({}),
			"puños (categoria unarmed) y {} son golpe desnudo")
	var katana := DMG.weapon_by_id(weapons, "katana")
	_check(not DMG.is_unarmed(katana), "un arma normal no es golpe desnudo")


func _test_armor_caps() -> void:
	print("\n-- armadura: topes 0..0.9 / 0..0.8 y perforante multiplica --")
	# corte: bonus + factor_clase*base_material, recortado a 0.9
	_check_eq(DMG.armour_resistance_parts("cut", 1.0, 1.0, 1.0, 0.0, 0.0, 1.0, consts),
			0.9, "corte con base 1.0 se recorta a 0.9")
	_check_eq(DMG.armour_resistance_parts("cut", 2.0, 1.0, 1.0, 0.0, 0.0, 1.0, consts),
			0.9, "corte sigue en 0.9 aunque la base sea 2")
	_check_eq(DMG.armour_resistance_parts("cut", 0.5, 1.0, 1.0, 0.1, 0.0, 1.0, consts),
			0.6, "corte: bonus 0.1 + base 0.5 = 0.6")
	# sin negativos: el bonus negativo se recorta a 0, no resta dano
	_check_eq(DMG.armour_resistance_parts("cut", 0.0, 1.0, 1.0, -1.0, 0.0, 1.0, consts),
			0.0, "corte negativo se recorta a 0")
	_check_eq(DMG.armour_resistance_parts("cut", 1.0, 1.0, 1.0, -5.0, 0.0, 1.0, consts),
			0.0, "bonus muy negativo tampoco da resistencia negativa")
	# contundente: tope 0.8
	_check_eq(DMG.armour_resistance_parts("blunt", 2.0, 1.0, 1.0, 0.0, 0.0, 1.0, consts),
			0.8, "contundente se recorta a 0.8")
	# perforante: MULTIPLICA (base*pierce_def_mult); 0 no es "sin proteccion"
	_check_eq(DMG.armour_resistance_parts("pierce", 0.4, 1.0, 1.0, 0.0, 0.0, 0.5, consts),
			0.2, "perforante 0.5 x base 0.4 = 0.2")
	_check_eq(DMG.armour_resistance_parts("pierce", 0.4, 1.0, 1.0, 0.0, 0.0, 0.0, consts),
			0.0, "pierce def mult 0 -> resistencia 0 (multiplica)")
	_check_eq(DMG.armour_resistance_parts("pierce", 1.0, 1.0, 1.0, 0.0, 0.0, 1.0, consts),
			0.8, "perforante se recorta a 0.8")


func _test_armor() -> void:
	print("\n-- armaduras del catalogo --")
	var rags := DMG.armor_by_id(armors, "armoured_rags")
	_check(not rags.is_empty(), "encuentra armoured rags")
	_check_eq(DMG.armor_resistance(rags, "chest", "cut", consts), 0.0,
			"sin tabla clase x material: resistencia 0")
	_check_eq(DMG.armor_resistance(rags, "head", "cut", consts), 0.0,
			"parte no cubierta: resistencia 0")
	_check_eq(DMG.class_material_resistance("heavy", "plate", "cut"), 0.0,
			"la tabla clase x material sigue pendiente (0.0)")
	var cap := {"coverage_groups": {"chest": 100}}
	for kind in DMG.KINDS:
		_check_eq(DMG.armor_resistance(cap, "chest", kind, consts), 0.0,
				"%s sin bonus ni tabla: 0" % kind)
	_check_eq(DMG.armor_resistance({"coverage_groups": {"chest": 100},
			"cut_def_bonus": 0.5}, "chest", "cut", consts), 0.5,
			"el bonus del FCS si cuenta (0.5)")
	_check_eq(DMG.armor_resistance({"coverage_groups": {"chest": 100},
			"cut_def_bonus": 5.0}, "chest", "cut", consts), 0.9,
			"un bonus alto se recorta a 0.9")


func _test_hit() -> void:
	print("\n-- golpe completo --")
	var katana := DMG.weapon_by_id(weapons, "katana")
	var rags := DMG.armor_by_id(armors, "armoured_rags")
	var r := DMG.hit(katana, {}, "chest", 0.0, consts)
	_check_eq(float(r["cut"]), 15.0, "sin armadura: corte 15")
	_check_eq(float(r["total"]), 15.0, "total = corte + contundente + perforante")
	_check_eq(float(r["stun"]), 0.0, "sin armadura no hay cut_into_stun")
	_check_eq(float(r["raw"]["cut"]), 15.0, "guarda el dano bruto")
	_check(String(r["model_status"]) == "confirmado_parcial",
			"el golpe se declara confirmado_parcial")
	_check(r["pending"] is Array and (r["pending"] as Array).size() > 0,
			"el golpe lleva la lista de pendientes")
	_check((r["resistance"] as Dictionary).has("pierce"), "resistance trae los 3 tipos")
	# armadura del catalogo: cubre el pecho, cut_into_stun 0.1, resist 0 (tabla)
	var r2 := DMG.hit(katana, rags, "chest", 0.0, consts)
	_check_eq(float(r2["cut"]), 15.0, "armadura sin tabla no reduce el corte")
	_check_eq(float(r2["stun"]), 1.5, "stun = corte_final * cut_into_stun = 15*0.1")
	var r3 := DMG.hit(katana, rags, "head", 0.0, consts)
	_check_eq(float(r3["stun"]), 0.0, "parte sin cobertura no aporta stun")
	# resistencia inyectada: 0.5 reduce el corte a la mitad
	var half := {"coverage_groups": {"chest": 100}, "cut_def_bonus": 0.5}
	var r4 := DMG.hit(katana, half, "chest", 0.0, consts)
	_check_eq(float(r4["cut"]), 7.5, "resistencia 0.5: el corte se reduce a la mitad")
	_check(float(r4["total"]) <= float(r["total"]), "la armadura no aumenta el dano")
	# la fuerza entra por el golpe (katana pide 4)
	var weak := DMG.hit(katana, {}, "chest", 0.0, consts, 3.0)
	_check_eq(float(weak["cut"]), 6.0, "hit() pasa la fuerza al suelo de corte")
	_check(is_finite(float(r["total"])) and float(r["total"]) >= 0.0,
			"total finito y no negativo")


func _test_block() -> void:
	print("\n-- bloqueo: 70 + 1.2 / -1.5 por nivel --")
	_check_eq(DMG.block_chance(10.0, 10.0, consts), 70.0, "misma skill: 70")
	_check_eq(DMG.block_chance(10.0, 20.0, consts), 82.0, "+10 niveles: 70 + 12 = 82")
	_check_eq(DMG.block_chance(10.0, 0.0, consts), 55.0, "-10 niveles: 70 - 15 = 55")
	_check_eq(DMG.block_chance(0.0, 1.0, consts), 71.2, "+1 nivel: 71.2")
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
