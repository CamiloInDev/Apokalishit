extends SceneTree
## Test headless de las instancias de arma (game/scripts/equipment.gd).
##
##   godot --headless --path game -s scripts/test_equipment.gd
##
## Comprueba la UNION de las tres tablas (tipo x fabricante x modelo) y que el
## resultado se pueda pasar tal cual a `damage.gd`:
##   - multiplicadores 1.0 devuelven EXACTAMENTE el arma base
##   - Ancient cambia corte, peso y requisito de fuerza
##   - Edgewalkers sube el corte (y por tanto el dano de corte de `damage.gd`)
##   - el arma base del catalogo no se muta (ni por referencia)
##   - ids desconocidos y parejas fabricante/modelo imposibles -> {}
##   - `price_mod` se aplica pero queda marcado como NO verificado
##   - `models_for()` da el selector de botin (no vacio para la katana)
##   - `strength_required` se recalcula con el peso escalado (2 x kg)
## Los numeros salen de `weapon_grades.json` y `weapons.json`; se pueden
## rehacer a mano (katana: cut 1.0, 2.0 kg, 4.0 de fuerza, 500 de valor).

const EQ := preload("res://scripts/equipment.gd")
const DMG := preload("res://scripts/damage.gd")

const TOL := 1e-4

var failures := 0
var consts: Dictionary
var weapons: Array
var katana: Dictionary
var fragment_axe: Dictionary


func _initialize() -> void:
	print("== instancias de arma (tipo x fabricante x modelo) ==")
	consts = DMG.load_constants()
	weapons = DMG.load_weapons()
	if consts.is_empty() or weapons.is_empty():
		_fail("no cargan constants.json / weapons.json")
		quit(1)
		return
	katana = DMG.weapon_by_id(weapons, "katana")
	fragment_axe = DMG.weapon_by_id(weapons, "fragment_axe")
	if katana.is_empty() or fragment_axe.is_empty():
		_fail("faltan la katana o el hacha de fragmentos en weapons.json")
		quit(1)
		return
	await process_frame
	_test_tables()
	_test_identity()
	_test_ancient()
	_test_edgewalkers()
	_test_price()
	_test_no_mutation()
	_test_unknown_ids()
	_test_models_for()
	_test_strength()
	_test_damage()
	if failures == 0:
		print("\n== INSTANCIAS OK ==")
	else:
		print("\n== FALLOS INSTANCIAS: %d ==" % failures)
	quit(0 if failures == 0 else 1)


func _test_tables() -> void:
	print("\n-- las tres tablas cargan --")
	var d := EQ.data()
	_check(int(d["weapons"].size()) == 48, "48 tipos de arma en weapons.json")
	_check(int(d["manufacturers"].size()) == 10, "10 fabricantes")
	_check(int(d["models"].size()) == 29, "29 modelos")
	var list := EQ.manufacturers()
	_check(list.size() == 10, "manufacturers() devuelve los 10")
	_check(String(list[0]["name"]) == "Ancient", "van ordenados por nombre")
	var ids := {}
	for m in list:
		ids[String(m["id"])] = true
		_check(int(m["models"]) > 0, "%s lista al menos un modelo" % m["name"])
	_check(ids.has("unknown") and ids.has("edgewalkers"), "estan Unknown y Edgewalkers")
	_check(EQ.manufacturer_by_id("nope").is_empty(), "fabricante desconocido -> {}")


func _test_identity() -> void:
	print("\n-- multiplicadores 1.0 == arma base (Homemade / Mk I) --")
	var inst := EQ.instance("katana", "homemade", "mk_i")
	_check(not inst.is_empty(), "la instancia existe")
	if inst.is_empty():
		return
	_check(String(inst["id"]) == "katana", "conserva el id del tipo")
	_check(String(inst["name"]) == "Katana", "conserva el nombre")
	_check(String(inst["category"]) == "katanas", "conserva la categoria")
	_check_eq(float(inst["damage"]["cut"]), float(katana["damage"]["cut"]), "corte igual al base")
	_check_eq(float(inst["damage"]["blunt"]), float(katana["damage"]["blunt"]), "contundente igual")
	_check_eq(float(inst["damage"]["pierce"]), float(katana["damage"]["pierce"]), "perforante igual")
	_check_eq(float(inst["weight_kg"]), float(katana["weight_kg"]), "peso igual (2.0 kg)")
	_check_eq(float(inst["strength_required"]), float(katana["strength_required"]),
			"fuerza requerida igual (4.0)")
	_check_eq(float(inst["value"]), float(katana["value"]), "valor igual (500)")
	_check_eq(float(inst["attack_mod"]), float(katana["attack_mod"]), "attack_mod del arma intacto")
	var grade: Dictionary = inst["grade"]
	_check(String(grade["manufacturer_id"]) == "homemade", "grade.manufacturer_id = homemade")
	_check(String(grade["manufacturer_name"]) == "Homemade", "grade.manufacturer_name")
	_check(String(grade["model_id"]) == "mk_i", "grade.model_id = mk_i")
	_check(String(grade["model_name"]) == "Mk I", "grade.model_name = Mk I")
	_check(int(grade["level"]) == 50, "nivel del modelo = 50")
	_check(int(grade["chance"]) == 100, "probabilidad de la referencia = 100")
	_check_eq(float(grade["cut_mod"]), 1.0, "cut_mod de la marca en el grade")
	_check(String(inst["instance_id"]) == "katana@homemade/mk_i", "instance_id")


func _test_ancient() -> void:
	print("\n-- Ancient: 0.9 de corte, 0.7 de peso, 0.8 de precio --")
	var inst := EQ.instance("katana", "ancient", "refitted_blade")
	_check(not inst.is_empty(), "la instancia existe")
	if inst.is_empty():
		return
	_check_eq(float(inst["damage"]["cut"]), 0.9, "corte = 1.0 x 0.9 = 0.9")
	_check_eq(float(inst["weight_kg"]), 1.4, "peso = 2.0 x 0.7 = 1.4 kg")
	_check_eq(float(inst["strength_required"]), 2.8, "fuerza = 2 x 1.4 = 2.8")
	_check_eq(float(inst["value"]), 400.0, "valor = 500 x 0.8 = 400")
	_check_eq(float(inst["applied"]["weight_mod"]), 0.7, "applied.weight_mod = 0.7")
	_check(int(inst["grade"]["level"]) == 25, "Refitted Blade = nivel 25")
	_check(bool(inst["grade"]["compatible"]), "Ancient fabrica katanas")


func _test_edgewalkers() -> void:
	print("\n-- Edgewalkers: 1.1 de corte, 1.4 de precio --")
	var inst := EQ.instance("katana", "edgewalkers", "edge_type_1")
	_check(not inst.is_empty(), "la instancia existe")
	if inst.is_empty():
		return
	_check_eq(float(inst["damage"]["cut"]), 1.1, "corte = 1.0 x 1.1 = 1.1")
	_check_eq(float(inst["weight_kg"]), 2.0, "peso igual (weight_mod 1.0)")
	_check_eq(float(inst["strength_required"]), 4.0, "fuerza igual (4.0)")
	_check_eq(float(inst["value"]), 700.0, "valor = 500 x 1.4 = 700")
	_check(int(inst["grade"]["level"]) == 70, "Edge Type 1 = nivel 70")
	_check(not bool(inst["grade"]["compatible"]),
			"Edgewalkers no declara katanas: compatible = false (pero la instancia vale)")


func _test_price() -> void:
	print("\n-- price_mod (HIPOTESIS: no verificado en Ghidra) --")
	var inst := EQ.instance("katana", "unknown", "rusted_junk")
	_check(not inst.is_empty(), "la instancia existe")
	if inst.is_empty():
		return
	_check_eq(float(inst["applied"]["price_mod"]), 0.3, "price_mod de Unknown = 0.3")
	_check_eq(float(inst["value"]), 150.0, "valor = 500 x 0.3 = 150")
	_check_eq(float(inst["base"]["value"]), 500.0, "valor base conservado (500)")
	_check(not bool(inst["price_verified"]), "price_verified = false (marcado como hipotesis)")
	var found := false
	for note in inst["unverified"]:
		if String(note).begins_with("price"):
			found = true
	_check(found, "unverified[] documenta el precio")
	_check(int(inst["grade"]["attack_mod"]) == -1,
			"attack_mod del modelo (-1) viaja en grade, sin apilar")
	_check_eq(float(inst["attack_mod"]), 4.0, "attack_mod del arma intacto (4)")


func _test_no_mutation() -> void:
	print("\n-- el arma base no se muta --")
	var a := EQ.instance("katana", "edgewalkers", "edge_type_1")
	var b := EQ.instance("katana", "ancient", "refitted_blade")
	_check_eq(float(katana["damage"]["cut"]), 1.0, "katana.cut sigue en 1.0")
	_check_eq(float(katana["weight_kg"]), 2.0, "katana.weight_kg sigue en 2.0")
	_check_eq(float(katana["value"]), 500.0, "katana.value sigue en 500")
	_check_eq(float(katana["strength_required"]), 4.0, "katana.strength_required sigue en 4.0")
	_check(not katana.has("grade"), "la katana base no gana claves de instancia")
	_check(not katana.has("instance_id"), "la katana base no gana instance_id")
	# copia profunda: tocar una instancia no toca el catalogo ni la otra
	a["damage"]["cut"] = 99.0
	_check_eq(float(katana["damage"]["cut"]), 1.0, "mutar la instancia no toca el catalogo")
	_check_eq(float(b["damage"]["cut"]), 0.9, "ni la otra instancia")
	_check(a["damage"] != katana["damage"], "damage es un diccionario distinto")


func _test_unknown_ids() -> void:
	print("\n-- ids desconocidos -> {} con error --")
	_check(EQ.instance("no_existe", "ancient", "refitted_blade").is_empty(),
			"tipo de arma desconocido -> {}")
	_check(EQ.instance("katana", "no_existe", "refitted_blade").is_empty(),
			"fabricante desconocido -> {}")
	_check(EQ.instance("katana", "ancient", "no_existe").is_empty(),
			"modelo desconocido -> {}")
	_check(EQ.instance("katana", "unknown", "edge_type_1").is_empty(),
			"pareja imposible (Unknown no produce Edge Type) -> {}")
	_check(EQ.instance_from_id("basura").is_empty(), "id de instancia mal formado -> {}")


func _test_models_for() -> void:
	print("\n-- models_for(): selector de botin --")
	var kata := EQ.models_for("katana")
	_check(not kata.is_empty(), "models_for('katana') no esta vacio")
	var pairs := {}
	var prev := -1
	var sorted := true
	for row in kata:
		pairs["%s/%s" % [row["manufacturer_id"], row["model_id"]]] = true
		if int(row["level"]) < prev:
			sorted = false
		prev = int(row["level"])
	_check(pairs.has("unknown/rusted_junk"), "incluye Unknown/Rusted Junk (nivel 5)")
	_check(pairs.has("ancient/refitted_blade"), "incluye Ancient/Refitted Blade (nivel 25)")
	_check(not pairs.has("edgewalkers/edge_type_1"),
			"no incluye Edgewalkers (no declara katanas en weapon_type_ids)")
	_check(sorted, "van ordenados por nivel")
	var edge := EQ.models_for("katana", "edgewalkers")
	_check(edge.size() == 3, "con fabricante: los 3 modelos de Edgewalkers")
	_check(int(edge[0]["level"]) == 70 and int(edge[2]["level"]) == 80,
			"de Edge Type 1 (70) a Edge Type 3 (80)")
	_check_eq(float(edge[0]["cut_mod"]), 1.1, "cada fila lleva los mods de su marca")
	_check(EQ.models_for("no_existe").is_empty(), "tipo desconocido -> [] (sin error)")


func _test_strength() -> void:
	print("\n-- strength_required se recalcula con el peso escalado --")
	var heavy := EQ.instance("fragment_axe", "ancient", "mid_grade_salvage")
	_check(not heavy.is_empty(), "la instancia existe")
	if heavy.is_empty():
		return
	_check_eq(float(heavy["weight_kg"]), 12.6, "peso = 18.0 x 0.7 = 12.6 kg")
	_check_eq(float(heavy["strength_required"]), 25.2, "fuerza = 2 x 12.6 = 25.2 (base 36)")
	_check_eq(float(heavy["base"]["strength_required"]), 36.0, "el requisito base queda en base{}")
	_check_eq(float(heavy["damage"]["cut"]), 0.27, "corte = 0.3 x 0.9 = 0.27")
	_check_eq(float(heavy["damage"]["blunt"]), 1.8, "contundente = 1.8 x 1.0 (blunt_mod)")
	_check_eq(DMG.strength_required(heavy), 25.2, "Damage lee el requisito de la instancia")
	_check(DMG.strength_ok(heavy, 30.0), "con 30 de fuerza ya llega")
	_check(not DMG.strength_ok(heavy, 20.0), "con 20 no llega")


func _test_damage() -> void:
	print("\n-- damage.gd consume la instancia tal cual --")
	var edge := EQ.instance("katana", "edgewalkers", "edge_type_1")
	var ancient := EQ.instance("katana", "ancient", "refitted_blade")
	_check_eq(DMG.strength_required(ancient), 2.8, "Ancient pide 2.8 de fuerza")
	var cut_edge := DMG.cut_damage(edge, 50.0, consts)
	var cut_base := DMG.cut_damage(katana, 50.0, consts)
	var cut_old := DMG.cut_damage(ancient, 50.0, consts)
	_check(cut_edge > cut_base, "Edgewalkers pega mas corte que la base (%.3f > %.3f)"
			% [cut_edge, cut_base])
	_check(cut_old < cut_base, "Ancient pega menos corte (%.3f < %.3f)" % [cut_old, cut_base])
	var heavy := EQ.instance("fragment_axe", "ancient", "mid_grade_salvage")
	# Fuerza baja (5) para no saturar la curva: el hacha pesa 12.6 en vez de 18 kg
	_check(DMG.blunt_damage(heavy, consts, 5.0) < DMG.blunt_damage(fragment_axe, consts, 5.0),
			"con el mismo portador, menos peso pega menos contundente")
	var hit := DMG.hit(edge, {}, "chest", 50.0, consts)
	_check(float(hit["total"]) > 0.0, "Damage.hit() acepta la instancia")
	_check(String(hit["model_status"]) == DMG.MODEL_STATUS, "el estado del modelo viaja en el golpe")
	_check(EQ.display_name(ancient).find("Ancient") >= 0, "display_name lleva la marca")
	_check(EQ.instance_from_id("katana@ancient/refitted_blade").size() > 0,
			"instance_from_id reconstruye la instancia")


func _check(cond: bool, label: String) -> void:
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func _check_eq(got: float, want: float, label: String) -> void:
	_check(absf(got - want) <= TOL, "%s (%.3f)" % [label, got])


func _fail(label: String) -> void:
	print("  [XX] " + label)
	failures += 1
