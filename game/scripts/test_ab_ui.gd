extends SceneTree
## Test headless de la INTERFAZ del test ciego (`ab_test.tscn`). Suite nueva.
##
##   godot --headless --path game -s scripts/test_ab_ui.gd
##
## Nace del fallo de la ronda 2: quien voto creyo que "1" era la primera
## reproduccion mientras el HUD hablaba de etiquetas A/B (que ademas se sortean
## por par). La leccion: la interfaz NUNCA debe pedir razonar sobre etiquetas.
##
## Comprueba:
##   1. POSICION: ningun texto visible (HUD, leyenda, instrucciones, resumen)
##      usa etiquetas A/B; solo "la PRIMERA" y "la SEGUNDA".
##   2. TECLAS: 1 = la PRIMERA y 2 = la SEGUNDA sea cual sea la etiqueta que se
##      presente primero (se fuerzan los dos ordenes).
##   3. MODO CORTO: `_quick_queue(base, QUICK_PAIRS)` da 12 pares, >= 3 clips
##      distintos y no repite tecnica.
##   4. RESUMEN: el veredicto no habla de A/B y usa las tres frases previstas.
##   5. CSV: existe `chose_pos` sin mover las columnas anteriores (`clip` sigue
##      al final) y coincide con `present_first` + `choice`.
##
## No abre ventana ni usa el editor. Respalda y restaura `data/ab_results.csv`.

const CSV_PATH := "res://data/ab_results.csv"
const CS := preload("res://scripts/clip_selector.gd")
const DATA := preload("res://scripts/combat_data.gd")
const AB := preload("res://scripts/ab_test.gd")

var failures := 0
var ab: Node3D
var csv_abs := ""
var had_csv := false
var csv_backup := PackedByteArray()


func _initialize() -> void:
	print("== interfaz del test ciego M0 ==")
	csv_abs = ProjectSettings.globalize_path(CSV_PATH)
	had_csv = FileAccess.file_exists(CSV_PATH)
	if had_csv:
		csv_backup = FileAccess.get_file_as_bytes(CSV_PATH)
	_run()


func _run() -> void:
	await process_frame
	var packed: PackedScene = load("res://scenes/ab_test.tscn")
	_check(packed != null, "ab_test.tscn carga")
	if packed == null:
		_end()
		return
	ab = packed.instantiate()
	get_root().add_child(ab)
	await process_frame
	_check(ab.queue.size() > 0,
			"la escena armo una cola (%d intentos)" % ab.queue.size())
	_check(ab.hud != null and ab.keys != null and ab.intro_label != null,
			"el HUD, la leyenda y las instrucciones existen")

	await _test_visible_texts()
	await _test_key_positions()
	await _test_quick_queue()
	await _test_summary_verdict()
	await _test_csv_audit()

	ab.queue_free()
	await process_frame
	_restore_csv()
	_end()


# ------------------------------------------------------- 1. textos visibles --

## Palabras de un texto que son EXACTAMENTE A o B (las etiquetas internas).
## Se ignoran las palabras que las contienen ("analisis", "ab_summary", "AB").
func _label_words(text: String) -> Array:
	var bad: Array = []
	var token := ""
	for i in text.length():
		var c := text.substr(i, 1)
		var alnum := (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") \
				or (c >= "0" and c <= "9") or c == "_"
		if alnum:
			token += c
		else:
			if token == "A" or token == "B":
				bad.append(token)
			token = ""
	if token == "A" or token == "B":
		bad.append(token)
	return bad


func _check_text_no_labels(label: String, text: String) -> void:
	var bad := _label_words(text)
	_check(bad.is_empty(),
			"%s no usa etiquetas A/B (encontrado: %s)" % [label, str(bad)])
	_check(not text.contains("A/B"),
			"%s no escribe \"A/B\" en ningun sitio" % label)


func _test_visible_texts() -> void:
	print("\n-- 1. textos visibles, solo posicion --")
	# Se fuerza un intento conocido para que el HUD no dependa del barajado.
	var down := DATA.by_id(DATA.load_all(), "Downward cut")
	ab.queue = [down, down, down, down]
	ab.trial = 0
	ab._begin_trial()
	await process_frame

	_check(ab.state == AB.State.INTRO,
			"arranca en las instrucciones (sin --auto)")
	_check(ab.intro.visible, "las instrucciones estan a la vista")
	_check_text_no_labels("las instrucciones", ab.intro_label.text)
	_check(ab.intro_label.text.contains("la PRIMERA")
			and ab.intro_label.text.contains("la SEGUNDA"),
			"las instrucciones nombran la PRIMERA y la SEGUNDA")
	_check(ab.intro_label.text.to_lower().contains("cual de las dos"),
			"las instrucciones dicen \"cual de las dos\" (sin etiquetas)")
	_check_text_no_labels("la leyenda de teclas", ab.keys.text)
	_check(ab.keys.text.contains("ESPACIO"), "la leyenda de intro pide ESPACIO")

	# Los tres estados del par: la posicion se nombra, la etiqueta no.
	ab.state = AB.State.PLAY_FIRST
	ab._refresh()
	_check(ab.hud.text.contains("la PRIMERA"), "al reproducir la primera dice \"la PRIMERA\"")
	_check(not ab.hud.text.contains("la SEGUNDA"),
			"al reproducir la primera no anuncia la SEGUNDA")
	_check_text_no_labels("el HUD de la primera", ab.hud.text)
	_check_text_no_labels("la leyenda de la primera", ab.keys.text)

	ab.state = AB.State.PLAY_SECOND
	ab._refresh()
	_check(ab.hud.text.contains("la SEGUNDA"), "al reproducir la segunda dice \"la SEGUNDA\"")
	_check_text_no_labels("el HUD de la segunda", ab.hud.text)

	ab.state = AB.State.WAIT
	ab._refresh()
	_check(ab.hud.text.contains("la PRIMERA") and ab.hud.text.contains("la SEGUNDA"),
			"al votar pregunta por la PRIMERA y la SEGUNDA")
	_check(ab.keys.text.contains("1 = la PRIMERA")
			and ab.keys.text.contains("2 = la SEGUNDA"),
			"la leyenda mapea 1/2 a posicion")
	_check(ab.keys.text.contains("3 = no distingo")
			and ab.keys.text.contains("4 = eran iguales"),
			"la leyenda conserva 3 = no distingo y 4 = eran iguales")
	_check(ab.keys.text.contains("R = repetir") and ab.keys.text.contains("ESC = salir"),
			"la leyenda conserva R = repetir y ESC = salir")
	_check_text_no_labels("el HUD de voto", ab.hud.text)
	_check_text_no_labels("la leyenda de voto", ab.keys.text)


# ------------------------------------------------------- 2. teclas = posicion --

func _test_key_positions() -> void:
	print("\n-- 2. teclas 1/2 = POSICION, no etiqueta --")
	var down := DATA.by_id(DATA.load_all(), "Downward cut")
	ab.queue = [down, down, down, down, down, down, down, down]
	ab.trial = 0
	ab.rows = []
	ab._begin_trial()
	ab.cur["variant_a"] = "measured"
	ab.cur["variant_b"] = "uniform"
	ab.cur["present_first"] = "A"
	ab._record(1)
	var r1: Dictionary = ab.rows[ab.rows.size() - 1]
	_check(String(r1.get("winner", "")) == "measured",
			"tecla 1 con A primero elige la PRIMERA (measured)")
	_check(String(r1.get("chose_pos", "")) == "primero",
			"tecla 1 anota chose_pos=primero")
	_check(String(r1.get("choice", "")) == "A",
			"tecla 1 anota choice=A (la etiqueta de la elegida)")

	# El MISMO par con B primero: la tecla 1 debe seguir siendo la primera.
	ab.cur["variant_a"] = "measured"
	ab.cur["variant_b"] = "uniform"
	ab.cur["present_first"] = "B"
	ab._record(1)
	var r2: Dictionary = ab.rows[ab.rows.size() - 1]
	_check(String(r2.get("winner", "")) == "uniform",
			"tecla 1 con B primero elige la PRIMERA (uniform)")
	_check(String(r2.get("chose_pos", "")) == "primero",
			"tecla 1 sigue siendo primero aunque la etiqueta sea B")
	_check(String(r2.get("choice", "")) == "B",
			"tecla 1 con B primero anota choice=B")

	ab.cur["variant_a"] = "measured"
	ab.cur["variant_b"] = "uniform"
	ab.cur["present_first"] = "A"
	ab._record(2)
	var r3: Dictionary = ab.rows[ab.rows.size() - 1]
	_check(String(r3.get("winner", "")) == "uniform",
			"tecla 2 con A primero elige la SEGUNDA (uniform)")
	_check(String(r3.get("chose_pos", "")) == "segundo",
			"tecla 2 anota chose_pos=segundo")

	ab.cur["variant_a"] = "measured"
	ab.cur["variant_b"] = "uniform"
	ab.cur["present_first"] = "B"
	ab._record(2)
	var r4: Dictionary = ab.rows[ab.rows.size() - 1]
	_check(String(r4.get("winner", "")) == "measured",
			"tecla 2 con B primero elige la SEGUNDA (measured)")
	_check(String(r4.get("chose_pos", "")) == "segundo",
			"tecla 2 sigue siendo segundo aunque la etiqueta sea A")

	ab._record(3)
	var r5: Dictionary = ab.rows[ab.rows.size() - 1]
	_check(String(r5.get("winner", "")) == "" and String(r5.get("chose_pos", "")) == "",
			"tecla 3 no elige lado (empate, chose_pos vacio)")
	ab._record(4)
	var r6: Dictionary = ab.rows[ab.rows.size() - 1]
	_check(int(r6.get("same_perceived", 0)) == 1,
			"tecla 4 sigue marcando same_perceived=1")
	_check(ab.state != AB.State.DONE,
			"con cola de sobra el test no cierra la escena")
	ab.rows = []


# ------------------------------------------------------------ 3. modo corto --

func _test_quick_queue() -> void:
	print("\n-- 3. modo corto (--quick): 12 pares repartidos --")
	_check(AB.QUICK_PAIRS == 12, "QUICK_PAIRS es 12 (%d)" % AB.QUICK_PAIRS)
	_check(not ab.quick, "sin el flag, `quick` esta apagado")
	var base: Array = ab._collect_attacks(true).filter(ab._wanted)
	_check(base.size() >= 12,
			"hay tecnicas suficientes para la muestra (%d)" % base.size())
	var q: Array = ab._quick_queue(base, AB.QUICK_PAIRS)
	_check(q.size() == AB.QUICK_PAIRS,
			"la cola corta trae %d pares (%d)" % [AB.QUICK_PAIRS, q.size()])
	var kinds := {}
	var ids := {}
	for t in q:
		var k := CS.kind_of(t)
		kinds[k] = int(kinds.get(k, 0)) + 1
		ids[String(t.get("id", ""))] = true
	_check(kinds.size() >= 3,
			"reparte por >= 3 clips distintos (%d: %s)" % [kinds.size(), str(kinds)])
	_check(ids.size() == q.size(),
			"no repite tecnica en la muestra (%d unicas de %d)" % [ids.size(), q.size()])
	var max_kind := 0
	for k in kinds:
		max_kind = maxi(max_kind, int(kinds[k]))
	var cap := maxi(2, int(ceil(float(AB.QUICK_PAIRS) / float(kinds.size()))) + 1)
	_check(max_kind <= cap,
			"ningun clip domina la muestra (max %d <= %d)" % [max_kind, cap])
	var again: Array = ab._quick_queue(base, AB.QUICK_PAIRS)
	_check(again.size() == q.size(), "la muestra se puede volver a armar")


# ---------------------------------------------------- 4. resumen sin A/B ----

func _test_summary_verdict() -> void:
	print("\n-- 4. resumen final: frases sin A/B --")
	var measured: String = ab._plain_verdict({"verdict": "measured gana"})
	var uniform: String = ab._plain_verdict({"verdict": "uniform gana"})
	var none_text: String = ab._plain_verdict({"verdict": "sin evidencia suficiente"})
	var bias: String = ab._plain_verdict({"verdict": "sesgo de posicion"})
	_check(measured.to_lower().contains("tiempos medidos gana"),
			"veredicto measured: \"los tiempos medidos gana\"")
	_check(uniform.to_lower().contains("tiempos repartidos gana"),
			"veredicto uniform: \"los tiempos repartidos gana\"")
	_check(none_text.to_lower().contains("no hay evidencia"),
			"veredicto sin datos: \"no hay evidencia\"")
	_check(bias.to_lower().contains("no hay evidencia")
			and bias.to_lower().contains("sesgo de posicion"),
			"el sesgo de posicion se avisa como falta de evidencia")
	for t in [measured, uniform, none_text, bias]:
		_check_text_no_labels("la frase del veredicto", t)

	# Resumen completo con dos votos a la PRIMERA (dispara el aviso de sesgo).
	ab.rows = [
		{"trial": 1, "tech": "x", "choice": "A", "winner": "measured",
			"order": "A=measured;B=uniform", "present_first": "A",
			"chose_side": "primero", "chose_pos": "primero",
			"same_perceived": 0, "hesitate_s": 0.1, "impact_s": 0.2,
			"playback_s": 0.3, "hesitate_frac": 0.33, "impact_frac": 0.66,
			"same_timing": false, "clip": "descendente"},
		{"trial": 2, "tech": "x", "choice": "A", "winner": "measured",
			"order": "A=measured;B=uniform", "present_first": "A",
			"chose_side": "primero", "chose_pos": "primero",
			"same_perceived": 0, "hesitate_s": 0.1, "impact_s": 0.2,
			"playback_s": 0.3, "hesitate_frac": 0.33, "impact_frac": 0.66,
			"same_timing": false, "clip": "descendente"},
	]
	var st: Dictionary = ab._stats(ab._valid_rows())
	ab._show_summary(st)
	_check(ab.intro.visible, "el resumen se muestra en pantalla")
	_check(ab.intro_label.text.contains("Elegiste la PRIMERA 2 veces")
			and ab.intro_label.text.contains("la SEGUNDA 0 veces"),
			"el resumen cuenta la posicion elegida")
	_check(ab.intro_label.text.contains("AVISO"),
			"el resumen avisa del sesgo de posicion (2/2 a la primera)")
	_check(ab.intro_label.text.to_lower().contains("tiempos repartidos"),
			"el resumen habla de tiempos repartidos, no de etiquetas")
	_check_text_no_labels("el resumen final", ab.intro_label.text)


# ------------------------------------------------------- 5. auditoria CSV ----

func _test_csv_audit() -> void:
	print("\n-- 5. CSV: chose_pos sin mover las demas columnas --")
	ab._write_csv()
	var f := FileAccess.open(CSV_PATH, FileAccess.READ)
	_check(f != null, "el CSV se escribe")
	if f != null:
		var header := f.get_line()
		var expect := "trial,tech,choice,winner,order,present_first,chose_side,chose_pos," \
				+ "same_perceived,hesitate_s,impact_s,playback_s,hesitate_frac," \
				+ "impact_frac,same_timing,clip"
		_check(header == expect, "cabecera con chose_pos tras chose_side")
		_check(header.begins_with("trial,tech,choice,winner,order,present_first"),
				"las columnas historicas conservan su orden")
		_check(header.ends_with(",clip"), "`clip` sigue siendo la ultima columna")
		var idx := {}
		var cols := header.split(",")
		for i in cols.size():
			idx[cols[i]] = i
		var rows := 0
		var coherent := true
		var bad: Array = []
		while not f.eof_reached():
			var line := f.get_line()
			if line.strip_edges() == "":
				continue
			rows += 1
			var v := line.split(",")
			if v.size() != cols.size():
				coherent = false
				bad.append("columnas %d de %d" % [v.size(), cols.size()])
				continue
			var choice := v[int(idx["choice"])]
			var first := v[int(idx["present_first"])]
			var pos := v[int(idx["chose_pos"])]
			var side := v[int(idx["chose_side"])]
			var want := ""
			if choice == "A" or choice == "B":
				want = "primero" if choice == first else "segundo"
			if pos != want or side != want:
				coherent = false
				bad.append("trial %s: choice=%s first=%s pos=%s side=%s (esperado %s)"
						% [v[int(idx["trial"])], choice, first, pos, side, want])
		f.close()
		_check(rows == ab.rows.size(),
				"una fila por intento (%d de %d)" % [rows, ab.rows.size()])
		_check(coherent, "chose_pos (y chose_side) coinciden con present_first+choice %s"
				% str(bad))
	_restore_csv()


func _restore_csv() -> void:
	if had_csv:
		var out := FileAccess.open(csv_abs, FileAccess.WRITE)
		if out != null:
			out.store_buffer(csv_backup)
			out.close()
	elif FileAccess.file_exists(CSV_PATH):
		DirAccess.remove_absolute(csv_abs)


# ---------------------------------------------------------------- helpers ----

func _check(ok: bool, what: String) -> void:
	if ok:
		print("  [OK] " + what)
	else:
		print("  [XX] " + what)
		failures += 1


func _end() -> void:
	if failures == 0:
		print("\n== INTERFAZ DEL TEST CIEGO OK ==")
	else:
		print("\n== FALLOS INTERFAZ DEL TEST CIEGO: %d ==" % failures)
	quit(0 if failures == 0 else 1)
