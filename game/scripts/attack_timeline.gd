class_name AttackTimeline
extends RefCounted
## Linea de tiempo de una tecnica de combate con los tiempos MEDIDOS de Kenshi.
##
## Las fases (en segundos, ya calculados en scripts/export_combat_json.py):
##
##   windup   0 ......... hesitate_s   (el arma sube)
##   swing    hesitate_s . impact_s    (el golpe cae)
##   impact   impact_s / impact2_s     (uno o dos golpes del combo)
##   clash    clash_s                  (contra el arma si el rival bloquea)
##   recovery impact_s ... playback_s
##   cancel   a partir de cancel_after_s
##   events   al tiempo exacto medido (Attack@0.551s, Footsteps, ...)

signal phase_changed(new_phase: String)
signal hesitate_reached
signal impact(hit_index: int)
signal clash
signal event_fired(event_name: String)
signal cancel_available
signal finished

enum State { IDLE, WINDUP, SWING, RECOVERY, CLASHED, DONE }

const PHASE_NAMES := {
	State.IDLE: "idle",
	State.WINDUP: "windup",
	State.SWING: "swing",
	State.RECOVERY: "recovery",
	State.CLASHED: "clashed",
	State.DONE: "done",
}

var tech: Dictionary
var t := 0.0
var state: int = State.IDLE
var blocked := false

var _impacts_fired := 0
var _events_fired := {}
var _cancel_sent := false
var _clash_sent := false


func _init(technique: Dictionary) -> void:
	tech = technique


func phases() -> Dictionary:
	return tech.get("phases", {})


func start() -> void:
	t = 0.0
	state = State.WINDUP
	_impacts_fired = 0
	_events_fired = {}
	_cancel_sent = false
	_clash_sent = false
	phase_changed.emit(PHASE_NAMES[State.WINDUP])


func advance(delta: float) -> void:
	if delta <= 0.0:
		return
	if state in [State.IDLE, State.DONE, State.CLASHED]:
		return

	var prev := t
	t += delta
	var p := phases()

	# eventos de audio/efectos al % medido
	for i in tech.get("events", []).size():
		var ev: Dictionary = tech.events[i]
		if not _events_fired.has(i) and ev.get("time_s", 0.0) > prev and ev.get("time_s", 0.0) <= t:
			_events_fired[i] = true
			event_fired.emit(ev.get("name", "?"))

	# el rival bloqueo: el golpe muere contra su arma
	if blocked and not _clash_sent and t >= p.get("clash_s", 0.0):
		_clash_sent = true
		state = State.CLASHED
		clash.emit()
		phase_changed.emit(PHASE_NAMES[State.CLASHED])
		finished.emit()
		return

	if not _cancel_sent and t >= p.get("cancel_after_s", 0.0) \
			and state in [State.WINDUP, State.SWING]:
		_cancel_sent = true
		cancel_available.emit()

	if state == State.WINDUP and t >= p.get("hesitate_s", 0.0):
		state = State.SWING
		hesitate_reached.emit()
		phase_changed.emit(PHASE_NAMES[State.SWING])

	# impactos (1 o 2 segun combo_hits)
	var hits: int = int(tech.get("combo_hits", 1))
	var impact_times := [p.get("impact_s", 0.0), p.get("impact2_s", p.get("impact_s", 0.0))]
	while _impacts_fired < hits and _impacts_fired < 2:
		var ti: float = impact_times[_impacts_fired]
		if ti > prev and ti <= t:
			_impacts_fired += 1
			impact.emit(_impacts_fired)
		else:
			break

	if not blocked and _impacts_fired >= hits and state == State.SWING:
		state = State.RECOVERY
		phase_changed.emit(PHASE_NAMES[State.RECOVERY])

	if state == State.RECOVERY and t >= float(tech.get("playback_s", 0.0)):
		state = State.DONE
		phase_changed.emit(PHASE_NAMES[State.DONE])
		finished.emit()


func can_cancel() -> bool:
	if state not in [State.WINDUP, State.SWING]:
		return false
	return t >= phases().get("cancel_after_s", 0.0)


func progress() -> float:
	var total := float(tech.get("playback_s", 0.0))
	return clampf(t / total, 0.0, 1.0) if total > 0.0 else 0.0
