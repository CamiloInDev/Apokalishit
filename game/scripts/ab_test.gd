extends Node3D
## Test A/B CIEGO de M0 (criterio de salida).
##
##   re game -Play -AB
##
## Compara, sin decir cual es cual, dos versiones del MISMO clip de golpe:
##
##   measured  el clip retimeado a los tiempos medidos de Kenshi
##             (0 -> hesitate_s -> impact_s -> playback_s)
##   uniform   el mismo clip con las 4 poses repartidas por igual
##             (0 -> 33% -> 66% -> 100% de la duracion): el control
##
## A y B se asignan al azar en cada intento. El orden queda en el CSV, no en
## pantalla: el que mira solo ve "A" y "B". Si `measured` no gana, el feel no es
## Kenshi y hay que ajustar con datos, no a ojo.
##
## Controles:  1 = gano A   2 = gano B   3 = igual   R = repetir   ESC = salir

const DATA := preload("res://scripts/combat_data.gd")
const BC := preload("res://scripts/bone_clip.gd")
const RT := preload("res://scripts/retiming.gd")

const MODEL_PATH := "res://assets/models/m0_mannequin.glb"
const OUT_PATH := "res://data/ab_results.csv"
const START_DELAY := 0.6
const GAP := 0.45

## `godot ... scenes/ab_test.tscn -- --auto` elige al azar sin teclas: sirve
## para verificar el arnes (CSV incluido) en headless. `--trials=3` limita los
## intentos (smoke test) y `--all` incluye tecnicas de cualquier arma, no solo
## katanas (el maniqui M0 empuña una katana).
var auto := false
var max_trials := 0
var all_weapons := false

enum State { START, PLAY_A, GAP_AB, PLAY_B, WAIT, DONE }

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
var anim_a: Animation
var anim_b: Animation
var anim: Animation
## Orden forzado por "R": se fija el mismo "A" del intento repetido.
var pending_variant_a := ""


func _ready() -> void:
	auto = OS.get_cmdline_user_args().has("--auto")
	all_weapons = OS.get_cmdline_user_args().has("--all")
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--trials="):
			max_trials = maxi(0, int(String(a).split("=", true, 1)[1]))
	_build_scene()
	var all := DATA.attacks(DATA.load_all())
	queue = all.filter(_wanted)
	queue.shuffle()
	if max_trials > 0 and queue.size() > max_trials:
		queue = queue.slice(0, max_trials)
	if queue.is_empty():
		push_error("ab_test: no hay tecnicas de ataque en combat.json")
		get_tree().quit(1)
		return
	print("[ab] %d tecnicas%s%s" % [
		queue.size(),
		"" if all_weapons else " (katanas)",
		"" if max_trials == 0 else " (limite %d)" % max_trials,
	])
	_begin_trial()


## Solo tecnicas que el clip de hueso puede representar: ataque, con fases y
## duracion medidas. Por defecto, las que se juegan con katana (el arma del
## maniqui y la que usa la arena con `selector.pick("katanas", ...)`).
func _wanted(t: Dictionary) -> bool:
	if not (t.has("phases") and t.has("playback_s")):
		return false
	if all_weapons:
		return true
	var w = t.get("weapons", [])
	return w is Array and w.has("katanas")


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
	ap.get_animation_library("").add_animation("idle", BC.rest_animation(sk, skel_path))
	ap.play("idle")

	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Label.new()
	hud.position = Vector2(20, 16)
	hud.add_theme_font_size_override("font_size", 22)
	layer.add_child(hud)

	var hint := Label.new()
	hint.position = Vector2(20, 120)
	hint.add_theme_font_size_override("font_size", 15)
	hint.text = "1 = gano A     2 = gano B     3 = igual     R = repetir     ESC = terminar"
	layer.add_child(hint)


func _begin_trial() -> void:
	if trial >= queue.size():
		_finish()
		return
	trial += 1
	cur = queue[trial - 1]

	var measured := BC.build(sk, skel_path, cur)
	anim_a = measured.anim
	anim_b = BC.uniform_variant(measured)

	# orden al azar: quien es "A" se decide aqui y no se muestra.
	# Con "R" se repite el MISMO orden (si no, el intento repetido cambia).
	var measured_is_a := randi() % 2 == 0
	if pending_variant_a != "":
		measured_is_a = pending_variant_a == "measured"
		pending_variant_a = ""
	cur["variant_a"] = "measured" if measured_is_a else "uniform"
	cur["variant_b"] = "uniform" if measured_is_a else "measured"
	anim = null
	state = State.START
	state_t = 0.0
	_play(null)
	hud.text = "Intento %d/%d  |  %s\npreparando..." % [trial, queue.size(), cur.get("id", "?")]


## El control vive en BoneClip para poder testearlo sin abrir la escena.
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
				state = State.PLAY_A
				state_t = 0.0
				_play(anim_a)
				hud.text = "Intento %d/%d  |  %s\nA" % [trial, queue.size(), cur.get("id", "?")]
		State.PLAY_A:
			_seek(anim_a, state_t)
			if state_t >= anim_a.length + GAP:
				state = State.GAP_AB
				state_t = 0.0
				ap.play("idle")
		State.GAP_AB:
			if state_t >= GAP:
				state = State.PLAY_B
				state_t = 0.0
				_play(anim_b)
				hud.text = "Intento %d/%d  |  %s\nB" % [trial, queue.size(), cur.get("id", "?")]
		State.PLAY_B:
			_seek(anim_b, state_t)
			if state_t >= anim_b.length + GAP:
				state = State.WAIT
				state_t = 0.0
				ap.play("idle")
				hud.text = "Intento %d/%d  |  %s\n¿Cual se sintio mas Kenshi?  1=A  2=B  3=igual  R=repetir" % [
					trial, queue.size(), cur.get("id", "?")]
		State.WAIT:
			if auto and state_t >= 0.25:
				_record([1, 2, 3][randi() % 3], "auto")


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
				_record(1, "A")
			KEY_2:
				_record(2, "B")
			KEY_3:
				_record(3, "empate")
			KEY_R:
				pending_variant_a = String(cur.get("variant_a", ""))
				trial -= 1
				_begin_trial()


func _record(choice: int, label: String) -> void:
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
		"hesitate_s": hes,
		"impact_s": imp,
		"playback_s": float(cur.get("playback_s", 0.0)),
		"hesitate_frac": hes / dur,
		"impact_frac": imp / dur,
		# true si el retime medido ES el reparto uniforme (el par es identico:
		# sirve para detectar votos al azar; no mide feel)
		"same_timing": _same_timing(hes / dur, imp / dur, dur, imp),
	})
	print("[ab] intento %d %s -> %s (%s)" % [trial, cur.get("id", "?"), label, picked])
	_begin_trial()


## `true` cuando el mapa de tiempos medido coincide con el uniforme: en ese caso
## "measured" y "uniform" son el MISMO clip y el intento no informa del feel.
## 4 marcas (con recuperacion) -> 0 / 1/3 / 2/3 / 1; 3 marcas (termina en el
## impacto) -> 0 / 1/2 / 1.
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
	var controls := 0
	for r in rows:
		if r.winner == "measured":
			measured += 1
		elif r.winner == "uniform":
			uniform += 1
		else:
			ties += 1
		if bool(r.same_timing):
			controls += 1
	print("\n== AB CIEGO: %d intentos ==" % rows.size())
	print("  measured (tiempos Kenshi): %d" % measured)
	print("  uniform  (control)       : %d" % uniform)
	print("  empates                  : %d" % ties)
	print("  pares identicos (control): %d  (sus empates no cuentan como feel)" % controls)
	print("  resultados: " + ProjectSettings.globalize_path(OUT_PATH))
	hud.text = "FIN  measured=%d  uniform=%d  empates=%d" % [measured, uniform, ties]
	await get_tree().create_timer(2.0).timeout
	get_tree().quit(0)


func _write_csv() -> void:
	var f := FileAccess.open(OUT_PATH, FileAccess.WRITE)
	if f == null:
		push_error("ab_test: no pude escribir " + OUT_PATH)
		return
	f.store_line("trial,tech,choice,winner,order,hesitate_s,impact_s,playback_s,hesitate_frac,impact_frac,same_timing")
	for r in rows:
		f.store_line("%d,%s,%s,%s,%s,%.4f,%.4f,%.4f,%.4f,%.4f,%s" % [
			r.trial, r.tech, r.choice, r.winner, r.order,
			r.hesitate_s, r.impact_s, r.playback_s,
			r.hesitate_frac, r.impact_frac,
			"1" if bool(r.same_timing) else "0"])


func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node
	for c in node.get_children():
		var hit := _find_skeleton(c)
		if hit != null:
			return hit
	return null
