extends SceneTree
## Test headless de la PROGRESIÓN POR USO (carril BU).
##
##   godot --headless --path game -s scripts/test_progression.gd
##
## Cubre:
##   - el catálogo de skills de `skills.json` (medido) y la curva de diseño:
##     monótona, tope 100, total/nivel inversos, XP dentro del nivel;
##   - `award()` por acción (golpe, impacto, bloqueo, daño recibido, amago,
##     curar, reparar, viaje): el XP sube y el NIVEL solo cuando toca;
##   - `effective_skill()` mejora tras subir (la skill vive en el `Fighter`);
##   - `award_battle()` reparte los contadores de la arena;
##   - tope 100: el XP se congela y `effective_skill` no pasa de 100;
##   - persistencia en `run_v1` (bloque `skills` por entrada del roster) y
##     round-trip doble; compatibilidad con un guardado anterior SIN el bloque
##     (no hay migración: la ausencia es válida) y rechazo de bloques corruptos;
##   - el HUD del campamento pinta nivel y progreso.
##
## Rutas `user://test_prog_*`; se limpian al empezar y al terminar.

const RUN := preload("res://scripts/run_state.gd")
const LOOP := preload("res://scripts/run_loop.gd")
const PROG := preload("res://scripts/progression.gd")
const F := preload("res://scripts/fighter.gd")

const MAIN := "user://test_prog.json"
const SECOND := "user://test_prog_second.json"
const CORRUPT := "user://test_prog_corrupt.json"
const OLD := "user://test_prog_old.json"
const PATHS := [MAIN, SECOND, CORRUPT, OLD]

var failures := 0
var checks := 0


func _initialize() -> void:
	print("== progresión por uso (carril BU) ==")
	_cleanup()
	_test_catalogue()
	_test_curve()
	_test_award_basic()
	_test_level_up_effective()
	_test_cap()
	_test_errors()
	_test_battle_award()
	_test_travel_and_repair()
	_test_snapshot()
	_test_persistence()
	_test_old_save_without_skills()
	_test_corrupt_blocks()
	_cleanup()

	var leftovers := 0
	for path in PATHS:
		if RUN.exists(String(path)):
			leftovers += 1
	_check(leftovers == 0, "la suite deja user:// limpio")

	if failures == 0:
		print("\n== PROGRESIÓN OK (%d checks) ==" % checks)
	else:
		print("\n== FALLOS PROGRESIÓN: %d de %d checks ==" % [failures, checks])
	quit(0 if failures == 0 else 1)


# --- catálogo -----------------------------------------------------------------

func _test_catalogue() -> void:
	print("\n-- skills.json (medido) --")
	var ids: Array = PROG.skill_ids()
	_check(ids.size() == 33, "el catálogo trae las 33 skills medidas (%d)" % ids.size())
	for skill_id in ["attack", "defence", "toughness2", "strength", "dexterity",
			"athletics", "medic", "robotics", "katana", "hackers", "blunt", "unarmed"]:
		_check(PROG.has_skill(String(skill_id)), "existe la skill %s" % skill_id)
	_check(PROG.has_skill("no_existe") == false, "una skill inventada no existe")
	_check(PROG.skill_name("toughness2") == "toughness",
			"el nombre del FCS (toughness2) se muestra como toughness")


# --- curva (DISEÑO) -----------------------------------------------------------

func _test_curve() -> void:
	print("\n-- curva de XP (diseño) --")
	_check(PROG.xp_to_next(1) == 20, "nivel 1 -> 2 cuesta 20 (base de diseño)")
	_check(PROG.xp_to_next(100) == 0, "en el tope no se pide XP")
	var previous := 0
	var monotone := true
	var positive := true
	for level in range(1, 100):
		var cost := PROG.xp_to_next(level)
		if cost <= previous:
			monotone = false
		if cost <= 0:
			positive = false
		previous = cost
	_check(monotone, "la curva crece SIEMPRE de nivel 1 a 99 (sin meseta)")
	_check(positive, "todos los niveles 1..99 piden XP > 0")
	_check(PROG.xp_to_next(30) < PROG.xp_to_next(60),
			"subir en 30 cuesta menos que en 60 (rendimiento decreciente)")
	_check(PROG.total_xp_for(1) == 0, "nivel 1 empieza con 0 XP")
	_check(PROG.total_xp_for(2) == PROG.xp_to_next(1),
			"el total del nivel 2 es el coste del 1")
	var accumulated := 0
	for level in range(1, 50):
		accumulated += PROG.xp_to_next(level)
	_check(PROG.total_xp_for(50) == accumulated,
			"total_xp_for(50) suma los 49 costes")
	for level in [1, 2, 5, 10, 30, 50, 80, 99, 100]:
		_check(PROG.level_from_total(float(PROG.total_xp_for(level))) == level,
				"level_from_total(total_xp_for(%d)) = %d" % [level, level])
	_check(PROG.level_from_total(float(PROG.total_xp_for(50)) - 1.0) == 49,
			"un XP menos que el total del 50 deja en 49")
	_check(PROG.level_from_total(1e12) == 100, "un XP enorme se recorta al tope 100")
	_check(PROG.level_from_total(-5.0) == 1, "un XP negativo cae al nivel 1")
	var half := float(PROG.total_xp_for(20)) + float(PROG.xp_to_next(20)) / 2.0
	_check(absf(PROG.level_progress(half) - 0.5) < 0.02,
			"level_progress vale ~50 % a mitad de nivel")
	_check(is_equal_approx(PROG.level_progress(1e12), 1.0),
			"en el tope el progreso es 100 %")


# --- XP por acción ------------------------------------------------------------

func _test_award_basic() -> void:
	print("\n-- XP por uso --")
	var run = RUN.create("deudor", 4242)
	var fighter = run.p1()
	var xp_before := PROG.xp_of(run, fighter, "attack")
	var level_before := PROG.level_of(run, fighter, "attack")
	var res: Dictionary = PROG.award(run, fighter, "swing")
	_check(bool(res.get("ok", false)), "un golpe da XP")
	_check(float(res["gains"].get("attack", 0.0)) == 3.0,
			"el golpe da 3 de attack (tabla de diseño)")
	_check(float(res["gains"].get("hackers", 0.0)) == 5.0,
			"el golpe da 5 de la skill del arma (el machete es hackers)")
	_check(PROG.xp_of(run, fighter, "attack") == xp_before + 3.0,
			"el XP acumulado sube exactamente lo ganado")
	_check(PROG.level_of(run, fighter, "attack") == level_before,
			"un solo golpe no sube de nivel a 30")
	_check(fighter.skills.get("attack", 0.0) == float(level_before),
			"la skill del Fighter sigue en el nivel de la plantilla")
	var block: Dictionary = PROG.award(run, fighter, "block")
	_check(float(block["gains"].get("defence", 0.0)) == 5.0,
			"bloquear da 5 de defence")
	var taken: Dictionary = PROG.award(run, fighter, "taken_hit")
	_check(float(taken["gains"].get("toughness2", 0.0)) == 6.0,
			"recibir daño da 6 de toughness")
	var unarmed = RUN.make_fighter("puños", "", [], "30", "", 7)
	var fists_run = RUN.create("sin_nada", 77)
	fists_run.roster[0]["fighter"] = unarmed
	var punch: Dictionary = PROG.award(fists_run, unarmed, "swing")
	_check(float(punch["gains"].get("unarmed", 0.0)) == 5.0,
			"sin arma el golpe entrena unarmed")
	# Determinismo: misma partida, mismas acciones -> mismo XP.
	var a = RUN.create("deudor", 4242)
	var b = RUN.create("deudor", 4242)
	for i in 7:
		PROG.award(a, a.p1(), "swing")
		PROG.award(b, b.p1(), "swing")
	_check(PROG.xp_of(a, a.p1(), "attack") == PROG.xp_of(b, b.p1(), "attack"),
			"dos partidas con la misma semilla y acciones dan el mismo XP")


func _test_level_up_effective() -> void:
	print("\n-- subir de nivel mejora effective_skill --")
	var run = RUN.create("chatarrero", 31)
	var fighter = run.p1()
	var before_effective: float = fighter.effective_skill("blunt")
	var before_level := PROG.level_of(run, fighter, "blunt")
	var leveled := false
	var levelups: Array = []
	# Blunt a 30 pide 317 XP: 70 golpes con la barra (5 de blunt) lo pasan.
	for i in 70:
		var res: Dictionary = PROG.award(run, fighter, "swing")
		if not (res.get("levelups", []) as Array).is_empty():
			leveled = true
			levelups.append_array(res["levelups"])
	_check(leveled, "usar la barra 70 veces sube blunt")
	_check(PROG.level_of(run, fighter, "blunt") > before_level,
			"el nivel de blunt sube por encima de la plantilla (%d)" % before_level)
	_check(float(fighter.skills.get("blunt", 0.0)) == float(
			PROG.level_of(run, fighter, "blunt")),
			"el Fighter guarda el nivel nuevo (lo ve effective_skill)")
	_check(fighter.effective_skill("blunt") > before_effective,
			"effective_skill('blunt') mejora tras subir")
	_check(PROG.levelups_text(levelups).contains("+1 blunt"),
			"el resumen dice «+1 blunt»")
	# Y el XP queda en la ENTRADA del roster (no en un mapa por slot).
	var entry: Dictionary = run.roster[0]
	_check((entry.get("skills", {}) as Dictionary).has("blunt"),
			"el XP vive en el bloque skills de la entrada del roster")
	_check(PROG.entry_for(run, fighter) == entry,
			"entry_for encuentra al luchador de la partida")
	var stranger = RUN.make_fighter("ajeno", "katana", [], "30", "", 3)
	_check(PROG.entry_for(run, stranger).is_empty(),
			"un luchador que no es del roster no tiene entrada")


func _test_cap() -> void:
	print("\n-- tope 100 --")
	var run = RUN.create("sin_nada", 8)
	var fighter = run.p1()
	var res: Dictionary = PROG.award_skill(run, fighter, "attack", 10000000.0)
	_check(int(res.get("level_to", 0)) == 100, "un XP enorme llega al nivel 100")
	_check(fighter.skills.get("attack", 0.0) == 100.0,
			"la skill queda a 100")
	_check(PROG.xp_to_next(100) == 0, "a 100 no se pide más XP")
	var again: Dictionary = PROG.award_skill(run, fighter, "attack", 500.0)
	_check(int(again.get("level_to", 0)) == 100 and not bool(again.get("leveled", true)),
			"en el tope el XP no sube más de nivel")
	_check(is_equal_approx(fighter.effective_skill("attack"), 100.0),
			"effective_skill se recorta a 100")
	_check(is_equal_approx(PROG.level_progress(PROG.xp_of(run, fighter, "attack")),
			1.0), "el progreso del tope es 100 %")
	var hurt: Dictionary = PROG.award_skill(run, fighter, "defence", 1.0e9)
	_check(int(hurt.get("level_to", 0)) == 100,
			"cualquier skill se recorta al tope 100")


func _test_errors() -> void:
	print("\n-- entradas inválidas --")
	var run = RUN.create("sin_nada", 3)
	var fighter = run.p1()
	_check(not bool(PROG.award(run, fighter, "volar").get("ok", true)),
			"una acción desconocida no da XP")
	_check(not bool(PROG.award_skill(run, fighter, "magia", 5.0).get("ok", true)),
			"una skill inventada no da XP")
	_check(not bool(PROG.award_skill(run, fighter, "attack", 0.0).get("ok", true)),
			"0 de XP no es una subida")
	_check(not bool(PROG.award_skill(run, fighter, "attack", -4.0).get("ok", true)),
			"XP negativo se rechaza")
	var outsider = RUN.make_fighter("ajeno", "katana", [], "30", "", 3)
	_check(not bool(PROG.award(run, outsider, "swing").get("ok", true)),
			"un luchador fuera del roster no progresa")
	_check(not bool(PROG.award(null, fighter, "swing").get("ok", true)),
			"sin partida no hay progresión")


func _test_battle_award() -> void:
	print("\n-- XP de una pelea (contadores de la arena) --")
	var run = RUN.create("deudor", 99)
	var fighter = run.p1()
	var stats := {"swings": 100, "hits": 80, "blocked_hits": 2, "blocks": 3,
			"hits_taken": 5, "feints": 2, "treatments": 1}
	var res: Dictionary = PROG.award_battle(run, fighter, stats, "victoria")
	_check(bool(res.get("ok", false)), "award_battle() reparte el XP")
	_check(int(res["actions"].get("swing", 0)) == 100, "cuenta los 100 golpes")
	_check(int(res["actions"].get("taken_hit", 0)) == 5, "cuenta los 5 daños")
	# attack: 100x3 (golpe) + 80x2 (impacto) + 2x1 (bloqueado) + 2x1 (amago) = 464
	_check(is_equal_approx(float(res["gains"].get("attack", 0.0)), 464.0),
			"attack suma 464 XP de la pelea")
	# hackers (machete): 100x5 + 80x3 + 2x2 = 744
	_check(is_equal_approx(float(res["gains"].get("hackers", 0.0)), 744.0),
			"la skill del arma suma 744 XP")
	# defence 3x5 = 15; toughness 5x6 = 30; medic 1x6 = 6
	_check(is_equal_approx(float(res["gains"].get("defence", 0.0)), 15.0),
			"defence suma 15")
	_check(is_equal_approx(float(res["gains"].get("toughness2", 0.0)), 30.0),
			"toughness suma 30")
	_check(is_equal_approx(float(res["gains"].get("medic", 0.0)), 6.0),
			"curar en la pelea entrena medic")
	_check(bool(res.get("text", "") != ""), "la pelea deja un resumen de subidas")
	_check(not (res.get("levelups", []) as Array).is_empty(),
			"la pelea grande sube al menos una skill")
	var stranger_run = RUN.create("sin_nada", 4)
	var stranger = RUN.make_fighter("ajeno", "katana", [], "30", "", 3)
	var empty: Dictionary = PROG.award_battle(stranger_run, stranger, {}, "derrota")
	_check(not bool(empty.get("ok", true)),
			"un luchador que no es del roster no recibe XP de pelea")
	# La partida de verdad: finish_battle reparte el XP y lo deja en last_gains.
	var real = RUN.create("deudor", 5)
	var outcome: Dictionary = LOOP.finish_battle(real, "victoria",
			{"swings": 90, "hits": 50, "blocks": 20, "hits_taken": 20})
	_check(bool(outcome.get("ok", false)), "finish_battle con contadores")
	_check(not (outcome.get("gains", {}) as Dictionary).is_empty(),
			"finish_battle devuelve lo ganado")
	_check(not (real.last_gains as Array).is_empty(),
			"last_gains queda para el HUD del campamento")
	_check(String(outcome.get("text", "")).contains("+"),
			"el texto de fin de pelea trae «+N skill»")
	# Un muerto no aprende: la muerte cierra la partida sin subidas.
	var dead_run = RUN.create("sin_nada", 6)
	dead_run.p1().take_hit({"total": 5000.0, "cut": 500.0, "blunt": 0.0,
			"pierce": 0.0, "stun": 0.0}, "chest")
	var dead_out: Dictionary = LOOP.finish_battle(dead_run, "derrota",
			{"swings": 40})
	_check(bool(dead_out.get("died", false)), "el activo muere")
	_check((dead_run.last_gains as Array).is_empty(),
			"un muerto no gana skills")


func _test_travel_and_repair() -> void:
	print("\n-- atletismo de la marcha y robótica --")
	var run = RUN.create("deudor", 12)
	var fighter = run.p1()
	var before := PROG.xp_of(run, fighter, "athletics")
	var res: Dictionary = PROG.award_travel(run, fighter, 3)
	_check(bool(res.get("ok", false)), "3 días de marcha dan atletismo")
	_check(is_equal_approx(PROG.xp_of(run, fighter, "athletics") - before, 12.0),
			"la marcha da 4 XP por día (12 en 3 días)")
	_check(not bool(PROG.award_travel(run, fighter, 0).get("ok", true)),
			"0 días no dan XP")
	var robotics := PROG.xp_of(run, fighter, "robotics")
	var repair: Dictionary = PROG.award(run, fighter, "repair")
	_check(bool(repair.get("ok", false)), "reparar una prótesis da XP")
	_check(is_equal_approx(PROG.xp_of(run, fighter, "robotics") - robotics, 6.0),
			"reparar entrena robotics (6 XP)")


func _test_snapshot() -> void:
	print("\n-- HUD del campamento --")
	var run = RUN.create("deudor", 2)
	var fighter = run.p1()
	var rows: Array = PROG.snapshot(run, fighter)
	_check(rows.size() >= 6, "el HUD pinta al menos las 6 skills base")
	_check(String((rows[0] as Dictionary).get("skill", "")) == "hackers",
			"con machete la primera fila es la skill del arma (hackers)")
	var unarmed_run = RUN.create("sin_nada", 2)
	var fists_rows: Array = PROG.snapshot(unarmed_run, unarmed_run.p1())
	_check(String((fists_rows[0] as Dictionary).get("skill", "")) == "unarmed",
			"con los puños la primera fila es unarmed")
	var text := PROG.snapshot_text(run, fighter)
	_check(text.contains("attack") and text.contains("%"),
			"snapshot_text trae nombre y porcentaje")
	_check(text.contains("toughness"), "el HUD llama toughness a toughness2")
	for row in rows:
		var pct := float((row as Dictionary).get("pct", -1.0))
		_check(pct >= 0.0 and pct <= 1.0, "el progreso de cada fila está entre 0 y 1")


# --- persistencia -------------------------------------------------------------

func _test_persistence() -> void:
	print("\n-- guardado run_v1 con el bloque skills --")
	var run = RUN.create("deudor", 1234)
	var fighter = run.p1()
	for i in 120:
		PROG.award(run, fighter, "swing")
	var attack_level := PROG.level_of(run, fighter, "attack")
	var blunt_level := PROG.level_of(run, fighter, "blunt")
	var xp_attack := PROG.xp_of(run, fighter, "attack")
	_check(attack_level > 30, "antes de guardar, attack ya subió (%d)" % attack_level)
	var saved: Dictionary = run.save(MAIN)
	_check(bool(saved.get("ok", false)), "save() -> ok con el bloque skills")
	var shell := _read_json(MAIN)
	var members: Array = shell.get("roster", [])
	_check((members[0] as Dictionary).has("skills"),
			"el sobre guarda el bloque skills de cada luchador")
	_check(int(shell.get("trips", -1)) == 0, "el sobre guarda trips")
	_check(String(shell.get("current_town", "")) != "",
			"el sobre guarda el pueblo donde acampa")
	var loaded: Dictionary = RUN.load_run(MAIN)
	_check(bool(loaded.get("ok", false)), "load_run() -> ok")
	var run2 = loaded.get("run")
	var fighter2 = run2.p1()
	_check(PROG.level_of(run2, fighter2, "attack") == attack_level,
			"el nivel de attack vuelve igual")
	_check(PROG.level_of(run2, fighter2, "blunt") == blunt_level,
			"el nivel de blunt vuelve igual")
	_check(is_equal_approx(PROG.xp_of(run2, fighter2, "attack"), xp_attack),
			"el XP acumulado vuelve exacto")
	_check(fighter2.skills.get("attack", 0.0) == float(attack_level),
			"el Fighter cargado trae el nivel progresado")
	_check(fighter2.effective_skill("attack") >= float(attack_level),
			"effective_skill usa el nivel cargado")
	# Doble pasada: guardar lo cargado otro día no cambia nada.
	var second: Dictionary = run2.save(SECOND)
	_check(bool(second.get("ok", false)), "segundo save() -> ok")
	var loaded2: Dictionary = RUN.load_run(SECOND)
	_check(bool(loaded2.get("ok", false)), "segundo load_run() -> ok")
	_check(PROG.level_of(loaded2.get("run"), loaded2.get("run").p1(), "attack")
			== attack_level, "el nivel sobrevive a la doble pasada")
	_check(int((_read_json(SECOND) as Dictionary).get("trips", -1)) == 0,
			"trips también sobrevive")


func _test_old_save_without_skills() -> void:
	print("\n-- compatibilidad: run_v1 anterior SIN bloque skills --")
	var run = RUN.create("chatarrero", 55)
	var p1 = run.p1()
	var preset_attack := float(p1.skill("attack"))
	var saved: Dictionary = run.save(OLD)
	_check(bool(saved.get("ok", false)), "partida guardada")
	var shell := _read_json(OLD)
	# Se simula el sobre de antes del carril BU: sin skills ni claves de viaje.
	for entry in shell.get("roster", []):
		(entry as Dictionary).erase("skills")
	shell.erase("home_town")
	shell.erase("current_town")
	shell.erase("trips")
	shell.erase("last_travel")
	shell.erase("pending_encounter")
	_write(OLD, JSON.stringify(shell, "\t"))
	var loaded: Dictionary = RUN.load_run(OLD)
	_check(bool(loaded.get("ok", false)),
			"un guardado anterior al carril carga sin migración")
	var old_run = loaded.get("run")
	_check(PROG.level_of(old_run, old_run.p1(), "attack") == int(preset_attack),
			"sin bloque skills manda la plantilla del preset")
	_check(String(old_run.home_town) == RUN.HOME_TOWN,
			"sin home_town se usa el ancla de La Pausa")
	_check(int(old_run.trips) == 0, "sin trips se arranca en 0")
	_check((old_run.last_travel as Dictionary).is_empty(),
			"sin last_travel queda vacío")
	_check((old_run.pending_encounter as Dictionary).is_empty(),
			"sin pending_encounter no hay pelea pendiente")
	# Y se puede seguir progresando sobre ese guardado.
	var gained: Dictionary = PROG.award(old_run, old_run.p1(), "swing")
	_check(bool(gained.get("ok", false)), "el guardado viejo progresa al usarlo")


func _test_corrupt_blocks() -> void:
	print("\n-- bloques skills corruptos --")
	var run = RUN.create("deudor", 9)
	PROG.award(run, run.p1(), "swing")
	run.save(CORRUPT)
	var shell := _read_json(CORRUPT)

	var bad_type := shell.duplicate(true)
	bad_type["roster"][0]["skills"] = "no soy un objeto"
	_write(CORRUPT, JSON.stringify(bad_type, "\t"))
	var res_type: Dictionary = RUN.load_run(CORRUPT)
	_check(not bool(res_type.get("ok", true)) and
			String(res_type.get("error", "")) == "roster",
			"skills que no es objeto -> error de roster")

	var negative := shell.duplicate(true)
	negative["roster"][0]["skills"] = {"attack": -5.0}
	_write(CORRUPT, JSON.stringify(negative, "\t"))
	var res_neg: Dictionary = RUN.load_run(CORRUPT)
	_check(not bool(res_neg.get("ok", true)), "XP negativo -> no carga")

	var bad_trips := shell.duplicate(true)
	bad_trips["trips"] = -3
	_write(CORRUPT, JSON.stringify(bad_trips, "\t"))
	var res_trips: Dictionary = RUN.load_run(CORRUPT)
	_check(not bool(res_trips.get("ok", true)) and
			String(res_trips.get("error", "")) == "viaje",
			"trips negativo -> error de viaje")

	var unknown := shell.duplicate(true)
	unknown["roster"][0]["skills"]["skill_inventada"] = 10.0
	_write(CORRUPT, JSON.stringify(unknown, "\t"))
	var res_unknown: Dictionary = RUN.load_run(CORRUPT)
	_check(bool(res_unknown.get("ok", false)),
			"una skill desconocida no rompe la carga")
	_check((res_unknown.get("warnings", []) as Array).size() > 0,
			"la skill desconocida se avisa en warnings")
	_check(PROG.apply_levels({"skills": {"attack": 0.0, "nope": 99.0}},
			RUN.create("sin_nada", 1).p1()) == 1,
			"apply_levels solo aplica skills conocidas")


# --- utilidades ---------------------------------------------------------------

func _check(ok: bool, label: String) -> void:
	checks += 1
	if ok:
		print("  [OK] " + label)
	else:
		failures += 1
		print("  [FALLO] " + label)


func _read_json(path: String) -> Dictionary:
	var raw := FileAccess.get_file_as_string(path)
	var parsed = JSON.parse_string(raw)
	return parsed if parsed is Dictionary else {}


func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		_fail_write(path)
		return
	file.store_string(text)
	file.close()


func _fail_write(path: String) -> void:
	failures += 1
	checks += 1
	print("  [FALLO] no se pudo escribir " + path)


func _cleanup() -> void:
	for path in PATHS:
		RUN.clear(String(path))
