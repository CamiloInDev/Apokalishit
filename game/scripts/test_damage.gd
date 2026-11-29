extends SceneTree
## Test headless del modelo de dano M1 v2 (game/scripts/damage.gd).
##
##   godot --headless --path game -s scripts/test_damage.gd
##
## Comprueba la ESTRUCTURA confirmada en Ghidra (docs/m1-formula-ghidra.md y
## docs/m1-formula-ghidra-2.md): constantes efectivas (0.75 aplicado al cargar),
## curva de corte por skill, contundente por fuerza, perforante multiplicativo,
## reparto sin arma, tabla de armadura clase x material (16 valores), calidad,
## correctivo del slot 8, topes 0..0.9 / 0..0.8, escala de reach, stun por
## `cut_into_stun` y estado del modelo.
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
	_test_armor_table()
	_test_armor_slots()
	_test_armor()
	_test_reach()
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
	# --- tabla clase x material y reach (docs/m1-formula-ghidra-2.md) ---
	var a: Dictionary = consts.get("armour", {})
	_check(String(a.get("status", "")) == "confirmado",
			"la tabla de armadura se declara confirmada")
	var cf: Dictionary = a.get("class_factors", {})
	for c in ["cloth", "light", "medium", "heavy"]:
		_check(cf.has(c), "class_factors trae la clase %s" % c)
	_check_eq(float(cf["cloth"]["cut"]), 0.4, "clase cloth: corte 0.4")
	_check_eq(float(cf["cloth"]["blunt"]), 0.1, "clase cloth: contundente 0.1")
	_check_eq(float(cf["light"]["cut"]), 0.8, "clase light: corte 0.8")
	_check_eq(float(cf["light"]["blunt"]), 0.7, "clase light: contundente 0.7")
	_check_eq(float(cf["medium"]["cut"]), 0.9, "clase medium: corte 0.9")
	_check_eq(float(cf["medium"]["blunt"]), 0.9, "clase medium: contundente 0.9")
	_check_eq(float(cf["heavy"]["cut"]), 1.0, "clase heavy: corte 1.0")
	_check_eq(float(cf["heavy"]["blunt"]), 1.0, "clase heavy: contundente 1.0")
	var mb: Dictionary = a.get("material_base", {})
	var plate: Dictionary = mb.get("plate", {})
	var plate_pierce: Array = plate.get("pierce", [])
	_check_eq(float(plate_pierce[1]), 90.0, "plate: perforante grado 100 en % = 90")
	var caps: Dictionary = a.get("caps", {})
	_check_eq(float(caps.get("cut", 0.0)), 0.9, "armour.caps.cut = 0.9")
	_check_eq(float(caps.get("blunt", 0.0)), 0.8, "armour.caps.blunt = 0.8")
	_check_eq(float(caps.get("pierce", 0.0)), 0.8, "armour.caps.pierce = 0.8")
	var s8: Dictionary = a.get("slot8_mult", {})
	_check_eq(float(s8.get("cut", 0.0)), 0.8, "slot 8: corte x0.8")
	_check_eq(float(s8.get("blunt", 0.0)), 0.8, "slot 8: contundente x0.8")
	_check_eq(float(s8.get("pierce", 0.0)), 0.5, "slot 8: perforante x0.5")
	_check_eq(float(a.get("quality_scale", 0.0)), 0.01, "calidad: 0.01 por punto de level bonus")
	var r: Dictionary = consts.get("reach", {})
	_check_eq(float(r.get("factor", 0.0)), 0.5, "reach: factor 0.5 (confirmado)")
	_check_eq(float(r.get("m_per_unit", 0.0)), 0.1, "reach: 0.1 m por unidad (probable)")
	_check_eq(float(r.get("unit_m", 0.0)), 0.05, "reach: unit_m = 0.05")
	_check(src.has("armour.class_factors") and src.has("armour.material_base"),
			"source_fields cita la tabla clase x material")
	_check(src.has("reach.unit_m"), "source_fields cita la escala de reach")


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
	var pending := " | ".join(DMG.PENDING)
	_check(not pending.contains("tabla clase x material"),
			"la tabla clase x material ya no esta en PENDING")
	_check(not pending.contains("escala de reach"),
			"la escala de reach ya no esta en PENDING")
	_check(pending.contains("calidad"),
			"la calidad (Armour+0x220) sigue declarada como pendiente")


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


func _test_armor_table() -> void:
	print("\n-- tabla clase x material (docs/m1-formula-ghidra-2.md §2) --")
	var cut_a := {"cloth": 0.0, "leather": 0.0, "chain": 0.05, "plate": 0.10}
	var cut_b := {"cloth": 0.10, "leather": 0.55, "chain": 0.65, "plate": 0.85}
	var blunt_b := {"cloth": 0.30, "leather": 0.40, "chain": 0.30, "plate": 0.60}
	var pierce_b := {"cloth": 0.0, "leather": 0.35, "chain": 0.60, "plate": 0.90}
	for m in ["cloth", "leather", "chain", "plate"]:
		_check_eq(DMG.material_base(m, "cut", 1.0, consts), cut_b[m],
				"base corte %s: grado 100" % m)
		_check_eq(DMG.material_base(m, "cut", 0.0, consts), cut_a[m],
				"base corte %s: grado 0" % m)
		_check_eq(DMG.material_base(m, "blunt", 1.0, consts), blunt_b[m],
				"base contundente %s: grado 100" % m)
		_check_eq(DMG.material_base(m, "blunt", 0.0, consts), 0.0,
				"base contundente %s: grado 0 = 0" % m)
		_check_eq(DMG.material_base(m, "pierce", 1.0, consts), pierce_b[m],
				"base perforante %s: porcentaje normalizado a fraccion" % m)
		_check_eq(DMG.material_base(m, "pierce", 0.0, consts), 0.0,
				"base perforante %s: grado 0 = 0" % m)
	# interpolacion a mitad de grado
	_check_eq(DMG.material_base("plate", "cut", 0.5, consts), 0.475,
			"plate corte a t=0.5 = lerp(0.10, 0.85, 0.5)")
	_check_eq(DMG.material_base("plate", "pierce", 0.5, consts), 0.45,
			"plate perforante a t=0.5 = 45 % -> 0.45")
	_check_eq(DMG.material_base(3, "cut", 1.0, consts), 0.85,
			"material_raw 3 se resuelve como plate")
	_check_eq(DMG.material_base("mystery", "cut", 1.0, consts), 0.0,
			"material desconocido: 0 (no se inventa una fila)")
	# factores de clase (solo corte y contundente)
	_check_eq(DMG.class_factor("cloth", "cut", consts), 0.4, "factor cloth corte 0.4")
	_check_eq(DMG.class_factor("cloth", "blunt", consts), 0.1, "factor cloth contundente 0.1")
	_check_eq(DMG.class_factor("light", "cut", consts), 0.8, "factor light corte 0.8")
	_check_eq(DMG.class_factor("light", "blunt", consts), 0.7, "factor light contundente 0.7")
	_check_eq(DMG.class_factor("medium", "cut", consts), 0.9, "factor medium corte 0.9")
	_check_eq(DMG.class_factor("medium", "blunt", consts), 0.9, "factor medium contundente 0.9")
	_check_eq(DMG.class_factor("heavy", "cut", consts), 1.0, "factor heavy corte 1.0")
	_check_eq(DMG.class_factor("heavy", "blunt", consts), 1.0, "factor heavy contundente 1.0")
	_check_eq(DMG.class_factor("heavy", "pierce", consts), 0.0,
			"el perforante no tiene factor de clase")
	# matriz exacta a grado 100: material (fila) x clase (columna)
	var cut_table := {
		"cloth": {"cloth": 0.04, "light": 0.08, "medium": 0.09, "heavy": 0.10},
		"leather": {"cloth": 0.22, "light": 0.44, "medium": 0.495, "heavy": 0.55},
		"chain": {"cloth": 0.26, "light": 0.52, "medium": 0.585, "heavy": 0.65},
		"plate": {"cloth": 0.34, "light": 0.68, "medium": 0.765, "heavy": 0.85},
	}
	var blunt_table := {
		"cloth": {"cloth": 0.03, "light": 0.21, "medium": 0.27, "heavy": 0.30},
		"leather": {"cloth": 0.04, "light": 0.28, "medium": 0.36, "heavy": 0.40},
		"chain": {"cloth": 0.03, "light": 0.21, "medium": 0.27, "heavy": 0.30},
		"plate": {"cloth": 0.06, "light": 0.42, "medium": 0.54, "heavy": 0.60},
	}
	for m in cut_table:
		for c in ["cloth", "light", "medium", "heavy"]:
			_check_eq(DMG.class_material_resistance(c, m, "cut", consts, 1.0),
					float(cut_table[m][c]), "corte %s x %s = %.3f" % [c, m, cut_table[m][c]])
	for m in blunt_table:
		for c in ["cloth", "light", "medium", "heavy"]:
			_check_eq(DMG.class_material_resistance(c, m, "blunt", consts, 1.0),
					float(blunt_table[m][c]), "contundente %s x %s = %.3f" % [c, m, blunt_table[m][c]])
	# perforante: producto sin clase, con tope 0.8
	for m in ["cloth", "leather", "chain", "plate"]:
		var want: float = minf(float(pierce_b[m]), 0.8)
		_check_eq(DMG.class_material_resistance("heavy", m, "pierce", consts, 1.0),
				want, "perforante %s: tope 0.8 sobre la base" % m)
	# grado 0: cloth y leather no resisten corte; chain y plate, poco
	_check_eq(DMG.class_material_resistance("heavy", "cloth", "cut", consts, 0.0),
			0.0, "grado 0: cloth no resiste corte")
	_check_eq(DMG.class_material_resistance("heavy", "leather", "cut", consts, 0.0),
			0.0, "grado 0: leather no resiste corte")
	_check_eq(DMG.class_material_resistance("heavy", "chain", "cut", consts, 0.0),
			0.05, "grado 0: chain 0.05 de corte")
	_check_eq(DMG.class_material_resistance("heavy", "plate", "cut", consts, 0.0),
			0.10, "grado 0: plate 0.10 de corte")
	_check_eq(DMG.class_material_resistance("cloth", "plate", "cut", consts, 0.0),
			0.04, "grado 0: cloth x plate = 0.4 x 0.10")
	_check(DMG.class_material_resistance("heavy", "plate", "cut", consts, 1.0)
			> DMG.class_material_resistance("heavy", "plate", "cut", consts, 0.0),
			"mas grado = mas resistencia")
	_check(DMG.class_material_resistance("heavy", "plate", "cut", consts)
			== DMG.class_material_resistance("heavy", "plate", "cut", consts, 1.0),
			"grado por defecto = extremo alto (100)")


func _test_armor_slots() -> void:
	print("\n-- calidad, topes y correctivo del slot 8 --")
	_check_eq(DMG.quality_t({}, consts), 1.0,
			"sin quality ni level bonus: t = 1.0 (grado 100)")
	_check_eq(DMG.quality_t({"quality": 0.5}, consts), 0.5, "quality 0.5: t = 0.5")
	_check_eq(DMG.quality_t({"level_bonus": 10}, consts), 1.0,
			"level bonus +10 con calidad 1.0: t se recorta a 1")
	_check_eq(DMG.quality_t({"quality": 0.0, "level_bonus": -10}, consts), 0.0,
			"level bonus -10 sin calidad: t se recorta a 0")
	_check_eq(DMG.quality_t({"quality": 0.5, "level_bonus": 5}, consts), 0.55,
			"0.5 + 0.01 x 5 = 0.55")
	_check_eq(DMG.armour_resistance_parts("cut", 0.85, 1.0, 1.0, 0.1, 0.0, 1.0, consts),
			0.9, "corte 0.85 + bonus 0.1 = 0.95, recortado a 0.9")
	_check_eq(DMG.armour_resistance_parts("pierce", 0.90, 1.0, 1.0, 0.0, 0.0, 1.0, consts),
			0.8, "perforante 0.90 recortado a 0.8")
	# el slot 8 se aplica DESPUES del clamp (0.8 x 0.8 = 0.68, no 0.64)
	_check_eq(DMG.armour_resistance_parts("cut", 0.85, 1.0, 1.0, 0.0, 0.0, 1.0, consts, 8),
			0.68, "slot 8: corte 0.85 x 0.8 = 0.68")
	_check_eq(DMG.armour_resistance_parts("blunt", 0.60, 1.0, 1.0, 0.0, 0.0, 1.0, consts, 8),
			0.48, "slot 8: contundente 0.60 x 0.8 = 0.48")
	_check_eq(DMG.armour_resistance_parts("pierce", 0.90, 1.0, 1.0, 0.0, 0.0, 1.0, consts, 8),
			0.4, "slot 8: perforante 0.8 (tope) x 0.5 = 0.4")
	_check_eq(DMG.armour_resistance_parts("cut", 0.85, 1.0, 1.0, 0.0, 0.0, 1.0, consts, 5),
			0.85, "slot 5 no cambia la resistencia")
	_check_eq(DMG.slot_factor("cut", 8, consts), 0.8, "slot_factor corte en slot 8 = 0.8")
	_check_eq(DMG.slot_factor("pierce", 3, consts), 1.0, "slot 3 no toca resistencias")
	# armadura real: chain shirt (medium x chain, slot 8, t=1)
	var shirt := DMG.armor_by_id(armors, "chain_shirt")
	_check_eq(DMG.armor_resistance(shirt, "chest", "cut", consts), 0.468,
			"chain shirt: 0.585 x 0.8 = 0.468")
	_check_eq(DMG.armor_resistance(shirt, "chest", "blunt", consts), 0.216,
			"chain shirt: 0.27 x 0.8 = 0.216")
	_check_eq(DMG.armor_resistance(shirt, "chest", "pierce", consts), 0.30,
			"chain shirt: 0.60 x 0.5 = 0.30")
	_check_eq(DMG.armor_resistance(shirt, "head", "cut", consts), 0.0,
			"chain shirt no cubre la cabeza")
	# level bonus real (+10) y calidad inyectada (0)
	var top := {"coverage_groups": {"chest": 100}, "armour_class": "heavy",
			"material_type": "plate", "level_bonus": 10}
	_check_eq(DMG.armor_resistance(top, "chest", "cut", consts), 0.85,
			"level bonus +10 con calidad 1.0: t recortado a 1")
	var low: Dictionary = top.duplicate()
	low["quality"] = 0.0
	low["level_bonus"] = 0
	_check_eq(DMG.armor_resistance(low, "chest", "cut", consts), 0.10,
			"quality 0: heavy x plate grado 0 = 0.10 de corte")


func _test_armor() -> void:
	print("\n-- armaduras del catalogo --")
	var rags := DMG.armor_by_id(armors, "armoured_rags")
	_check(not rags.is_empty(), "encuentra armoured rags")
	# armoured rags: medium x plate, slot 5, t=1 -> 0.765 / 0.54 / 0.8
	_check_eq(DMG.armor_resistance(rags, "chest", "cut", consts), 0.765,
			"armoured rags pecho: 0.85 x 0.9 = 0.765 de corte")
	_check_eq(DMG.armor_resistance(rags, "chest", "blunt", consts), 0.54,
			"armoured rags pecho: 0.60 x 0.9 = 0.54 de contundente")
	_check_eq(DMG.armor_resistance(rags, "chest", "pierce", consts), 0.8,
			"armoured rags pecho: perforante 0.90 recortado a 0.8")
	_check_eq(DMG.armor_resistance(rags, "stomach", "cut", consts), 0.765,
			"la resistencia no depende de la cobertura, solo de material y clase")
	_check_eq(DMG.armor_resistance(rags, "head", "cut", consts), 0.0,
			"parte no cubierta: resistencia 0")
	_check_eq(DMG.class_material_resistance("heavy", "plate", "cut", consts), 0.85,
			"heavy x plate a grado 100 = 0.85")
	# sin material ni clase declarados: solo el bonus del FCS
	var cap := {"coverage_groups": {"chest": 100}}
	for kind in DMG.KINDS:
		_check_eq(DMG.armor_resistance(cap, "chest", kind, consts), 0.0,
				"%s sin material ni bonus: 0" % kind)
	_check_eq(DMG.armor_resistance({"coverage_groups": {"chest": 100},
			"cut_def_bonus": 0.5}, "chest", "cut", consts), 0.5,
			"el bonus del FCS si cuenta (0.5)")
	_check_eq(DMG.armor_resistance({"coverage_groups": {"chest": 100},
			"cut_def_bonus": 5.0}, "chest", "cut", consts), 0.9,
			"un bonus alto se recorta a 0.9")
	# samurai armour: heavy x plate con blunt_def_bonus 0.05
	var samurai := DMG.armor_by_id(armors, "samurai_armour")
	_check_eq(DMG.armor_resistance(samurai, "chest", "cut", consts), 0.85,
			"samurai: heavy x plate = 0.85 de corte")
	_check_eq(DMG.armor_resistance(samurai, "chest", "blunt", consts), 0.65,
			"samurai: 0.60 de material + 0.05 de bonus = 0.65")


func _test_reach() -> void:
	print("\n-- reach: 0.05 x long.length (docs/m1-formula-ghidra-2.md §3) --")
	var katana := DMG.weapon_by_id(weapons, "katana")
	_check_eq(DMG.reach_units(katana, consts), 10.5, "katana: 0.5 x 21 = 10.5 unidades")
	_check_eq(DMG.reach_m(katana, consts), 1.05, "katana: 0.05 x 21 = 1.05 m")
	var wakizashi := DMG.weapon_by_id(weapons, "wakizashi")
	_check_eq(DMG.reach_m(wakizashi, consts), 0.80, "wakizashi: 16 -> 0.80 m")
	var axe := DMG.weapon_by_id(weapons, "bull_horn_axe")
	_check_eq(DMG.reach_units(axe, consts), 16.0, "Bull Horn Axe: 32 -> 16 unidades")
	_check_eq(DMG.reach_m(axe, consts), 1.60, "Bull Horn Axe: 32 -> 1.60 m")
	_check_eq(DMG.reach_m({"reach": 120}, consts), 6.0, "criatura (120): 6.00 m")
	_check_eq(DMG.reach_m({}, consts), 0.0, "sin reach: 0 m")
	_check_eq(DMG.reach_m(katana, consts),
			DMG.reach_units(katana, consts) * DMG.m_per_unit(consts),
			"reach_m = reach_units x 0.1 m/unidad")
	_check(DMG.reach_m(axe, consts) > DMG.reach_m(katana, consts),
			"mas reach = mas alcance")
	var missing := 0
	for w in weapons:
		if DMG.reach_m(w, consts) <= 0.0:
			missing += 1
	_check(missing == 0, "todas las armas del catalogo tienen reach (%d sin reach)" % missing)
	_check(DMG.reach_factor(consts) == 0.5 and DMG.reach_unit_m(consts) == 0.05,
			"factor 0.5 y unit_m 0.05 desde constants.json")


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
	# armadura del catalogo: rags = medium x plate -> 0.765 de corte en el pecho
	var r2 := DMG.hit(katana, rags, "chest", 0.0, consts)
	_check_eq(float(r2["cut"]), 3.525, "armored rags: 15 x (1 - 0.765) = 3.525")
	_check_eq(float((r2["resistance"] as Dictionary)["cut"]), 0.765,
			"hit() guarda la resistencia aplicada (0.765)")
	_check_eq(float(r2["stun"]), 0.3525, "stun = corte_final * cut_into_stun = 3.525*0.1")
	var plate := DMG.armor_by_id(armors, "samurai_armour")
	var r_plate := DMG.hit(katana, plate, "chest", 0.0, consts)
	_check_eq(float(r_plate["cut"]), 2.25, "plate heavy: 15 x (1 - 0.85) = 2.25")
	_check_eq(float(r_plate["stun"]), 0.225, "plate: stun = 2.25 * 0.1")
	_check(float(r_plate["total"]) < float(r["total"]),
			"una armadura de plate aguanta mas que ninguna armadura")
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
