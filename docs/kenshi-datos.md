# Kenshi — datos extraídos

Todo lo de esta carpeta sale de **tu copia local** y no se redistribuye: son tablas
derivadas para estudiar mecánicas.

## Cifras

| Fuente | Contenido |
|---|---|
| `gamedata.base` | **9.399 registros** en 67 typecodes |
| `Newwworld.mod` | 2.511 registros |
| `rebirth.mod` | 8.571 registros (incluye 44 `COMBAT_TECHNIQUE`, 122 `ANIMATION`, 18 `ANIMATION_EVENT`) |
| `Dialogue.mod` | 39.077 registros |
| `fcs.def` | **74 tipos, 1.876 campos** con descripción oficial |
| `.skeleton` (365 archivos) | **564 animaciones** con duración real (20,6 min de animación) |
| Técnicas de combate únicas | **44** (34 ataques, 10 bloqueos), 100 % con animación resuelta |

## Archivos

| Archivo | Qué es |
|---|---|
| `records.jsonl` | todos los registros de `gamedata.base`, uno por línea |
| `combat_techniques.csv` | `COMBAT_TECHNIQUE` crudos (16 base + 44 rebirth) |
| `combat_timings.csv` | **la tabla de tiempos**: segundos absolutos por técnica |
| `anim_all.csv` | 564 animaciones: esqueleto, nombre, duración, tracks |
| `animations.csv` | registros `ANIMATION` (75 en base) |
| `fcs_schema.json` | esquema completo del FCS |
| `fcs_combate.md` | campos de combate/animación en legible |
| `symbols.csv` | 10.265 RVA→nombre de los headers de KenshiLib |
| `mods/rebirth/*` | extracción del mod base `rebirth.mod` |
| `mods/Newwworld/*`, `mods/Dialogue/*` | ídem |

Los `.mod` guardan **solo los campos cambiados**: para usar equipo hay que
fusionar base + mods campo a campo por `strid` (`scripts/export_equipment_json.py`,
ver `docs/m1-equipo.md`). Los nombres de fichero de los volcados los pone el mapa
`EXPORTS` de `scripts/kenshi_extract.py`; los tipos sin alias salen como
`type_<typecode>.csv` (p. ej. `type_3.csv` = ropa, que **no** es `armour.csv`:
ese es typecode 62, funcionalidad de edificios).

## Cómo se calculan los tiempos

Kenshi no guarda segundos: guarda **fracciones del animation**.

```
fraccion   = valor                     si num_frames == 1
           = valor / num_frames        si num_frames  > 1
playback_s = duracion_animacion / anim_speed_mult
tiempo_s   = fraccion * playback_s
```

Campos de `COMBAT_TECHNIQUE` que entran:

| campo | significado |
|---|---|
| `anim name` | animación del `.skeleton` |
| `anim speed mult` | velocidad de reproducción |
| `num frames` | si > 1, los demás valores son números de frame |
| `anim hesitate point` | cuándo se "arrepiente" (amaga) con el arma arriba |
| `anim stop frame 1/2` | **impacto**: dónde se clava el arma |
| `anim blocked frame 1/2` | impacto contra el arma del rival al bloquear |
| `acceptable end time` | a partir de aquí se puede cancelar |
| `events` | eventos de audio/VFX con su % de avance |
| `num techniques` | golpes del combo (hasta 2 animaciones) |
| `power 1/2` | potencia del golpe |
| `attack direction 1/2` | `CUT_DOWNWARD`, `CUT_LEFT`, `CUT_RIGHT`, `THRUST`… |
| `chance` | peso relativo al elegir técnica |

Ejemplo real (fila de `combat_timings.csv`):

```
Cut left        anim=chop left   dur=1.067s  speed=1.55  hesitate=0.344s  impacto=0.688s  fin=0.654s  Attack@0.551s(80%)
Downward combo  anim=downward combo dur=1.733s speed=1.2 hesitate=0.578s  impacto=0.762s  fin=1.372s  Attack@0.578s(40%); Attack 2@0.939s(65%)
```

## Símbolos: 771 candidatos de 7.630

`symbols.csv` cruza las anotaciones `// public RVA = 0x...` de KenshiLib con la
tabla `Steam_1.0.65.br`. Solo **771 RVAs** coinciden exactamente: los headers
están anotados para el build **1.0.68**, no para 1.0.65.

- Son **candidatos**, no verdad confirmada: el spot-check de `0x64560`
  (`AnimationEvent::trigger`) cayó en un stub vacío, así que hay que validarlos
  antes de confiar en ellos (decompile y comparar con la firma).
- Para las ~6.900 restantes hace falta alinear los dos builds (Version Tracking
  de Ghidra o diff de funciones), no un simple offset: se probaron ±0x2000 y
  empeora.

## Reproducir

```bat
re env
cd "%USERPROFILE%\rea-tools\kenshi-modkit"

python "%RE_ROOT%\scripts\kenshi_extract.py" "%K%\data\gamedata.base" "%RE_ROOT%\re\kenshi\dumps"
python "%RE_ROOT%\scripts\kenshi_extract.py" "%K%\data\rebirth.mod"  "%RE_ROOT%\re\kenshi\dumps\mods\rebirth"
python "%RE_ROOT%\scripts\ogre_skeleton.py"  "%K%\data"              "%RE_ROOT%\re\kenshi\dumps\anim_all.csv"
python "%RE_ROOT%\scripts\kenshi_combat.py"
python "%RE_ROOT%\scripts\kenshi_symbols.py" "%USERPROFILE%\rea-tools\RE_Kenshi-src\KenshiLib\Include\kenshi" ^
       "%K%\RE_Kenshi\RVAs\Steam_1.0.65.br" "%RE_ROOT%\re\kenshi\dumps\symbols.csv"
```

(`%K%` = carpeta de Kenshi)

## Límites conocidos

- `fcs.def` describe campos, no valores; los valores están en los CSV.
- Las animaciones sin chunk válido se descartan: 564 es el mínimo garantizado
  (algunos enlaces `0x5000` reutilizan animaciones de otro esqueleto).
- Los eventos de audio son nombres de estado (`Attack`, `Footsteps`), no el
  archivo `.wav` final; el mapeo a sonido está en el motor.
- `Kenshi_x64.exe` de `RE_Kenshi\` está parcheado: no usarlo para mecánicas base.
