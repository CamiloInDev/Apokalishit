extends Node3D
## Test A/B CIEGO de M0 (criterio de salida).
##
##   re game -Play -AB
##
## Compara, sin decir cual es cual, dos versiones del MISMO clip de golpe:
##
##   measured  el clip retimeado a los tiempos medidos de Kenshi
##             (0 -> hesitate_s -> impact_s -> playback_s)
##   uniform   el mismo clip con las mismas poses repartidas por igual
##             (0 -> 33% -> 66% -> 100% de la duracion): el control
##
## El clip lo elige `ClipSelector` por tecnica: los cortes laterales/cruzados
## usan `clip_lateral.gd` y el resto `bone_clip.gd`. El par comparado es SIEMPRE
## del mismo clip (medido vs uniforme de ese clip); la columna `clip` del CSV y
## el HUD anotan cual es, para poder separar los votos por plano de golpe.
##
## DISENO CONTRA SESGOS (v2)
## -------------------------
## 1. La ETIQUETA (A/B) y el ORDEN de presentacion son independientes: en unos
##    intentos se ve A primero y en otros B primero. Asi "elegir siempre el
##    segundo" no se disfraza de preferencia por una variante.
## 2. Hay una salida honesta: 4 = "eran iguales". Si el que mira no distingue,
##    se registra como tal y no se le fuerza a votar.
## 3. Los pares IDENTICOS (cuando el retime medido ya es uniforme) se excluyen
##    por defecto con `--controls`; antes gastaban intentos y ensuciaban el
##    analisis.
## 4. `--rounds=N` repite la lista N veces (cada ronda barajada) para tener
##    potencia estadistica sin aburrir con la misma tecnica seguida.
## 5. `--mods` suma las tecnicas de `combat_mods.json` (38 de Nitoryu, 12 de
##    ellas laterales). Sin el flag la cola es solo la base, como siempre.
##
## El orden real queda en el CSV, nunca en pantalla. Si `measured` no gana, el
## feel no es Kenshi y hay que ajustar con datos, no a ojo.
##
## Controles:  1 = gano A   2 = gano B   3 = empate   4 = eran iguales
##             R = repetir   ESC = terminar

const DATA := preload("res://scripts/combat_data.gd")
const CS := preload("res://scripts/clip_selector.gd")
const RT := preload("res://scripts/retiming.gd")

const MODEL_PATH := "res://assets/models/m0_mannequin.glb"
const MODS_PATH := "res://data/combat_mods.json"
const OUT_PATH := "res://data/ab_results.csv"
const START_DELAY := 0.5
const GAP := 0.45

## `--auto` elige al azar sin teclas (verifica el arnes en headless).
## `--trials=N` limita los intentos; `--rounds=N` repite la lista.
## `--all` incluye tecnicas de cualquier arma; `--controls` incluye los pares
## identicos (por defecto se excluyen); `--mods` suma `combat_mods.json`.
var auto := false
var max_trials := 0
var rounds := 1
var all_weapons := false
var include_controls := false
var include_mods := false

enum State { START, PLAY_FIRST, GAP, PLAY_SECOND, WAIT, DONE }

var techs: Array = []
var queue: Array = []
var trial := 0
var state := State.START
var state_t := 0.0
var rows: Array = []

var model_root: Node3D
var sk: Skeleton3D
var skel_path := ""
var ap: AnimationPlayer
var hud: Label

var cur: Dictionary = {}
## Clip de cada etiqueta: anim_a se reproduce cuando se muestra "A".
var anim_a: Animation
var anim_b: Animation
## Clip que toca en cada mitad del intento (puede ser A o B primero).
var anim_first: Animation
var anim_second: Animation
var label_first := "A"
var label_second := "B"
## Para "R": se repite la asignacion y el orden del intento anterior.
var pending_variant_a := ""
var pending_first := ""


func _ready() -> void:
	auto = OS.get_cmdline_user_args().has("--auto")
	all_weapons = OS.get_cmdline_user_args().has("--all")
	include_controls = OS.get_cmdline_user_args().has("--controls")
	include_mods = OS.get_cmdline_user_args().has("--mods")
	for a in OS.get_cmdline_user_args():
		var arg := String(a)
		if arg.begins_with("--trials="):
			max_trials = maxi(0, int(arg.split("=", true, 1)[1]))
		elif arg.begins_with("--rounds="):
			rounds = maxi(1, int(arg.split("=", true, 1)[1]))
	_build_scene()
	var base := _collect_attacks(include_mods).filter(_wanted)
	if base.is_empty():
		push_error("ab_test: no hay tecnicas validas en combat.json" \
				+ (" + combat_mods.json" if include_mods else ""))
		get_tree().quit(1)
		return
	queue = []
	for i in rounds:
		var one := base.duplicate()
		one.shuffle()
		queue.append_array(one)
	if max_trials > 0 and queue.size() > max_trials:
		queue = queue.slice(0, max_trials)
	print("[ab] %d intentos (%d tecnicas x %d rondas)%s%s%s%s" % [
		queue.size(), base.size(), rounds,
		"" if all_weapons else " (katanas)",
		"" if include_controls else " (sin pares identicos)",
		"" if max_trials == 0 else " (limite %d)" % max_trials,
		"" if not include_mods else " (+mods)",
	])
	var lat := 0
	for t in queue:
		if CS.is_lateral(t):
			lat += 1
	print("[ab] clips en la cola: %d sagital / %d lateral" % [queue.size() - lat, lat])
	_begin_trial()


## Tecnicas candidatas: ataques con fases y duracion. Con `--mods` se suman las
## de `combat_mods.json` (38 de Nitoryu) sin duplicar ids; sin el flag es
## exactamente la base de siempre.
func _collect_attacks(with_mods: bool) -> Array:
	var all: Array = DATA.attacks(DATA.load_all())
	if with_mods:
		all.append_array(DATA.attacks(DATA.load_all(MODS_PATH)))
	var seen := {}
	var out := []
	for t in all:
		var id := String(t.get("id", ""))
		if seen.has(id):
			continue
		seen[id] = true
		out.append(t)
	return out


## Tecnicas que el clip de hueso puede representar: ataque, con fases y
## duracion medidas; por defecto katanas y sin pares identicos.
func _wanted(t: Dictionary) -> bool:
	if not (t.has("phases") and t.has("playback_s")):
		return false
	if not all_weapons:
		var w = t.get("weapons", [])
		if not (w is Array and w.has("katanas")):
			return false
	if not include_controls and _same_timing_tech(t):
		return false
	return true


func _build_scene() -> void:
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-50, -25, 0)
	light.light_energy = 1.3
	add_child(light)

	var ground := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(24, 0.2, 24)
	ground.mesh = box
	ground.position = Vector3(0, -0.1, 0)
	add_child(ground)

	var cam := Camera3D.new()
	cam.position = Vector3(3.4, 1.55, 0.9)
	add_child(cam)
	cam.look_at(Vector3(0, 1.05, 0))
	cam.make_current()

	var scene: PackedScene = load(MODEL_PATH)
	model_root = scene.instantiate()
	add_child(model_root)
	sk = _find_skeleton(model_root)
	skel_path = String(model_root.get_path_to(sk))
	ap = AnimationPlayer.new()
	model_root.add_child(ap)
	ap.add_animation_library("", AnimationLibrary.new())
	ap.get_animation_library("").add_animation("idle", CS.idle_animation(sk, skel_path))
	ap.play("idle")

	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Label.new()
	hud.position = Vector2(20, 16)
	hud.add_theme_font_size_override("font_size", 22)
	layer.add_child(hud)

	var hint := Label.new()
	hint.position = Vector2(20, 130)
	hint.add_theme_font_size_override("font_size", 15)
	hint.text = "Misma animacion, distinto reparto temporal.\n" \
			+ "1 = gano A     2 = gano B     3 = empate     4 = eran iguales\n" \
			+ "R = repetir     ESC = terminar"
	layer.add_child(hint)


func _begin_trial() -> void:
	if trial >= queue.size():
		_finish()
		return
	trial += 1
	cur = queue[trial - 1]

	var measured := CS.build(sk, skel_path, cur)
	var uniform := CS.uniform_variant(measured)
	cur["clip"] = String(measured.get("clip", CS.CLIP_SAGITAL))

	# Etiqueta A/B al azar (no se muestra cual es measured).
	var measured_is_a := randi() % 2 == 0
	if pending_variant_a != "":
		measured_is_a = pending_variant_a == "measured"
		pending_variant_a = ""
	cur["variant_a"] = "measured" if measured_is_a else "uniform"
	cur["variant_b"] = "uniform" if measured_is_a else "measured"
	anim_a = measured.anim if measured_is_a else uniform
	anim_b = uniform if measured_is_a else measured.anim

	# Orden de presentacion INDEPENDIENTE de la etiqueta: a veces A primero,
	# a veces B primero. Con "R" se repite el mismo orden.
	var first_is_a := randi() % 2 == 0
	if pending_first != "":
		first_is_a = pending_first == "A"
		pending_first = ""
	cur["present_first"] = "A" if first_is_a else "B"
	if first_is_a:
		anim_first = anim_a
		anim_second = anim_b
		label_first = "A"
		label_second = "B"
	else:
		anim_first = anim_b
		anim_second = anim_a
		label_first = "B"
		label_second = "A"

	state = State.START
	state_t = 0.0
	_play(null)
	hud.text = "Intento %d/%d  |  %s [%s]\npreparando..." % [
		trial, queue.size(), cur.get("id", "?"), cur.get("clip", "")]


## El control vive en `BoneClip`/`ClipLateral` para poder testearlo sin abrir
## la escena; el selector despacha al que construyo el clip.
func _play(a: Animation) -> void:
	if a == null:
		ap.play("idle")
		return
	if not ap.has_animation_library(""):
		ap.add_animation_library("", AnimationLibrary.new())
	var lib := ap.get_animation_library("")
	if lib.has_animation("clip"):
		lib.remove_animation("clip")
	lib.add_animation("clip", a)
	ap.play("clip")
	ap.seek(0.0, true)


func _process(delta: float) -> void:
	state_t += delta
	match state:
		State.START:
			if state_t >= START_DELAY:
				state = State.PLAY_FIRST
				state_t = 0.0
				_play(anim_first)
				hud.text = "Intento %d/%d  |  %s [%s]\n>>> %s <<<" % [
					trial, queue.size(), cur.get("id", "?"), cur.get("clip", ""),
					label_first]
		State.PLAY_FIRST:
			_seek(anim_first, state_t)
			if state_t >= anim_first.length + GAP:
				state = State.GAP
				state_t = 0.0
				ap.play("idle")
		State.GAP:
			if state_t >= GAP:
				state = State.PLAY_SECOND
				state_t = 0.0
				_play(anim_second)
				hud.text = "Intento %d/%d  |  %s [%s]\n>>> %s <<<" % [
					trial, queue.size(), cur.get("id", "?"), cur.get("clip", ""),
					label_second]
		State.PLAY_SECOND:
			_seek(anim_second, state_t)
			if state_t >= anim_second.length + GAP:
				state = State.WAIT
				state_t = 0.0
				ap.play("idle")
				hud.text = "Intento %d/%d  |  %s [%s]\n¿Se sintieron distintos?  1=A  2=B  3=empate  4=eran iguales  R=repetir" % [
					trial, queue.size(), cur.get("id", "?"), cur.get("clip", "")]
		State.WAIT:
			if auto and state_t >= 0.25:
				_record([1, 2, 3, 4][randi() % 4])


func _seek(a: Animation, t: float) -> void:
	ap.seek(minf(t, a.length), true)


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var k: int = (event as InputEventKey).keycode
	if k == KEY_ESCAPE:
		_finish()
		return
	if state == State.WAIT:
		match k:
			KEY_1:
				_record(1)
			KEY_2:
				_record(2)
			KEY_3:
				_record(3)
			KEY_4:
				_record(4)
			KEY_R:
				pending_variant_a = String(cur.get("variant_a", ""))
				pending_first = String(cur.get("present_first", "A"))
				trial -= 1
				_begin_trial()


func _record(choice: int) -> void:
	var label := "?"
	match choice:
		1: label = "A"
		2: label = "B"
		3: label = "empate"
		4: label = "iguales"
	var picked := ""
	if choice == 1:
		picked = String(cur.get("variant_a", ""))
	elif choice == 2:
		picked = String(cur.get("variant_b", ""))
	var phases: Dictionary = cur.get("phases", {})
	var dur := maxf(float(cur.get("playback_s", 0.0)), 1e-6)
	var hes := float(phases.get("hesitate_s", 0.0))
	var imp := float(phases.get("impact_s", 0.0))
	rows.append({
		"trial": trial,
		"tech": String(cur.get("id", "")),
		"choice": label,
		"winner": picked,
		"order": "A=%s;B=%s" % [cur.get("variant_a", ""), cur.get("variant_b", "")],
		"present_first": String(cur.get("present_first", "")),
		"chose_side": _chose_side(choice),
		"same_perceived": 1 if choice == 4 else 0,
		"hesitate_s": hes,
		"impact_s": imp,
		"playback_s": float(cur.get("playback_s", 0.0)),
		"hesitate_frac": hes / dur,
		"impact_frac": imp / dur,
		"same_timing": _same_timing(hes / dur, imp / dur, dur, imp),
		"clip": String(cur.get("clip", "")),
	})
	print("[ab] intento %d %s -> %s (%s)" % [trial, cur.get("id", "?"), label, picked])
	_begin_trial()


## "primero"/"segundo" para detectar sesgo de posicion; "" si no eligio lado.
func _chose_side(choice: int) -> String:
	if choice != 1 and choice != 2:
		return ""
	var picked_label := "A" if choice == 1 else "B"
	return "primero" if picked_label == String(cur.get("present_first", "")) else "segundo"


## `true` cuando el mapa de tiempos medido coincide con el uniforme.
func _same_timing_tech(t: Dictionary) -> bool:
	var p: Dictionary = t.get("phases", {})
	var dur := maxf(float(t.get("playback_s", 0.0)), 1e-6)
	return _same_timing(float(p.get("hesitate_s", 0.0)) / dur,
			float(p.get("impact_s", 0.0)) / dur, dur, float(p.get("impact_s", 0.0)))


func _same_timing(hes_frac: float, imp_frac: float, dur: float, impact_s: float) -> bool:
	var has_recovery := dur > impact_s + 0.001
	if has_recovery:
		return absf(hes_frac - 1.0 / 3.0) < 0.02 and absf(imp_frac - 2.0 / 3.0) < 0.02
	return absf(hes_frac - 0.5) < 0.02


func _finish() -> void:
	if state == State.DONE:
		return
	state = State.DONE
	_write_csv()
	var measured := 0
	var uniform := 0
	var ties := 0
	var same := 0
	var first := 0
	var second := 0
	for r in rows:
		if r.winner == "measured":
			measured += 1
		elif r.winner == "uniform":
			uniform += 1
		else:
			ties += 1
		if int(r.same_perceived) == 1:
			same += 1
		if r.chose_side == "primero":
			first += 1
		elif r.chose_side == "segundo":
			second += 1
	print("\n== AB CIEGO: %d intentos ==" % rows.size())
	print("  measured (tiempos Kenshi): %d" % measured)
	print("  uniform  (control)       : %d" % uniform)
	print("  empates / iguales        : %d / %d" % [ties, same])
	print("  eligio primero/segundo   : %d / %d  (si uno domina, hay sesgo)" % [first, second])
	print("  resultados: " + ProjectSettings.globalize_path(OUT_PATH))
	hud.text = "FIN  measured=%d  uniform=%d  iguales=%d" % [measured, uniform, same]
	await get_tree().create_timer(2.0).timeout
	get_tree().quit(0)


func _write_csv() -> void:
	var f := FileAccess.open(OUT_PATH, FileAccess.WRITE)
	if f == null:
		push_error("ab_test: no pude escribir " + OUT_PATH)
		return
	f.store_line("trial,tech,choice,winner,order,present_first,chose_side,same_perceived,"
			+ "hesitate_s,impact_s,playback_s,hesitate_frac,impact_frac,same_timing,clip")
	for r in rows:
		f.store_line("%d,%s,%s,%s,%s,%s,%s,%d,%.4f,%.4f,%.4f,%.4f,%.4f,%s,%s" % [
			r.trial, r.tech, r.choice, r.winner, r.order, r.present_first,
			r.chose_side, int(r.same_perceived),
			r.hesitate_s, r.impact_s, r.playback_s,
			r.hesitate_frac, r.impact_frac,
			"1" if bool(r.same_timing) else "0", r.clip])


func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node
	for c in node.get_children():
		var hit := _find_skeleton(c)
		if hit != null:
			return hit
	return null
