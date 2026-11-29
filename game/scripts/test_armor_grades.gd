extends SceneTree
## Test headless de la calidad por instancia de armadura (carril AJ).
##
##   godot --headless --path game -s scripts/test_armor_grades.gd
##
## Comprueba:
##   - `armor_grades.json` carga y sus conteos cuadran con `armors.json`.
##   - la escalera 0..100 es numerica ("{n} Grade"), sin nombres inventados.
##   - `Equipment.armor_instance()` pone `quality = nivel/100` y conserva
##     `level_bonus`, el resto del registro y el catalogo original.
##   - `Damage.quality_t()` da la formula medida en las 144 armaduras.
##   - los ejemplos plate medium 0/50/100 y los bonus -10/+10.
##   - ids desconocidos, ids mal formados, NaN y niveles fuera de rango.
##   - `Damage.hit()` y el correctivo del slot 8 ("shirt") siguen cuadrando.
##
## Numeros a mano (plate, clase medium, armoured_rags, bonus 0):
##   t=0   -> cut 0.09,  blunt 0.00, pierce 0.00
##   t=0.5 -> cut 0.4275, blunt 0.27, pierce 0.45
##   t=1   -> cut 0.765, blunt 0.54, pierce 0.80 (0.90 recortado al tope)

const EQ := preload("res://scripts/equipment.gd")
const DMG := preload("res://scripts/damage.gd")

const TOL := 1e-4

var failures := 0
var consts: Dictionary
var armors: Array
var rags: Dictionary
var merc: Dictionary
var helmet: Dictionary
var shirt: Dictionary
var katana: Dictionary


func _initialize() -> void:
	print("== calidad por instancia de armadura ==")
	consts = DMG.load_constants()
	armors = DMG.load_armors()
	if consts.is_empty() or armors.is_empty():
		_fail("no cargan constants.json / armors.json")
		quit(1)
		return
	rags = DMG.armor_by_id(armors, "armoured_rags")
	merc = DMG.armor_by_id(armors, "mercenary_plate")
	helmet = DMG.armor_by_id(armors, "samurai_helmet")
	shirt = DMG.armor_by_id(armors, "chain_shirt")
	katana = DMG.weapon_by_id(DMG.load_weapons(), "katana")
	if rags.is_empty() or merc.is_empty() or helmet.is_empty() or shirt.is_empty():
		_fail("faltan las armaduras de ejemplo en armors.json")
		quit(1)
		return
	await process_frame
	_test_tables()
	_test_ladder()
	_test_levels()
	_test_bonus_negative()
	_test_bonus_positive()
	_test_no_mutation()
	_test_unknown()
	_test_clamps()
	_test_round_trip()
	_test_damage()
	_test_shirt_slot()
	if failures == 0:
		print("\n== CALIDAD ARMADURA OK ==")
	else:
		print("\n== FALLOS CALIDAD ARMADURA: %d ==" % failures)
	quit(0 if failures == 0 else 1)


func _test_tables() -> void:
	print("\n-- armors.json + armor_grades.json --")
	var d := EQ.data()
	_check(int(d["armors"].size()) == 144, "144 armaduras en armors.json")
	_check(int(d["armor_grades"].get("materials", []).size()) == 4,
			"4 specs de material")
	_check(int(d["armor_grades"].get("classes", []).size()) == 4, "4 clases")
	_check(int(d["armor_grades"].get("clothing_specs", []).size()) == 151,
			"151 specs de ropa (type_47)")
	var levels = d["armor_grades"]["level_bonus"]
	_check(int(levels["nonzero"]) == 17, "17 armaduras con level bonus != 0")
	_check(int(levels["observed"]["0"]) == 127, "127 armaduras con bonus 0")
	_check(int(levels["min"]) == -10 and int(levels["max"]) == 10,
			"rango medido -10..+10")

	var mats := EQ.armor_materials()
	_check(mats.size() == 4, "armor_materials() devuelve las 4")
	var ids := ""
	for m in mats:
		ids += String(m["id"]) + ","
	_check(ids == "cloth,leather,chain,plate,", "orden de materiales")
	var plate: Dictionary = mats[3]
	_check_eq(float(plate["cut"][0]), 0.10, "plate grado 0 = 0.10 de corte")
	_check_eq(float(plate["cut"][1]), 0.85, "plate grado 100 = 0.85 de corte")
	_check_eq(float(plate["pierce"][1]), 90.0, "plate perforante 90 %")
	_check_eq(float(plate["density"]), 1.0, "densidad plate = 1.0")
	var classes: Array = d["armor_grades"]["classes"]
	_check_eq(float(classes[2]["cut_factor"]), 0.9, "medium cut_factor 0.9")
	_check_eq(float(classes[2]["blunt_factor"]), 0.9, "medium blunt_factor 0.9")
	_check(EQ.armor_by_id("no_existe").is_empty(), "armadura desconocida -> {}")


func _test_ladder() -> void:
	print("\n-- escalera de calidad (numerica) --")
	var ladder: Dictionary = EQ.armor_grades()["quality_ladder"]
	_check(int(ladder["min"]) == 0 and int(ladder["max"]) == 100,
			"la escala es 0..100")
	_check(int(ladder["step"]) == 1, "step 1 (nivel entero)")
	_check(not bool(ladder["named_tiers"]),
			"sin nombres inventados: Rusted Junk..Edgewalkers son de arma")
	_check(String(ladder["label_format"]) == "{n} Grade",
			"el juego imprime '{n} Grade'")
	var anchors: Array = ladder["anchors"]
	_check(anchors.size() == 11, "11 anclas cada 10 niveles")
	var ok := true
	for i in anchors.size():
		var a: Dictionary = anchors[i]
		if int(a["level"]) != i * 10:
			ok = false
		if absf(float(a["quality"]) - float(i) / 10.0) > TOL:
			ok = false
		if String(a["label"]) != "%d Grade" % (i * 10):
			ok = false
	_check(ok, "cada ancla: level, quality = level/100 y etiqueta")
	_check_eq(float(anchors[5]["quality"]), 0.5, "ancla 50 -> quality 0.5")
	_check_eq(float(ladder["quality_scale"]), 0.01, "quality_scale 0.01")
	_check_eq(float(ladder["default_quality"]), 1.0,
			"default_quality 1.0 (sin quality = grado 100)")


func _test_levels() -> void:
	print("\n-- plate medium 0/50/100 (armoured_rags) --")
	var low := EQ.armor_instance("armoured_rags", 0)
	var mid := EQ.armor_instance("armoured_rags", 50)
	var high := EQ.armor_instance("armoured_rags", 100)
	_check(not low.is_empty() and not mid.is_empty() and not high.is_empty(),
			"las tres instancias existen")
	if low.is_empty() or mid.is_empty() or high.is_empty():
		return
	for pair in [[low, 0.0], [mid, 0.5], [high, 1.0]]:
		var inst: Dictionary = pair[0]
		var q: float = pair[1]
		_check_eq(float(inst["quality"]), q, "quality = nivel/100")
		_check_eq(DMG.quality_t(inst, consts), q,
				"Damage.quality_t == quality (bonus 0)")
		_check(int(inst["level_bonus"]) == 0, "level_bonus 0 intacto")
		_check(String(inst["id"]) == "armoured_rags", "conserva id")
		_check(String(inst["name"]) == "Armoured Rags", "conserva name")
		_check(String(inst["material_type"]) == "plate", "conserva material")
		_check(String(inst["armour_class"]) == "medium", "conserva clase")
		_check(String(inst["slot"]) == "body", "conserva slot")
		_check(int(inst["level"]) == int(round(q * 100.0)), "level entero")

	_check_eq(float(low["quality"]), 0.0, "nivel 0 -> quality 0.0")
	_check_eq(float(mid["quality"]), 0.5, "nivel 50 -> quality 0.5")
	_check_eq(float(high["quality"]), 1.0, "nivel 100 -> quality 1.0")
	_check(String(low["instance_id"]) == "armoured_rags@0", "instance_id @0")
	_check(String(mid["instance_id"]) == "armoured_rags@50", "instance_id @50")
	_check(String(high["instance_id"]) == "armoured_rags@100", "instance_id @100")
	_check_eq(float(mid["applied"]["quality"]), 0.5, "applied.quality")
	_check(not bool(high["quality_verified"]),
			"quality_verified false (setter de Armour+0x220 sin localizar)")

	_check_eq(_res(low, "chest", "cut"), 0.09, "corte 0 = 0.10 x 0.9")
	_check_eq(_res(low, "chest", "blunt"), 0.0, "contundente 0")
	_check_eq(_res(low, "chest", "pierce"), 0.0, "perforante 0")
	_check_eq(_res(mid, "chest", "cut"), 0.4275, "corte 50 = 0.475 x 0.9")
	_check_eq(_res(mid, "chest", "blunt"), 0.27, "contundente 50 = 0.30 x 0.9")
	_check_eq(_res(mid, "chest", "pierce"), 0.45, "perforante 50 = 45 %")
	_check_eq(_res(high, "chest", "cut"), 0.765, "corte 100 = 0.85 x 0.9")
	_check_eq(_res(high, "chest", "blunt"), 0.54, "contundente 100 = 0.60 x 0.9")
	_check_eq(_res(high, "chest", "pierce"), 0.8,
			"perforante 100 = 90 % recortado al tope 0.8")
	_check(_res(high, "chest", "cut") > _res(mid, "chest", "cut"),
			"mas calidad = mas corte")
	_check(EQ.armor_display_name(mid).find("nivel 50") >= 0,
			"armor_display_name lleva el nivel")
	_check(EQ.armor_display_name(mid).find("plate") >= 0,
			"armor_display_name lleva el material")


func _test_bonus_negative() -> void:
	print("\n-- level bonus -10 (mercenary_plate, plate heavy) --")
	var inst := EQ.armor_instance("mercenary_plate", 100)
	_check(not inst.is_empty(), "la instancia existe")
	if inst.is_empty():
		return
	_check_eq(float(inst["quality"]), 1.0, "quality 1.0")
	_check(int(inst["level_bonus"]) == -10, "level_bonus -10 se conserva")
	_check_eq(DMG.quality_t(inst, consts), 0.9,
			"t = 1.0 - 0.10 = 0.9 (el bonus SI se aplica)")
	_check_eq(_res(inst, "chest", "cut"), 0.775,
			"corte = lerp(0.10, 0.85, 0.9) x heavy = 0.775")
	_check_eq(_res(inst, "chest", "blunt"), 0.64,
			"contundente = 0.54 + bonus 0.10 = 0.64")
	_check_eq(_res(inst, "chest", "pierce"), 0.8, "perforante 81 % -> tope 0.8")
	var no_bonus: Dictionary = inst.duplicate(true)
	no_bonus["level_bonus"] = 0
	_check_eq(DMG.quality_t(no_bonus, consts), 1.0,
			"sin el bonus, el mismo grado da t = 1.0")
	_check(_res(no_bonus, "chest", "cut") > _res(inst, "chest", "cut"),
			"sin el -10 protege mas")


func _test_bonus_positive() -> void:
	print("\n-- level bonus +10 (samurai_helmet, plate heavy) --")
	var inst := EQ.armor_instance("samurai_helmet", 0)
	_check(not inst.is_empty(), "la instancia existe")
	if inst.is_empty():
		return
	_check_eq(float(inst["quality"]), 0.0, "quality 0.0")
	_check(int(inst["level_bonus"]) == 10, "level_bonus +10 se conserva")
	_check_eq(DMG.quality_t(inst, consts), 0.1, "t = 0 + 0.10 = 0.1")
	_check_eq(_res(inst, "head", "cut"), 0.275,
			"corte = 0.10 bonus + 0.175 de material")
	_check_eq(_res(inst, "head", "blunt"), 0.06, "contundente = 0.06")
	_check_eq(_res(inst, "head", "pierce"), 0.09, "perforante 9 %")
	_check(_res(inst, "head", "cut") > 0.10,
			"un grado 0 con +10 ya protege mas que el plate pelado")


func _test_no_mutation() -> void:
	print("\n-- el catalogo no se muta --")
	_check(not rags.has("quality"), "armors.json no trae 'quality' (lo pone la instancia)")
	_check(int(rags["level_bonus"]) == 0, "el registro original sigue igual")
	var inst := EQ.armor_instance("armoured_rags", 75)
	inst["coverage_groups"]["chest"] = 1
	inst["level_bonus"] = 99
	_check(int(rags["coverage_groups"]["chest"]) == 90,
			"mutar la copia no toca coverage_groups del catalogo")
	_check(int(rags["level_bonus"]) == 0,
			"mutar la copia no toca level_bonus del catalogo")
	var again := EQ.armor_by_id("armoured_rags")
	_check(not again.has("quality") and int(again["coverage_groups"]["chest"]) == 90,
			"armor_by_id sigue devolviendo el registro limpio")

	# Invariante en las 144: quality_t = clamp(0.01*bonus + nivel/100, 0, 1).
	var mismatch := 0
	var first := ""
	for a in armors:
		if not (a is Dictionary):
			continue
		var aid := String(a.get("id", ""))
		for lvl in [0, 50, 100]:
			var piece := EQ.armor_instance(aid, lvl)
			var want := clampf(0.01 * float(a.get("level_bonus", 0)) + float(lvl) / 100.0,
					0.0, 1.0)
			if absf(DMG.quality_t(piece, consts) - want) > TOL:
				mismatch += 1
				if first == "":
					first = "%s@%d: %.4f != %.4f" % [aid, lvl,
							DMG.quality_t(piece, consts), want]
			if int(piece["level_bonus"]) != int(a.get("level_bonus", 0)):
				mismatch += 1
	_check(mismatch == 0, "quality_t coherente en 144 armaduras x 3 niveles %s"
			% ("" if first == "" else "(" + first + ")"))
	var dirty := 0
	for a in armors:
		if a is Dictionary and a.has("quality"):
			dirty += 1
	_check(dirty == 0, "ninguna de las 144 quedo con 'quality' en el catalogo")


func _test_unknown() -> void:
	print("\n-- ids desconocidos y entradas invalidas --")
	_check(EQ.armor_instance("no_existe", 50).is_empty(), "id desconocido -> {}")
	_check(EQ.armor_instance("", 50).is_empty(), "id vacio -> {}")
	_check(EQ.armor_instance_from_id("sin_arroba").is_empty(), "id sin @ -> {}")
	_check(EQ.armor_instance_from_id("@50").is_empty(), "id sin armadura -> {}")
	_check(EQ.armor_instance_from_id("armoured_rags@").is_empty(), "nivel vacio -> {}")
	_check(EQ.armor_instance_from_id("armoured_rags@x").is_empty(), "nivel no numerico -> {}")
	_check(EQ.armor_instance("armoured_rags", NAN).is_empty(), "NaN -> {}")


func _test_clamps() -> void:
	print("\n-- niveles fuera de rango se recortan --")
	var below := EQ.armor_instance("armoured_rags", -5)
	var above := EQ.armor_instance("armoured_rags", 150)
	_check_eq(float(below["quality"]), 0.0, "-5 -> quality 0")
	_check(int(below["level"]) == 0, "-5 -> level 0")
	_check_eq(float(above["quality"]), 1.0, "150 -> quality 1")
	_check(int(above["level"]) == 100, "150 -> level 100")
	var odd := EQ.armor_instance("armoured_rags", 49.6)
	_check_eq(float(odd["quality"]), 0.496, "49.6 -> quality 0.496")
	_check(int(odd["level"]) == 50, "49.6 -> level 50 (redondeo)")
	_check(String(odd["instance_id"]) == "armoured_rags@50", "instance_id usa el entero")


func _test_round_trip() -> void:
	print("\n-- armor_instance_from_id --")
	var direct := EQ.armor_instance("armoured_rags", 50)
	var parsed := EQ.armor_instance_from_id("armoured_rags@50")
	_check(not parsed.is_empty(), "reconstruye la instancia")
	_check_eq(float(parsed["quality"]), float(direct["quality"]), "misma quality")
	_check(int(parsed["level"]) == int(direct["level"]), "mismo level")
	_check_eq(_res(parsed, "chest", "cut"), _res(direct, "chest", "cut"),
			"misma resistencia")
	var bonus := EQ.armor_instance_from_id("mercenary_plate@100")
	_check(not bonus.is_empty(), "reconstruye una con bonus")
	if not bonus.is_empty():
		_check(int(bonus["level_bonus"]) == -10, "conserva el level_bonus -10")


func _test_damage() -> void:
	print("\n-- Damage.hit() con la instancia --")
	_check(not katana.is_empty(), "la katana carga")
	if katana.is_empty():
		return
	var low := EQ.armor_instance("armoured_rags", 0)
	var high := EQ.armor_instance("armoured_rags", 100)
	var hit_low := DMG.hit(katana, low, "chest", 50.0, consts)
	var hit_high := DMG.hit(katana, high, "chest", 50.0, consts)
	_check_eq(float(hit_low["resistance"]["cut"]), 0.09, "hit grado 0: corte 0.09")
	_check_eq(float(hit_high["resistance"]["cut"]), 0.765, "hit grado 100: corte 0.765")
	_check(float(hit_high["total"]) < float(hit_low["total"]),
			"la pieza de grado 100 recibe menos dano total (%.2f < %.2f)"
			% [float(hit_high["total"]), float(hit_low["total"])])
	_check(float(hit_high["cut"]) < float(hit_low["cut"]),
			"el corte final baja con la calidad")
	_check_eq(float(hit_low["resistance"]["pierce"]), 0.0,
			"grado 0: el plate no para perforante")
	_check_eq(float(hit_high["resistance"]["pierce"]), 0.8,
			"grado 100: perforante al tope 0.8")


func _test_shirt_slot() -> void:
	print("\n-- slot 8 (chain_shirt): el correctivo sigue aplicandose --")
	var high := EQ.armor_instance("chain_shirt", 100)
	var low := EQ.armor_instance("chain_shirt", 0)
	_check(not high.is_empty() and not low.is_empty(), "las instancias existen")
	if high.is_empty() or low.is_empty():
		return
	_check(int(high["slot_raw"]) == 8, "slot_raw 8")
	_check_eq(float(high["quality"]), 1.0, "quality 1.0")
	_check_eq(_res(high, "chest", "cut"), 0.468,
			"corte = 0.65 x 0.9 x 0.8 = 0.468")
	_check_eq(_res(high, "chest", "blunt"), 0.216,
			"contundente = 0.30 x 0.9 x 0.8 = 0.216")
	_check_eq(_res(high, "chest", "pierce"), 0.3,
			"perforante = 0.60 x 0.5 = 0.30")
	_check_eq(_res(low, "chest", "cut"), 0.036,
			"grado 0: 0.05 x 0.9 x 0.8 = 0.036")
	_check_eq(_res(low, "chest", "blunt"), 0.0, "grado 0: sin contundente")
	_check_eq(_res(low, "chest", "pierce"), 0.0, "grado 0: sin perforante")


func _res(armor: Dictionary, part: String, kind: String) -> float:
	return DMG.armor_resistance(armor, part, kind, consts)


func _check(cond: bool, label: String) -> void:
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func _check_eq(got: float, want: float, label: String) -> void:
	_check(absf(got - want) <= TOL, "%s (%.4f)" % [label, got])


func _fail(label: String) -> void:
	print("  [XX] " + label)
	failures += 1
