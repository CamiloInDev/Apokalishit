# M3 — progresión por uso (las skills suben usándolas)

> Carril **BU**. Estado: **funcional y con tests headless**. Las skills de cada
> luchador suben al atacar, bloquear, recibir daño, curar, reparar y caminar,
> como en Kenshi. El nivel vive en el `Fighter` (lo ve `effective_skill()`) y el
> XP acumulado viaja en el guardado `run_v1`. Fecha: 2026-11-30.
>
> **La curva NO está en el FCS**: Kenshi no exporta la tabla de experiencia. Todo
> lo que hay aquí marcado como *diseño* es una propuesta ajustable; lo *medido*
> son las skills, las plantillas y el efecto de las skills en el combate.

## 1. Qué es

Un luchador de la partida empieza con la plantilla medida de su origen
(`stat_presets.json`, preset `30` en los tres orígenes). Cada acción de combate
suma **puntos de experiencia (XP)** a una o varias skills; al llegar al coste del
nivel, la skill **sube un nivel entero** (1..100), se escribe en
`Fighter.skills` y desde ese momento la usan el daño, el bloqueo, el aguante y la
velocidad sin tocar una línea del motor.

```
acción  ──XP──▶  bloque skills de la ENTRADA del roster  ──nivel──▶  Fighter.skills
(elegir, pegar,       (persistido en run_v1)                          (effective_skill)
 bloquear, caer…)
```

## 2. Cómo se sube (teclas y HUD)

No hay tecla: **se sube jugando**. En el campamento el HUD pinta las seis skills
que deciden la pelea —la del arma en uso, `attack`, `defence`, `toughness`,
`strength`, `dexterity`, `athletics`— con nivel y barra:

```
skills: hackers 30 [###..] 12% · attack 30 [##...] 48% · defence 30 [##...] 3% …
última pelea: subió +1 attack · +1 hackers
```

Tras cada pelea, la línea de estado dice lo mismo (`subió +1 attack`). El
resumen también va al diario del campamento.

## 3. Qué da XP (diseño)

| Acción | Cuándo se dispara | XP |
|---|---|---|
| `swing` | P1 arranca una técnica | skill del arma 5 · `attack` 3 · `strength` 1 · `dexterity` 2 |
| `hit` | el golpe entra | skill del arma 3 · `attack` 2 · `dexterity` 1 |
| `blocked_hit` | el rival bloquea tu golpe | skill del arma 2 · `attack` 1 |
| `block` | P1 bloquea un golpe | `defence` 5 · `dexterity` 1 |
| `taken_hit` | te entra un golpe | `toughness` 6 · `strength` 1 |
| `feint` | amago resuelto dentro de la ventana medida | `attack` 1 · `dexterity` 2 |
| `treat` | venda o botiquín con éxito (campamento **y** arena) | `medic` 6 |
| `repair` | reparar una prótesis (API lista; el carril BP la usará) | `robotics` 6 |
| `travel_day` | cada día de viaje (ver `docs/m3-viaje.md`) | `athletics` 4 |

La skill del arma sale de `Fighter.weapon_skill_id()` (categoría de
`weapons.json`): `katana`, `sabres`, `blunt`, `hackers`, `heavy_weapons`,
`poles`, `unarmed` con los puños.

## 4. La curva (diseño)

Coste de pasar de nivel L a L+1:

```
coste(L) = 20 + 3·(L-1) + 0,25·(L-1)²      (redondeado al entero)
```

| nivel | XP al siguiente | XP acumulado al empezar |
|---|---|---|
| 1 | 20 | 0 |
| 5 | 36 | 101 |
| 10 | 67 | 338 |
| 30 | 317 | 3.723 |
| 50 | 767 | 14.008 |
| 70 | 1.417 | 35.193 |
| 90 | 2.267 | 71.278 |
| 99 | 2.715 | 93.443 |
| 100 | — (tope) | 96.158 |

- **Monótona y con tope**: el coste crece siempre (el test comprueba los 99
  escalones) y en 100 el XP se congela; `effective_skill()` se recorta a 100.
- **Rendimiento decreciente**: la acción da siempre el mismo XP, así que un
  nivel 30 sube con ~64 golpes de machete y un nivel 90 con ~453.
- Una pelea de ~15 golpes da ~165 XP repartidos: a nivel 30 eso es media subida
  de la skill del arma y un tercio de `attack`. Es la cadencia buscada para el
  bucle de partida (una pelea cada 2-3 días de juego).

## 5. Medido vs. diseño

| Pieza | Origen | Estado |
|---|---|---|
| Las 33 skills y su nombre | `game/data/skills.json` (carril G) | **medido** |
| Skill del arma por categoría | `weapons.json` + `Fighter.WEAPON_SKILL` | **medido** |
| Nivel inicial de cada skill | `stat_presets.json` | **medido** |
| Que `effective_skill` mueva daño/bloqueo/aguante | `fighter.gd`, `damage.gd` | **medido** (M1/M2) |
| Curva de XP, coste por nivel, tope 100 | — | **diseño** |
| XP por acción y a qué skill | — | **diseño** |
| Que la marcha dé atletismo | — | **diseño** |
| `toughness2` se muestra como `toughness` | `skills.json` (`float.toughness2`) | alias cosmético |

## 6. Dónde vive y cómo se guarda

- **Nivel**: `Fighter.skills[skill]` (float entero). Es lo que consumen
  `effective_skill`, `attack_skill_effective`, `defence_skill_effective` y
  `toughness_effective`, y lo que copia el campamento al luchador de la arena
  (`camp.start_battle`), por lo que **no se pierde al pelear**.
- **XP**: bloque `skills` de la **entrada del roster**
  (`RunState.roster[i].skills = {skill: xp_acumulado}`). Se guarda por entrada y
  no por slot: un relevo cambia los slots (`camp._send_reserve`) y el XP tiene
  que seguir al luchador. Va en el sobre `run_v1`.

```json
"roster": [
  { "slot": "p1", "name": "Usted", "stat_preset": "30",
    "skills": { "attack": 3860.0, "hackers": 4102.0 } }
]
```

**Compatibilidad**: `skills` es una clave **opcional**. Un `run_v1` anterior al
carril no la trae y se carga sin migración (manda la plantilla del preset); si
viene, se valida entera (skill conocida, XP finito ≥ 0). Un bloque corrupto
rechaza la carga con `{ok:false}`; una skill desconocida se descarta con aviso.
No se sube la versión del sobre: los dos carriles escriben el mismo `run_v1`.

## 7. API

```gdscript
const PROG := preload("res://scripts/progression.gd")

PROG.xp_to_next(30)                 # 317
PROG.total_xp_for(50)               # 14008
PROG.level_from_total(3723.0)       # 30
PROG.award(run, fighter, "swing")   # {ok, gains, levelups, text}
PROG.award_skill(run, f, "attack", 12.0)
PROG.award_battle(run, f, arena.combat_stats, "victoria")
PROG.award_travel(run, f, 3)        # atletismo: 12 XP
PROG.apply_levels(entry, fighter)   # lo usa RunState.load_run
PROG.snapshot(run, f)               # filas del HUD
```

La arena solo **cuenta** (`arena_model.combat_stats`: `swings`, `hits`,
`blocked_hits`, `blocks`, `hits_taken`, `feints`, `treatments`); no cambia daño,
IA ni animación. `RunLoop.finish_battle(run, resultado, stats)` reparte el XP y
deja `run.last_gains` para el HUD.

## 8. Límites

- **Un muerto no aprende**: si P1 muere, la partida se cierra sin XP.
- **Solo el activo que termina la pelea** recibe el XP de esa pelea; si hubo
  relevo, el que cayó no cobra lo que hizo antes de caer (la arena no separa
  contadores por luchador).
- La acción se cuenta por **evento del motor**, no por «calidad»: un golpe
  bloqueado también da algo de XP, como en Kenshi.
- No hay XP pasivo ni de habilidades que el modelo no usa (robo, sigilo,
  ciencia, artesanía): la tabla existe, pero ninguna acción del juego las
  dispara todavía.
- Las **prótesis** no penalizan el XP (penalizan la skill efectiva, carril BP);
  `repair` está listo pero sin UI hasta que exista la prótesis jugable.
- La curva es una propuesta: si el juego se siente lento o rápido, se ajustan
  `BASE_COST`, `COST_LINEAR` y `COST_QUAD` en un solo sitio.

## 9. Tests

```bat
& "%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_progression.gd
```

`test_progression.gd` (**132 checks**): catálogo de 33 skills; curva monótona en
los 99 escalones y con tope; ida/vuelta total↔nivel; XP por acción y por pelea;
`effective_skill` mejora tras subir; tope 100; errores de entrada; HUD; guardado
con `skills`, doble pasada, guardado viejo sin el bloque y bloques corruptos.

**Nombre para el lanzador:** `test_progression.gd` (suite nueva).
