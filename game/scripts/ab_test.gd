extends Node3D
## Test A/B CIEGO de M0 (criterio de salida).
##
##   re game -Play -AB            :: votar la base (sagital/descendente)
##   re game -Play -AB --mods     :: sumar Nitoryu (incluye laterales)
##   re game -Play -AB --rounds=3 :: 18 pares decididos con la base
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
## EXPERIENCIA DE USO (lo que ve quien vota)
## -----------------------------------------
##  1. PANTALLA DE INSTRUCCIONES (una sola vez, antes del primer par): que se
##     compara, las teclas y cuantos pares hay. ESPACIO/ENTER la salta; ESC
##     sale. Se oculta en cuanto empieza el par, asi que no tapa la animacion.
##  2. HUD durante el par: "par 3 de 18", barra de progreso, tecnica y forma de
##     golpe, que reproduccion se esta viendo y que teclas valen. NUNCA dice si
##     la que se ve es `measured` o `uniform` (ni antes ni durante el voto).
##  3. RESUMEN FINAL (al votar el ultimo par o con ESC): recuentos, p-valor
##     binomial bilateral (mismas reglas que `scripts/ab_summary.py`: excluye
##     pares identicos y "eran iguales"), frase llana y ruta del CSV. Se queda
##     en pantalla hasta ENTER/ESC (en `--auto` cierra sola a los 2 s).
##  4. Si el filtro deja la cola VACIA se muestra un mensaje con la solucion en
##     vez de una pantalla en negro; ESC cierra.
##
## Controles:  1 = gano A   2 = gano B   3 = empate   4 = eran iguales
##             R = repetir   ESC = terminar
## Ayuda para quien vota: `docs/m0-ab-como-votar.md`.

const DATA := preload("res://scripts/combat_data.gd")
const CS := preload("res://scripts/clip_selector.gd")
const RT := preload("res://scripts/retiming.gd")

const MODEL_PATH := "res://assets/models/m0_mannequin.glb"
const MODS_PATH := "res://data/combat_mods.json"
const OUT_PATH := "res://data/ab_results.csv"
const START_DELAY := 0.5
const GAP := 0.45
## Cuanto se queda el resumen en pantalla cuando corre `--auto` (headless).
const AUTO_SUMMARY_HOLD := 2.0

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

## INTRO: instrucciones antes del primer par. EMPTY: no hay pares que votar.
enum State { INTRO, START, PLAY_FIRST, GAP, PLAY_SECOND, WAIT, DONE, EMPTY }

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
var keys: Label
var progress: ProgressBar
var intro: Control
var intro_label: Label
## `true` hasta que se cierra la pantalla de instrucciones (una vez por sesion).
var intro_pending := false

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
		_show_empty()
		return
	queue = []
	for i in rounds:
		var one := base.duplicate()
		one.shuffle()
		queue.append_array(one)
	if max_trials > 0 and queue.size() > max_trials:
		queue = queue.slice(0, max_trials)
	if queue.is_empty():
		_show_empty()
		return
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
	# La pantalla de instrucciones solo aparece en la sesion con teclado: en
	# `--auto` (headless/CI) no hay nadie que pulse ESPACIO.
	intro_pending = not auto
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
	layer.name = "HUD"
	add_child(layer)

	# Estado del par (arriba a la izquierda): par N de M, tecnica y que se oye.
	hud = Label.new()
	hud.position = Vector2(20, 14)
	hud.size = Vector2(900, 110)
	hud.add_theme_font_size_override("font_size", 22)
	layer.add_child(hud)

	progress = ProgressBar.new()
	progress.position = Vector2(20, 124)
	progress.size = Vector2(320, 10)
	progress.show_percentage = false
	progress.min_value = 0
	progress.max_value = 1
	progress.value = 0
	layer.add_child(progress)

	# Leyenda de teclas (abajo, fuera del centro donde esta el maniqui).
	keys = Label.new()
	keys.anchor_top = 1.0
	keys.anchor_bottom = 1.0
	keys.anchor_right = 1.0
	keys.offset_left = 20
	keys.offset_top = -66
	keys.offset_right = -20
	keys.offset_bottom = -14
	keys.add_theme_font_size_override("font_size", 16)
	keys.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layer.add_child(keys)

	# Capa de instrucciones / resumen final. Se oculta en cuanto empieza el par.
	intro = Control.new()
	intro.name = "Intro"
	layer.add_child(intro)
	intro.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.03, 0.04, 0.92)
	intro.add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	intro_label = Label.new()
	intro.add_child(intro_label)
	intro_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	intro_label.offset_left = 70
	intro_label.offset_top = 50
	intro_label.offset_right = -70
	intro_label.offset_bottom = -50
	intro_label.add_theme_font_size_override("font_size", 22)
	intro_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	intro_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	intro_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro.visible = false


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

	state = State.INTRO if intro_pending else State.START
	state_t = 0.0
	_play(null)
	if state == State.INTRO:
		_show_intro()
	else:
		intro.visible = false
	_refresh()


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
		State.INTRO:
			pass
		State.START:
			if state_t >= START_DELAY:
				state = State.PLAY_FIRST
				state_t = 0.0
				_play(anim_first)
				_refresh()
		State.PLAY_FIRST:
			_seek(anim_first, state_t)
			if state_t >= anim_first.length + GAP:
				state = State.GAP
				state_t = 0.0
				ap.play("idle")
				_refresh()
		State.GAP:
			if state_t >= GAP:
				state = State.PLAY_SECOND
				state_t = 0.0
				_play(anim_second)
				_refresh()
		State.PLAY_SECOND:
			_seek(anim_second, state_t)
			if state_t >= anim_second.length + GAP:
				state = State.WAIT
				state_t = 0.0
				ap.play("idle")
				_refresh()
		State.WAIT:
			if auto and state_t >= 0.25:
				_record([1, 2, 3, 4][randi() % 4])


func _seek(a: Animation, t: float) -> void:
	ap.seek(minf(t, a.length), true)


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var k: int = (event as InputEventKey).keycode
	if state == State.DONE:
		if k == KEY_ESCAPE or k == KEY_ENTER or k == KEY_SPACE or k == KEY_KP_ENTER:
			get_tree().quit(0)
		return
	if k == KEY_ESCAPE:
		_finish()
		return
	if state == State.EMPTY:
		get_tree().quit(1)
		return
	if state == State.INTRO:
		# Solo SPACE/ENTER arrancan (las teclas anunciadas). 1-4 se ignoran
		# para no registrar un voto sin querer al saltar las instrucciones.
		if k == KEY_SPACE or k == KEY_ENTER or k == KEY_KP_ENTER:
			_dismiss_intro()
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
	if state == State.EMPTY:
		get_tree().quit(1)
		return
	state = State.DONE
	state_t = 0.0
	_play(null)
	# El CSV solo se escribe si hubo votos: un ESC nada mas abrir no debe
	# borrar los resultados de una sesion anterior.
	if rows.size() > 0:
		_write_csv()
	var st := _stats(_valid_rows())
	_print_summary(st)
	_show_summary(st)
	if auto:
		await get_tree().create_timer(AUTO_SUMMARY_HOLD).timeout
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


# --------------------------------------------------------------- UX / HUD ----
# Nada de esta seccion escribe en el CSV ni altera el reparto: solo texto.

## Fija el texto del HUD y la leyenda de teclas segun el estado del par.
func _refresh() -> void:
	if hud == null:
		return
	progress.max_value = float(maxi(queue.size(), 1))
	progress.value = float(clampi(trial - 1, 0, queue.size()))
	hud.text = "Test A/B ciego  ·  par %d de %d\nTecnica: %s  ·  forma de golpe: %s\n%s" % [
		trial, queue.size(), String(cur.get("id", "?")), String(cur.get("clip", "")),
		_status_line(),
	]
	keys.text = _keys_line()


func _status_line() -> String:
	match state:
		State.INTRO:
			return "Lee las instrucciones y pulsa ESPACIO para empezar."
		State.START:
			return "Preparando el par..."
		State.PLAY_FIRST:
			return "Reproduccion 1 de 2  ·  ahora: %s" % label_first
		State.GAP:
			return "Reproduccion 1 de 2  ·  un momento de separacion..."
		State.PLAY_SECOND:
			return "Reproduccion 2 de 2  ·  ahora: %s" % label_second
		State.WAIT:
			return "Las dos ya se vieron (primero %s, luego %s).  ¿Cual te parecio mejor?" % [
				label_first, label_second]
		State.DONE:
			return ""
		State.EMPTY:
			return ""
	return ""


func _keys_line() -> String:
	match state:
		State.INTRO:
			return "ESPACIO o ENTER = empezar     ·     ESC = salir"
		State.START, State.PLAY_FIRST, State.GAP, State.PLAY_SECOND:
			return "Vota cuando terminen las dos reproducciones:  1 = gana A   2 = gana B   " \
					+ "3 = no distingo   4 = eran iguales     ·     ESC = salir"
		State.WAIT:
			return "1 = gana A   2 = gana B   3 = no distingo   4 = eran iguales     ·     " \
					+ "R = repetir el par     ·     ESC = salir"
		State.DONE:
			return "ENTER o ESC = cerrar"
		State.EMPTY:
			return "ESC = cerrar"
	return ""


## Instrucciones de una sola vez: 3 lineas (que se compara, teclas, cuantos
## pares) mas titulo y pie. Se oculta al empezar el par.
func _show_intro() -> void:
	var n := queue.size()
	var text := "TEST A/B CIEGO  ·  ¿cual se siente mejor?\n\n"
	text += "Dos reproducciones del MISMO ataque: solo cambia como se reparte el tiempo.\n"
	text += "No se dice cual es cual.  Vota:  1 = gana A  ·  2 = gana B  ·  " \
			+ "3 = no distingo  ·  4 = eran iguales  (R = repetir).\n"
	text += "Son %s seguidos; el HUD lleva la cuenta. ESC sale y muestra el resumen." % _pares(n)
	text += "\n\nESPACIO o ENTER para empezar"
	intro_label.text = text
	intro_label.add_theme_font_size_override("font_size", 22)
	intro.visible = true
	progress.visible = true


func _dismiss_intro() -> void:
	intro_pending = false
	intro.visible = false
	if state == State.INTRO:
		state = State.START
		state_t = 0.0
		_play(null)
	_refresh()


## Mensaje util cuando el filtro deja la cola vacia (en vez de pantalla negra).
func _show_empty() -> void:
	state = State.EMPTY
	intro_pending = false
	queue = []
	hud.text = ""
	keys.visible = false
	progress.visible = false
	_play(null)
	intro_label.text = "NO HAY PARES QUE VOTAR\n\n" \
			+ "El filtro actual no dejo ninguna tecnica valida\n" \
			+ "(katanas y sin pares identicos, por defecto).\n\n" \
			+ "Prueba con:\n" \
			+ "    re game -Play -AB --mods\n" \
			+ "    re game -Play -AB --controls\n\n" \
			+ "ESC para cerrar."
	intro.visible = true
	print("[ab] cola vacia: no hay pares que votar")
	if auto:
		await get_tree().create_timer(3.0).timeout
		get_tree().quit(1)


func _pares(n: int) -> String:
	return "%d par" % n if n == 1 else "%d pares" % n


## Filas que cuentan para el test, con las MISMAS reglas que `ab_summary.py`:
## fuera los pares identicos (`same_timing=1`) y los "eran iguales".
func _valid_rows() -> Array:
	var out := []
	for r in rows:
		if int(r.get("same_perceived", 0)) == 1:
			continue
		if bool(r.get("same_timing", false)):
			continue
		out.append(r)
	return out


func _stats(list: Array) -> Dictionary:
	var measured := 0
	var uniform := 0
	var ties := 0
	var first := 0
	var second := 0
	for r in list:
		var w := String(r.get("winner", ""))
		if w == "measured":
			measured += 1
		elif w == "uniform":
			uniform += 1
		else:
			ties += 1
		var side := String(r.get("chose_side", ""))
		if side == "primero":
			first += 1
		elif side == "segundo":
			second += 1
	var decided := measured + uniform
	var bias := 0.0
	if decided > 0:
		bias = float(maxi(first, second)) / float(decided)
	var p := 1.0
	if decided > 0:
		p = _binom_two_sided(measured, decided)
	var verdict := "sin votos decididos"
	if decided > 0:
		if bias >= 0.8:
			verdict = "sesgo de posicion"
		elif p < 0.05:
			verdict = "measured gana" if measured > uniform else "uniform gana"
		else:
			verdict = "sin evidencia suficiente"
	return {
		"valid": list.size(),
		"measured": measured,
		"uniform": uniform,
		"ties": ties,
		"decided": decided,
		"first": first,
		"second": second,
		"bias": bias,
		"p": p,
		"verdict": verdict,
	}


## p-valor exacto bilateral de `k` exitos en `n`: suma de resultados tan o
## menos probables que el observado (H0: 50/50). Mismo calculo que
## `scripts/ab_summary.py`, en espacio logaritmico para no desbordar.
func _binom_two_sided(k: int, n: int) -> float:
	if n <= 0:
		return 1.0
	var logc := 0.0
	var log_pmf: Array = []
	for i in n + 1:
		if i > 0:
			logc += log(float(n - i + 1)) - log(float(i))
		log_pmf.append(logc - float(n) * log(2.0))
	var observed: float = log_pmf[clampi(k, 0, n)]
	var total := 0.0
	for lp in log_pmf:
		if float(lp) <= observed + 1e-9:
			total += exp(float(lp))
	return minf(1.0, total)


func _print_summary(st: Dictionary) -> void:
	print("\n== AB CIEGO: %d intentos ==" % rows.size())
	print("  validos (sin identicos ni 'eran iguales'): %d" % st.valid)
	print("  measured (tiempos Kenshi): %d" % st.measured)
	print("  uniform  (control)       : %d" % st.uniform)
	print("  empates / eran iguales   : %d / %d" % [
		st.ties, _count_same_perceived()])
	print("  excluidos del test       : %d" % (rows.size() - st.valid))
	print("  p binomial bilateral     : %.4f" % st.p)
	print("  veredicto                : %s" % st.verdict)
	print("  eligio primero/segundo   : %d / %d  (si uno domina, hay sesgo)" % [
		st.first, st.second])
	print("  resultados: " + ProjectSettings.globalize_path(OUT_PATH))


func _count_same_perceived() -> int:
	var n := 0
	for r in rows:
		if int(r.get("same_perceived", 0)) == 1:
			n += 1
	return n


func _show_summary(st: Dictionary) -> void:
	var lines: Array = []
	lines.append("TEST TERMINADO  ·  %s votados" % _pares(rows.size()))
	lines.append("")
	lines.append("Version con tiempos MEDIDOS: %d" % st.measured)
	lines.append("Version con tiempos IGUALES: %d" % st.uniform)
	lines.append("Empates (3): %d  ·  \"eran iguales\" (4): %d" % [
		st.ties, _count_same_perceived()])
	lines.append("Pares que cuentan: %d  ·  p = %.4f" % [st.decided, st.p])
	if rows.size() != st.valid:
		lines.append("No cuentan: %d (pares identicos o \"eran iguales\")" % (rows.size() - st.valid))
	lines.append("")
	lines.append(_plain_verdict(st))
	var groups := _group_by_clip()
	if groups.size() > 1 and st.decided > 0:
		lines.append("")
		lines.append("OJO: la muestra mezcla %d formas de golpe; el p de arriba es el total." % groups.size())
		for name in groups:
			var group: Array = groups[name]
			var g: Dictionary = _stats(group)
			lines.append("  %-11s n=%d  medidos=%d  iguales=%d  p=%.4f  %s" % [
				name, g.valid, g.measured, g.uniform, g.p, g.verdict])
	if rows.size() == 0:
		lines.append("")
		lines.append("No se voto ningun par: no se escribio el CSV (se conserva el anterior).")
	lines.append("")
	lines.append("CSV: " + ProjectSettings.globalize_path(OUT_PATH))
	lines.append("Analisis completo: python scripts/ab_summary.py")
	lines.append("")
	lines.append("ENTER o ESC para cerrar")
	intro_label.text = "\n".join(lines)
	# El resumen puede traer el desglose por clip: fuente mas pequena para que
	# quepa entero en la ventana por defecto (1152x648) sin cortar la ultima linea.
	intro_label.add_theme_font_size_override("font_size", 18)
	intro.visible = true
	progress.value = progress.max_value
	keys.text = _keys_line()


func _plain_verdict(st: Dictionary) -> String:
	match String(st.verdict):
		"measured gana":
			return "La version con los TIEMPOS MEDIDOS de Kenshi gana de forma clara (p < 0.05):" \
					+ " la hipotesis del retiming queda apoyada con este clip."
		"uniform gana":
			return "La version con los tiempos REPARTIDOS POR IGUAL gana (p < 0.05):" \
					+ " el reparto medido no mejora el feel con este clip; hay que revisar el mapa de tiempos."
		"sesgo de posicion":
			return "Elegiste casi siempre el mismo hueco (primero/segundo): la ronda no sirve para decidir." \
					+ " Vuelve a empezar y alterna la mirada."
		"sin votos decididos":
			return "No hubo votos que decidan: todo fueron empates o \"eran iguales\"."
		_:
			return "NO hay evidencia suficiente: con estos pares no se distingue una version de la otra." \
					+ " No repitas la votacion con el mismo clip; cambia el clip (poses) y prueba otra vez."


## Filas validas agrupadas por `clip`, en el orden de aparicion. Sirve para
## avisar de que el p-valor total mezcla planos (regla 3 del protocolo).
func _group_by_clip() -> Dictionary:
	var groups := {}
	for r in _valid_rows():
		var name := String(r.get("clip", "")).strip_edges()
		if name.is_empty():
			name = "(sin clip)"
		if not groups.has(name):
			groups[name] = []
		groups[name].append(r)
	return groups
