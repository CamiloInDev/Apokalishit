class_name ReferenceClip
extends RefCounted
## Clip de REFERENCIA retargeteado: convierte el volcado local de
## `scripts/retarget_mca.py` en un `Animation` de nuestro `Skeleton3D`.
##
## QUE ES Y QUE NO ES
## ------------------
## El JSON vive en `re/kenshi/reference/` (ignorado por git) y sale de un mod de
## Kenshi de terceros. **No es contenido del juego**: sirve para mirar y medir
## una animacion del mod sobre NUESTRO rig. Nada de este camino se hornea en
## `game/assets` ni se reproduce en la arena; el clip propio de `bone_clip.gd`
## sigue siendo el unico que se juega (`docs/anim-retarget.md`).
##
## EL JSON
## -------
##     {skeleton, clip, fps, duration_s, mapping, dropped, bones: {hueso: [{t, q}]}}
##
## `q` no es la rotacion local del hueso (los dos rigs tienen rests distintos:
## el Biped gira sobre +X y el nuestro tiene su propio roll). `q` es el DELTA de
## rotacion en el mundo del rig destino, ya espejado desde Kenshi (+Z adelante)
## a nuestro rig (-Z adelante). La conversion a pose local se hace aqui, sobre el
## `Skeleton3D` vivo, con la jerarquia de verdad:
##
##     W(bone) = q * W_rest(bone)
##     L(bone) = W(padre)^-1 * W(bone)          (root: L = W)
##
## Por que asi: el delta mundial no depende de que el hueso apunte en la misma
## direccion en los dos rigs (los hombros del Biped salen en diagonal y los
## nuestros caen rectos), y la cadena de padres se resuelve igual aunque el mod
## tenga 30 huesos y el nuestro 20.
##
## LA RAIZ NO SE ANIMA
## -------------------
## Los ataques de MCA traen la pelvis avanzada 1,5-1,7 m (`Bip01`, quitado en el
## volcado). Aqui no hay track de posicion HORIZONTAL: el clip gira en el sitio.
## Lo unico que si se conserva es la altura de la cadera (`hips_height_m`): el
## mod baja la pelvis 0,07-0,37 m para compensar la flexion de rodillas y, sin
## ese descenso, el personaje flota. Se pierden tambien dedos de pie, mandibula
## y los `Prop1`/`Prop2` del arma; la katana del M0 cuelga de `hand.R` con su
## `BoneAttachment3D`.

const DEFAULT_CLIP := "katana_zangeki1"
const ENV_DIR := "MCA_REFERENCE_DIR"

## Carpeta de los volcados: `re/kenshi/reference` esta al lado del proyecto
## Godot (`game/`), no dentro, asi que `res://` no llega. Se resuelve a una ruta
## absoluta del sistema y se puede pisar con la variable de entorno.
static func reference_dir() -> String:
	var env := OS.get_environment(ENV_DIR)
	if env != "":
		return env
	return ProjectSettings.globalize_path("res://") \
			.path_join("../re/kenshi/reference").simplify_path()


static func reference_path(clip: String = DEFAULT_CLIP) -> String:
	var name := clip if clip.ends_with(".json") else "mca_%s.json" % clip
	return reference_dir().path_join(name)


static func available(clip: String = DEFAULT_CLIP) -> bool:
	return FileAccess.file_exists(reference_path(clip))


## Lee el volcado. Devuelve {} si no esta o no se puede parsear.
static func load_clip(clip: String = DEFAULT_CLIP) -> Dictionary:
	var path := reference_path(clip)
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var txt := f.get_as_text()
	f.close()
	var data: Variant = JSON.parse_string(txt)
	if typeof(data) != TYPE_DICTIONARY:
		return {}
	return data


## Construye la animacion sobre `sk`. Los huesos del JSON que no existen en el
## rig se descartan con aviso (no rompen el clip); los del rig que el JSON no
## trae se quedan en su rest.
static func build(sk: Skeleton3D, skeleton_path: String, data: Dictionary) -> Animation:
	var anim := Animation.new()
	var bones: Dictionary = data.get("bones", {})
	anim.length = float(data.get("duration_s", _max_key_time(bones)))
	if sk == null:
		push_error("ReferenceClip: skeleton nulo")
		return anim

	var order := _hierarchy_order(sk)
	var rest_local := {}       # indice -> Basis local de reposo
	var w_rest := {}           # indice -> Basis mundial de reposo
	for i in order:
		rest_local[i] = sk.get_bone_rest(i).basis
		var parent := sk.get_bone_parent(i)
		w_rest[i] = rest_local[i] if parent < 0 else w_rest[parent] * rest_local[i]

	var animated := {}         # indice -> Array de {t, q}
	var skipped: Array[String] = []
	for i in order:
		var bone_name := sk.get_bone_name(i)
		if bones.has(bone_name):
			animated[i] = _continuous(bones[bone_name])
		elif bones.has(bone_name.to_lower()):
			# por si el volcado trae los nombres en minusculas
			animated[i] = _continuous(bones[bone_name.to_lower()])
	for key in bones.keys():
		if sk.find_bone(String(key)) < 0:
			skipped.append(String(key))
	if not skipped.is_empty():
		push_warning("ReferenceClip: huesos del volcado que el rig no tiene: %s"
				% ", ".join(skipped))

	# tracks: uno por hueso animado, en el orden de la jerarquia (el de padres
	# primero, aunque el AnimationPlayer no lo necesite, para que el volcado de
	# numeros del test sea el mismo orden)
	var tracks := {}           # indice -> track
	for i in order:
		if not animated.has(i):
			continue
		var ti := anim.add_track(Animation.TYPE_ROTATION_3D)
		anim.track_set_path(ti, NodePath("%s:%s" % [skeleton_path, sk.get_bone_name(i)]))
		anim.track_set_interpolation_type(ti, Animation.INTERPOLATION_LINEAR)
		tracks[i] = ti

	var nsamples := 0
	for i in animated:
		nsamples = maxi(nsamples, (animated[i] as Array).size())

	for k in nsamples:
		var world := {}        # indice -> Basis mundial en la muestra k
		for i in order:
			var parent := sk.get_bone_parent(i)
			if animated.has(i):
				var arr: Array = animated[i]
				var key: Dictionary = arr[mini(k, arr.size() - 1)]
				var q: Array = key["q"]
				world[i] = Basis(Quaternion(float(q[0]), float(q[1]),
						float(q[2]), float(q[3]))) * w_rest[i]
			elif parent < 0:
				world[i] = w_rest[i]
			else:
				world[i] = world[parent] * rest_local[i]
			if tracks.has(i):
				var local: Basis = world[i] if parent < 0 else world[parent].inverse() * world[i]
				anim.track_insert_key(tracks[i], float(key_time(animated, i, k)),
						local.get_rotation_quaternion())

	_add_hips_track(anim, sk, skeleton_path, data.get("hips_height_m", []), w_rest)
	return anim


## Track de altura de la cadera. El value es la posicion LOCAL (rest + el
## desplazamiento vertical del mundo), no el desplazamiento solo: con el valor
## "solo" el hueso se iria al origen del padre (misma trampa que `bone_clip.gd`).
static func _add_hips_track(anim: Animation, sk: Skeleton3D, skeleton_path: String,
		heights: Array, w_rest: Dictionary) -> void:
	var hips := sk.find_bone("hips")
	if hips < 0 or heights.is_empty():
		return
	var ti := anim.add_track(Animation.TYPE_POSITION_3D)
	anim.track_set_path(ti, NodePath("%s:%s" % [skeleton_path, "hips"]))
	var parent := sk.get_bone_parent(hips)
	var pb := Basis()
	if parent >= 0 and w_rest.has(parent):
		pb = w_rest[parent]
	var rest_pos := sk.get_bone_rest(hips).origin
	for e in heights:
		var dy := Vector3(0.0, float((e as Dictionary).get("y", 0.0)), 0.0)
		anim.track_insert_key(ti, float((e as Dictionary).get("t", 0.0)),
				rest_pos + pb.inverse() * dy)


static func key_time(animated: Dictionary, i: int, k: int) -> float:
	var arr: Array = animated[i]
	var key: Dictionary = arr[mini(k, arr.size() - 1)]
	return float(key.get("t", 0.0))


## Quita los saltos de hemisferio (q y -q son el mismo giro, pero un salto de
## signo entre dos claves hace que la interpolacion recorra el camino largo).
static func _continuous(keys: Array) -> Array:
	var out := []
	var prev := Quaternion()
	for n in keys.size():
		var e: Dictionary = keys[n]
		var qa: Array = e["q"]
		var q := Quaternion(float(qa[0]), float(qa[1]), float(qa[2]), float(qa[3])).normalized()
		if n > 0 and q.dot(prev) < 0.0:
			q = -q
		prev = q
		out.append({"t": float(e.get("t", 0.0)),
				"q": [q.x, q.y, q.z, q.w]})
	return out


## Huesos en orden padre -> hijo (el glb los trae asi, pero no se asume).
static func _hierarchy_order(sk: Skeleton3D) -> Array:
	var out := []
	var done := {}
	var pending: Array[int] = []
	for i in sk.get_bone_count():
		pending.append(i)
	var guard := 0
	while not pending.is_empty() and guard < 1000:
		guard += 1
		var left: Array[int] = []
		for i in pending:
			var parent := sk.get_bone_parent(i)
			if parent < 0 or done.has(parent):
				out.append(i)
				done[i] = true
			else:
				left.append(i)
		pending = left
	return out


static func _max_key_time(bones: Dictionary) -> float:
	var m := 0.0
	for k in bones.keys():
		var arr: Array = bones[k]
		for e in arr:
			m = maxf(m, float(e.get("t", 0.0)))
	return m
