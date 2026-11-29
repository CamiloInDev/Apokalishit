extends SceneTree
## Suite 9: tecnicas de mods jugables (game/data/combat_mods.json).
##
##   godot --headless --path game -s scripts/test_combat_mods.gd
##
## Comprueba que el volcado del exportador es consumible por el M0:
##   - cargan las 38 tecnicas de Nitoryu, ids unicos y disjuntos de combat.json
##   - combat.json sigue intacto (44 tecnicas, sin campos de mod)
##   - fases dentro del playback y monotonas (con la excepcion medida de
##     `nitoryu_three_cuts`, cuyo amago cae DESPUES del primer impacto)
##   - `AttackTimeline` se construye y se recorre entera en las 38: dispara
##     `combo_hits` impactos y termina en DONE
##   - el filtro por arma del selector no se rompe: las tecnicas heredan
##     `katanas` (campo asumido, declarado en `derived`) y no aparecen para
##     otra arma

const TL := preload("res://scripts/attack_timeline.gd")
const DATA := preload("res://scripts/combat_data.gd")
const SEL := preload("res://scripts/technique_selector.gd")

const MODS_PATH := "res://data/combat_mods.json"
const MOD_NITORYU := "3812165089"
const NITORYU_TECHS := 38
const BASE_TECHS := 44
const STEP := 1.0 / 240.0
const TOL := 1.5 / 240.0

## Animaciones de la base medidas: son las unicas con `playback_s` calculable.
const BASE_ANIMATIONS := [
	"chop left", "chop down", "chop down static", "downward combo",
	"bigchopv2", "flyknee", "ma chudan", "ma 2strike",
]

var failures := 0
var mods: Array
var base: Array


func _initialize() -> void:
	print("== tecnicas de mods ==")
	mods = DATA.load_all(MODS_PATH)
	base = DATA.load_all()
	if mods.is_empty():
		_fail("no carga combat_mods.json (lanza scripts/export_combat_mods.py)")
		quit(1)
		return
	if base.is_empty():
		_fail("no carga combat.json")
		quit(1)
		return

	_test_counts()
	_test_ids()
	_test_base_untouched()
	_test_phases()
	_test_timeline()
	_test_selector()

	if failures == 0:
		print("\n== MODS OK ==")
	else:
		print("\n== FALLOS MODS: %d ==" % failures)
	quit(0 if failures == 0 else 1)


func _test_counts() -> void:
	print("\n-- inventario --")
	var nitoryu := mods.filter(func(t): return t.get("source_mod", "") == MOD_NITORYU)
	_check(mods.size() >= NITORYU_TECHS,
			"al menos %d tecnicas de mods (%d)" % [NITORYU_TECHS, mods.size()])
	_check(nitoryu.size() == NITORYU_TECHS,
			"Nitoryu aporta %d tecnicas (%d)" % [NITORYU_TECHS, nitoryu.size()])

	var kinds := {}
	var combos := {}
	for t in mods:
		var k: String = t.get("kind", "?")
		kinds[k] = kinds.get(k, 0) + 1
		var c: int = int(t.get("combo_hits", 1))
		combos[c] = combos.get(c, 0) + 1
	print("  kind=%s  combos=%s" % [kinds, combos])
	_check(kinds.get("attack", 0) == nitoryu.size(),
			"las 38 son de ataque (ninguna de bloqueo)")
	_check(combos.get(1, 0) + combos.get(2, 0) == mods.size(),
			"combo_hits solo 1 o 2 en todas")

	var derived_weapons := 0
	for t in mods:
		if Dictionary(t.get("derived", {})).has("weapons"):
			derived_weapons += 1
	_check(derived_weapons == nitoryu.size(),
			"las 38 declaran el arma asumida en `derived` (%d)" % derived_weapons)


func _test_ids() -> void:
	print("\n-- ids --")
	var seen := {}
	var repeated := 0
	var bad_slug := 0
	for t in mods:
		var id: String = t.get("id", "")
		if seen.has(id):
			repeated += 1
		seen[id] = true
		if not _is_slug(id):
			bad_slug += 1
	_check(repeated == 0, "ids unicos (%d repetidos)" % repeated)
	_check(bad_slug == 0, "ids en slug (%d fuera de formato)" % bad_slug)

	var clash := 0
	var base_ids := {}
	for t in base:
		base_ids[t.get("id", "")] = true
	for t in mods:
		if base_ids.has(t.get("id", "")):
			clash += 1
			print("  choca: %s" % t.get("id", ""))
	_check(clash == 0, "ningun id choca con combat.json (%d)" % clash)

	var no_source := mods.filter(func(t): return String(t.get("source_mod", "")).is_empty())
	_check(no_source.is_empty(), "todas declaran source_mod")


func _test_base_untouched() -> void:
	print("\n-- combat.json intacto --")
	_check(base.size() == BASE_TECHS,
			"la base sigue con %d tecnicas (%d)" % [BASE_TECHS, base.size()])
	var leaked := 0
	for t in base:
		if t.has("source_mod") or t.has("derived"):
			leaked += 1
	_check(leaked == 0, "ninguna tecnica de la base lleva source_mod/derived")
	var f := FileAccess.open("res://data/combat.json", FileAccess.READ)
	var raw := f.get_as_text() if f != null else ""
	if f != null:
		f.close()
	_check(not raw.contains("source_mod"),
			"el texto de combat.json no menciona source_mod")


func _test_phases() -> void:
	print("\n-- fases --")
	var bad_bounds := []
	var bad_anim := []
	var bad_power := []
	var bad_chance := []
	var bad_events := []
	var early_impact := []
	for t in mods:
		var id: String = t.get("id", "?")
		var p: Dictionary = t.get("phases", {})
		var playback := float(t.get("playback_s", 0.0))
		var hesitate := float(p.get("hesitate_s", 0.0))
		var impact := float(p.get("impact_s", 0.0))
		var impact2 := float(p.get("impact2_s", 0.0))
		var clash := float(p.get("clash_s", 0.0))
		var cancel := float(p.get("cancel_after_s", 0.0))

		if playback <= 0.0 \
				or hesitate < 0.0 or hesitate > playback \
				or impact > playback + TOL or impact2 < impact - TOL \
				or impact2 > playback + TOL or clash < 0.0 or clash > impact + TOL \
				or cancel < 0.0 or cancel > playback + TOL:
			bad_bounds.append(id)
		if impact < hesitate - TOL:
			early_impact.append(id)
		if not BASE_ANIMATIONS.has(t.get("animation", "")):
			bad_anim.append(id)
		var power: Array = t.get("power", [])
		if power.size() != 2 or int(power[0]) < 0 or int(power[0]) > 100 \
				or int(power[1]) < 0 or int(power[1]) > 100:
			bad_power.append(id)
		var chance := float(t.get("chance", 0.0))
		if chance <= 0.0 or chance > 10.0:
			bad_chance.append(id)
		for ev in t.get("events", []):
			var time_s := float(ev.get("time_s", -1.0))
			var pct := float(ev.get("pct", -1.0))
			if time_s < 0.0 or time_s > playback + TOL or pct <= 0.0 or pct > 100.0 \
					or String(ev.get("name", "")).is_empty():
				bad_events.append(id)

	_check(bad_bounds.is_empty(), "fases dentro del playback y monotonas: %s"
			% ("todas" if bad_bounds.is_empty() else ", ".join(bad_bounds)))
	_check(bad_anim.is_empty(), "animation de la base medida: %s"
			% ("todas" if bad_anim.is_empty() else ", ".join(bad_anim)))
	_check(bad_power.is_empty(), "power en 0..100: %s"
			% ("todas" if bad_power.is_empty() else ", ".join(bad_power)))
	_check(bad_chance.is_empty(), "chance en (0, 10]: %s"
			% ("todas" if bad_chance.is_empty() else ", ".join(bad_chance)))
	_check(bad_events.is_empty(), "eventos dentro del playback: %s"
			% ("todas" if bad_events.is_empty() else ", ".join(bad_events)))

	# Dato del mod, no del exportador: en `Nitoryu three cuts` el amago medido
	# (0.693 s) cae despues del primer impacto (0.659 s). Se fija el hallazgo.
	_check(early_impact.size() == 1 and early_impact[0] == "nitoryu_three_cuts",
			"unica tecnica con amago despues del impacto: %s" % str(early_impact))


func _test_timeline() -> void:
	print("\n-- AttackTimeline sobre las 38 --")
	var built := 0
	var bad_impacts := []
	var bad_finish := []
	var bad_state := []
	var total_impacts := 0
	for t in mods:
		var id: String = t.get("id", "?")
		var tl = TL.new(t)
		if tl == null:
			bad_state.append(id)
			continue
		built += 1

		var impacts := []
		tl.impact.connect(func(i): impacts.append(i))
		tl.start()
		if tl.state != TL.State.WINDUP:
			bad_state.append(id)

		var guard := 0
		while tl.state not in [TL.State.DONE, TL.State.CLASHED] and guard < 100000:
			tl.advance(STEP)
			guard += 1

		var want := mini(int(t.get("combo_hits", 1)), 2)
		if impacts.size() != want:
			bad_impacts.append("%s(%d/%d)" % [id, impacts.size(), want])
		total_impacts += impacts.size()

		var playback := float(t.get("playback_s", 0.0))
		if tl.state != TL.State.DONE or tl.t > playback + TOL:
			bad_finish.append("%s(%.3f/%.3f)" % [id, tl.t, playback])

	_check(built == mods.size(),
			"AttackTimeline se construye para las %d (%d)" % [mods.size(), built])
	_check(bad_state.is_empty(), "todas arrancan en WINDUP: %s"
			% ("todas" if bad_state.is_empty() else ", ".join(bad_state)))
	_check(bad_impacts.is_empty(), "impactos = combo_hits (2 como maximo): %s"
			% ("todas" if bad_impacts.is_empty() else ", ".join(bad_impacts)))
	_check(bad_finish.is_empty(), "todas terminan en DONE dentro del playback: %s"
			% ("todas" if bad_finish.is_empty() else ", ".join(bad_finish)))
	print("  impactos disparados en total: %d" % total_impacts)

	# el selector de la base lee los mismos campos: la tecnica se puede elegir
	var one: Dictionary = DATA.by_id(mods, "nitoryu_big_chop")
	_check(not one.is_empty(), "by_id encuentra nitoryu_big_chop")
	if not one.is_empty():
		_check(absf(float(one.playback_s) - 2.179) <= 0.01,
				"nitoryu_big_chop: playback 2.179 s (%.3f)" % float(one.playback_s))
		_check(float(one.phases.impact_s) >= float(one.phases.hesitate_s),
				"nitoryu_big_chop: el impacto cae tras el amago")


func _test_selector() -> void:
	print("\n-- selector: el filtro por arma sigue mandando --")
	var all_katana := true
	var missing := 0
	for t in mods:
		var lo := float(t.get("min_skill", -100.0))
		var hi := float(t.get("max_skill", 999.0))
		var skill := clampf((lo + hi) * 0.5, lo, hi)
		var sel := SEL.new([t], 1)
		var cands := sel.candidates("katanas", 0.0, skill)
		if cands.is_empty():
			missing += 1
		if not Array(t.get("weapons", [])).has("katanas"):
			all_katana = false
	_check(missing == 0, "cada tecnica se ofrece con katanas y su skill (%d fuera)" % missing)
	_check(all_katana, "todas declaran katanas (arma asumida, ver `derived`)")

	var sel2 := SEL.new(mods, 7)
	var pole := sel2.candidates("polearm", 0.0, 100.0)
	_check(pole.is_empty(), "con polearm no aparece ninguna tecnica de mod (%d)" % pole.size())
	var heavy := sel2.candidates("heavy", 0.0, 100.0)
	_check(heavy.is_empty(), "con heavy tampoco (%d)" % heavy.size())

	var kat := sel2.candidates("katanas", 0.0, 75.0)
	print("  candidatas con katanas y skill 75: %d de %d" % [kat.size(), mods.size()])
	_check(kat.size() > 0 and kat.size() < mods.size(),
			"el filtro por skill recorta candidatas (no las deja todas)")
	var no_kat := kat.filter(func(t): return not Array(t.get("weapons", [])).has("katanas"))
	_check(no_kat.is_empty(), "todas las candidatas son de katanas")


func _is_slug(s: String) -> bool:
	if s.is_empty() or s.begins_with("_") or s.ends_with("_"):
		return false
	for i in s.length():
		var c := s[i]
		var ok := (c >= "a" and c <= "z") or (c >= "0" and c <= "9") or c == "_"
		if not ok:
			return false
	return true


func _check(cond: bool, label: String) -> void:
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func _fail(label: String) -> void:
	print("  [XX] " + label)
	failures += 1
