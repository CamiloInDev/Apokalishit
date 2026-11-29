# M1 — skills, plantillas de stats y stats de raza

> Generado por el **carril G** (atributos/skills) el 2026-11-29. Fuente: la copia
> local de los volcados en `re/kenshi/dumps/` (fuera de git; se regeneran con
> `docs/kenshi-datos.md`). No se copia contenido de Kenshi: solo **nombres de
> campo, ids y valores numéricos**. Las descripciones del esquema local se leen
> para clasificar, pero **no** se escriben aquí.
>
> Este documento es autosuficiente: con él se regeneran los tres JSON sin
> preguntarle nada a nadie.

## 1. Comandos

```bat
:: regenerar los tres JSON desde el volcado
python scripts\export_skills_json.py

:: validarlos (0 = ok, 1 = datos mal, 2 = falta un archivo)
python scripts\validate_skills.py

:: probar los 16 casos negativos del validador (0 = los detecta todos)
python scripts\validate_skills.py --selftest
```

Salida esperada del validador: `33` skills, `51` plantillas de `62` registros,
rango `0.0 .. 3000.0`, `54` razas, `647` plantillas de PNJ, `== SKILLS OK ==`,
exit 0. Con `--selftest`: `== SELFTEST OK (0 fallos) ==`.

Salidas: `game/data/skills.json`, `game/data/stat_presets.json`,
`game/data/race_stats.json`.

## 2. Qué hay realmente en el volcado

| Archivo | typecode | Qué es | Registros (base + mods) |
|---|---|---|---|
| `stats.csv` | **25** | `STATS`: plantillas de habilidad de PNJ | 24 + 38 = **62** |
| `type_7.csv` | **7** | `RACE`: multiplicadores raciales | 20 + 79 = **99** |
| `squads.csv` | **1** | **`CHARACTER`**: plantillas de PNJ (nombre engañoso) | 134 + 854 = **988** |
| `stats.csv` de `mods/Dialogue/` | 25 | build **viejo** del editor: 53 columnas | 20 |

Tres cosas que hay que saber antes de tocar esto:

1. **`squads.csv` no son escuadras**: es `CHARACTER` (59 campos del esquema, 52
   columnas en base). Las escuadras de verdad están en `type_52.csv`. El
   catálogo de mecánicas ya avisaba que cuatro nombres de archivo mienten.
2. **`gamedata.base` no es prístino**: contiene registros cuyo `strid` apunta a
   `gamedata.quack` y a otros mods (`stick_people.mod`, `chareditor.mod`…). Es
   la instalación del usuario, ya fusionada; da igual, la fusión es por `strid`.
3. **`mods/Dialogue/stats.csv` viene de un build viejo**: trae 17 campos que ya
   no existen en el esquema actual (`float.xp`, `float.evasion`,
   `float.sword skill`, `long.free attribute points`…). Se **leen, se cuentan y
   se ignoran**: no son parte de las 33 skills. Los nombres están en
   `skills.json → meta.legacy_fields` para que nadie los confunda con skills.

Los `.mod` guardan **solo los campos cambiados**. En el CSV eso se ve como
celdas vacías (`retired soldier` de `rebirth.mod` solo trae `katana=10`,
`athletics=25`… y el resto en blanco). Una celda **vacía no es un cero**: es
"sin cambio". Un `0.0` explícito sí es un valor (p. ej. `engineer=0` en varias
plantillas).

## 3. Cómo se regenera

`scripts/export_skills_json.py`, sin dependencias:

1. Lee la cabecera de `stats.csv` de base: son las **33 columnas `float.*`** del
   esquema actual. Cualquier columna de más en un mod cae en `legacy_fields`.
2. Fusiona **por `strid` y campo a campo** en el orden
   `gamedata.base → rebirth.mod → Newwworld.mod → Dialogue.mod`
   (`MOD_ORDER` en el script). Gana el **último que define** el campo; cada
   colisión se guarda con el valor de antes y el de después en
   `stat_presets.json → meta.merge.conflicts`.
   Ese orden es el del volcado (`docs/kenshi-datos.md`): el `mods.cfg` del
   juego es del perfil del usuario y **no** lista estos tres mods, así que no
   hay orden oficial que copiar. Si la partida carga en otro orden, se cambia
   `MOD_ORDER` y se regenera.
3. Redondea los flotantes a 3 decimales (limpia el ruido de float32:
   `0.10000000149011612` → `0.1`).
4. `id` = slug del nombre (`Heavy Iron Club` → `heavy_iron_club`). Si dos
   registros producen el mismo slug (`Doctor` está en base y en
   `rebirth.mod`), el segundo lleva sufijo `_2`. **No se descarta ninguno.**
5. Los `ref.stats` de las plantillas de PNJ se resuelven a ids de
   `stat_presets.json`; los `ref.race` a ids de la lista de razas. El texto
   crudo (`strid|…`) se conserva en `stats_ref_raw` / `race_ref_raw`.
6. Si un valor no cuadra, **no inventa**: avisa por pantalla y deja el campo en
   `null` (solo puede pasar en razas/PNJ; hoy no pasa).

## 4. `skills.json` — el catálogo

`meta` lleva `version`, `generated_by`, `source`, `counts` (`skills`,
`by_tipo`, `by_familia`), `familia_tipo`, `field_types` (`float`, rango
declarado `0-100`, valor por defecto `1.0`), `legacy_fields` y `notes`.

| Campo | Tipo | Origen |
|---|---|---|
| `id` | str | slug del campo sin el prefijo `float.` |
| `name` | str | el nombre del campo tal cual (`heavy weapons`, `toughness2`) |
| `familia` | str | grupo temático (tabla de abajo) |
| `raw_field` | str | la columna exacta del FCS (`float.heavy weapons`) |
| `tipo` | str | `combate` \| `atributo` \| `no_combate` \| `sin_clasificar` |

**Regla de clasificación**: `familia` solo se asigna cuando el nombre del campo
lo dice o cuando es la categoría de arma que el propio `weapons.json` ya usa
(`katanas`, `sabres`, `blunt`, `hackers`, `heavy`, `polearm`). Si el nombre no
dice nada, `sin_clasificar`. **No hay una skill de bloqueo**: `block_chance`
sale de `defence` (§7).

### Las 33 skills

| id | name | familia | tipo |
|---|---|---|---|
| `armour_smith` | armour smith | artesania | no_combate |
| `assassin` | assassin | sigilo | no_combate |
| `athletics` | athletics | movimiento | no_combate |
| `attack` | attack | combate_base | combate |
| `blunt` | blunt | armas_cuerpo | combate |
| `bow` | bow | armas_rango | combate |
| `bow_smith` | bow smith | artesania | no_combate |
| `cooking` | cooking | produccion | no_combate |
| `defence` | defence | combate_base | combate |
| `dexterity` | dexterity | atributos | atributo |
| `dodge` | dodge | combate_base | combate |
| `engineer` | engineer | tecnica | no_combate |
| `farming` | farming | produccion | no_combate |
| `ff` | ff | sin_clasificar | sin_clasificar |
| `hackers` | hackers | armas_cuerpo | combate |
| `heavy_weapons` | heavy weapons | armas_cuerpo | combate |
| `katana` | katana | armas_cuerpo | combate |
| `labouring` | labouring | produccion | no_combate |
| `lockpicking` | lockpicking | robo | no_combate |
| `medic` | medic | medicina | no_combate |
| `perception` | perception | atributos | atributo |
| `poles` | poles | armas_cuerpo | combate |
| `robotics` | robotics | tecnica | no_combate |
| `sabres` | sabres | armas_cuerpo | combate |
| `science` | science | tecnica | no_combate |
| `stealth` | stealth | sigilo | no_combate |
| `strength` | strength | atributos | atributo |
| `swimming` | swimming | movimiento | no_combate |
| `thievery` | thievery | robo | no_combate |
| `toughness2` | toughness2 | atributos | atributo |
| `turrets` | turrets | armas_rango | combate |
| `unarmed` | unarmed | artes_marciales | combate |
| `weapon_smith` | weapon smith | artesania | no_combate |

Conteos: **combate 12** (3 de `combate_base` + 6 de `armas_cuerpo` + 2 de
`armas_rango` + `unarmed`), **atributo 4**, **no_combate 16**, **sin_clasificar 1**.

Decisiones discutibles, a propósito:

| Campo | Elección | Por qué |
|---|---|---|
| `ff` | `sin_clasificar` / `sin_clasificar` | el nombre son dos letras; el esquema local lo describe como puntería (rango), pero no se puede afirmar por el nombre y no se transcribe la descripción |
| `turrets` | `armas_rango` | una torreta es un arma de emplazamiento; si se prefiere, mover a `sin_clasificar` es una línea de `SKILL_CLASS` + regenerar |
| `toughness2` | `atributos` | el nombre lleva el `2` del esquema, pero es toughness |
| `dexterity`, `strength`, `perception` | `atributo`, no `combate` | son rasgos que escalan, no habilidades de arma; el combate los consulta por separado |

## 5. `stat_presets.json` — plantillas

`meta` lleva `counts` (`records_read` 62, `after_merge` 51, `by_source` por
fuente **primaria**, `records_by_source` por fichero leído,
`merged_from_several` 11, `templates_empty` 2, `presets_with_out_of_range` 2,
`values_out_of_range` 14, `linked_characters` 201), `merge` (`order`, `rule`,
`conflicts`), `skills` (ids en el orden de `skills.json`), `value_range`
(`min`, `max`, `declared`, `default`, `by_skill` con mínimo y máximo por skill),
`outliers` y `notes`.

Una entrada por `strid` fusionado (51):

| Campo | Tipo | Origen |
|---|---|---|
| `id` | str | slug del nombre, sufijo `_2` si se repite |
| `name` | str | `name` del registro (`maxxed`, `retired soldier`, `60`…) |
| `strid` | str | `<n>-<fichero>` |
| `source` | str | primer fichero que trae el registro |
| `sources` | list[str] | todos los que lo tocan (base + mods) |
| `values` | dict | `{skill_id: 0..100}`; hoy las 33 en todas (los outliers de los mods llegan a 3000, ver abajo) |
| `template_empty` | bool | todas las skills en `1.0` (plantilla sin asignar) |
| `out_of_range` | list[str] | skills con valor `> 100` |
| `used_by_characters` | int | plantillas de PNJ (`CHARACTER`) cuyo `ref.stats` apunta aquí |

### Conteos y rango real

- 62 registros leídos → **51 plantillas** (11 registros son el mismo `strid` en
  base + mod).
- Origen primario: `gamedata.base` 24, `Dialogue.mod` 18, `rebirth.mod` 9,
  `Newwworld.mod` 0 (sus 2 registros ya venían de `rebirth.mod`).
- **Rango real 0.0 – 3000.0**. El esquema declara `[0, 100]` y el suelo `1.0`.
  Los 14 valores fuera de rango están en dos plantillas de mods de trampa:
  `10000_experience` (5 armas a 3000, y 150–300 en atributos y skills de
  servicio) y `tinfist` (`unarmed=110`). **No se recortan**: se conservan y se
  marcan en `out_of_range` + `meta.outliers`, y el validador exige que todo
  valor `> 100` esté declarado.
  Para el juego, `damage.gd` ya recorta la skill a `1..99`
  (`skill_factor`), así que un 3000 no rompe nada.
- **2 plantillas vacías** (las 33 skills en `1.0`): `1` y `new_character_stats`.
  Se respetan tal cual y se marcan; son plantillas del editor, no PNJ.
- `0.0` es un valor real (no un vacío): aparece en 13 plantillas, casi siempre
  en `engineer`/`medic`/`science`/`labouring` y en el `blunt` de los animales.

### Las 11 colisiones base/mod (y por qué importa el orden)

| plantilla | strid | campos | ejemplo |
|---|---|---|---|
| `10` | `218-gamedata.base` | 13 | `katana 10 → 5` (rebirth) |
| `15` | `1390-gamedata.base` | 11 | `attack 15 → 10` |
| `30` | `467-gamedata.base` | 9 | `toughness2 1 → 30` |
| `retired soldier` | `1989-gamedata.base` | 5 | `katana 20 → 10`, `athletics 1 → 25` |
| `strong60 25` | `2734-gamedata.base` | 3 | `unarmed 25 → 15` |
| `beginner thief start` | `5215-gamedata.base` | 2 | `thievery 20 → 10` |
| `theif` | `14493-rebirth.mod` | 4 | `katana 10 → 20` |
| `10000 experience` | `46064-Newwworld.mod` | 5 | `katana 300 → 3000` (Newwworld) |
| `Fast but mostly average` | `51009-Newwworld.mod` | 2 | `dexterity 20 → 28` |
| `hire gunner` | `53483-Dialogue.mod` | 1 | `turrets 40 → 50` |
| `Ludin` | `63355-Dialogue.mod` | 12 | `assassin 50 → 20` |

Es decir: **el resultado no es "base puro"**. Si se quiere ver la base sin mods,
se filtra por `sources == ["gamedata.base"]` o se cambia `MOD_ORDER`.

## 6. `race_stats.json` — razas y plantillas de PNJ

Dos listas, con la misma fusión por `strid` que las plantillas.

`meta` lleva `counts` (`races` 54 de 99 registros, `characters` 647 de 988,
`characters_with_stats_ref` 201, `characters_with_race_ref` 289, y el desglose
`*_records_by_source`), `merge`, `character_fields` y `enums`.

### `races` (54)

| Campo | Origen | Rango visto |
|---|---|---|
| `is_robot` | `bool.is robot` | 12 razas |
| `self_healing` | `bool.self healing` | 19 |
| `playable` | `bool.playable` | 22 |
| `combat_move_speed_mult` | `float.combat move speed mult` | 0.6 – 5.0 (1.0 = humano) |
| `dexterity_mult` | `float.dexterity` | 0.8 – 1.2 |
| `strength_mult` | `float.strength` | 0.8 – 1.2 |
| `extra_attack_slots` | `long.extra attack slots` | 0 – 3 (15 razas > 0) |
| `speed_min_skill` | `long.speed min skill` | 35 – 170 |
| `speed_max_skill` | `long.speed max skill` | 35 – 170 |
| `heal_stat_raw` | `long.heal stat` | 6 / 9 / 14 (enum sin tabla) |
| `max_blood` / `min_blood` | `float.max blood` / `min blood` | 50 – 5000 / 20 – 1000 |
| `bleed_rate` | `float.bleed rate` | 0.01 – 1.0 |
| `hunger_rate` | `float.hunger rate` | 0.0 – 10.0 |
| `stats_good_raw` | `long.stats good0..6` | enteros crudos |
| `stats_bad_raw` | `long.stats bad0..9` | enteros crudos |

`dexterity`/`strength` son **multiplicadores**, no valores absolutos: los
nombres del JSON llevan `_mult` y los valores se mueven en 0.8–1.2 con el
humano en 1.0. El 1.2 de las colmenas se aplica sobre la skill resultante.
`extra_attack_slots` **se suma** al máximo global de atacantes simultáneos: es
la pieza que hace que un `leviathan` (3) no sea "otro PNJ más" en el 1 vs N.

### `characters` (647)

`CHARACTER` no trae las 33 skills: trae **niveles** y una referencia a la
plantilla.

| Campo | Origen | Nota |
|---|---|---|
| `stats_preset` | `ref.stats` (→ `strid`) | `null` si no hay; 201 lo tienen |
| `stats_ref_raw` | `ref.stats` crudo | `strid\|0\|100\|0` |
| `combat_stats` | `long.combat stats` | nivel base de las skills de combate |
| `ranged_stats` | `long.ranged stats` | ídem rango |
| `stealth_stats` | `long.stealth stats` | ídem sigilo |
| `unarmed_stats` | `long.unarmed stats` | ídem desarmado y esquiva |
| `strength` | `long.strength` | ídem fuerza |
| `stats_randomise` | `long.stats randomise` | margen `±N` que se sortea; 0 = sin sorteo |
| `armour_grade_raw` | `long.armour grade` | enum crudo 0–5 |
| `armour_upgrade_chance` | `long.armour upgrade chance` | 0–100 % de subir un grado |
| `race_ids` | `ref.race` (→ lista) | 289 plantillas con raza |
| `race_ref_raw` | `ref.race` crudo | puede traer varias razas con peso |

**La regla de generación de un PNJ** (la dice el propio esquema del FCS y está
resumida en `meta.character_fields`):

1. Si `stats_preset` **no** es `null`: se parte de esas 33 skills.
2. Si es `null`: se parte de `combat_stats` (y `ranged_stats`,
   `stealth_stats`, `unarmed_stats`, `strength` según el tipo de PNJ) como
   nivel plano.
3. Se sortea `±stats_randomise` sobre el resultado.
4. Se aplican los multiplicadores de la raza (`dexterity_mult`,
   `strength_mult`).

Eso es lo que convierte 51 plantillas en cientos de PNJ distintos. 58
plantillas no tienen ni preset ni ningún nivel > 0: quedan al mínimo (1.0).

Los `stats_good_raw` / `stats_bad_raw` de raza y el `heal_stat_raw` son
**enums `StatsEnumerated` sin tabla**: se guardan crudos. Evidencia de que el
enumerado existe pero no su orden: `heal stat` vale 9 en los humanos y 6 en
los esqueletos, y `Human` tiene 4 en `stats_good0`. Sin la tabla no se traduce
a nombres; inventarla sería peor que dejarla cruda.

## 7. Limitaciones

1. **No hay tabla de enums.** `StatsEnumerated` (heal stat, stats good/bad) y
   `ArmourRarity` (`armour_grade_raw`) se guardan como enteros. Con el binario
   se pueden resolver; con los CSV, no.
2. **No hay skills de bloqueo ni de ataque por tipo de arma**: el bloqueo se
   deriva de `defence` (mecánica `block_chance` del catálogo: base 70 y ±12/15
   por 10 niveles de diferencia). Aquí están los insumos (`attack`, `defence`,
   `dodge`), no la fórmula.
3. **El rango declarado no es el rango real.** El esquema dice `0-100`, el suelo
   es `1.0` y los mods llegan a 3000. No se recorta: el consumidor decide.
4. **No hay descripciones.** El repo es público y las descripciones son texto de
   Kenshi; solo se reutilizan nombres de campo, ids y números.
5. **`ff` queda sin clasificar** (y `turrets` en rango por criterio, no por
   nombre). Es la única concesión de la taxonomía.
6. **El orden de mods no es el del juego.** `mods.cfg` del usuario no lista
   `rebirth`/`Newwworld`/`Dialogue`; se usa el orden del volcado y las 11
   colisiones quedan documentadas arriba.
7. **`gamedata.base` no es prístino** (trae registros de `gamedata.quack` y de
   otros mods). La fusión por `strid` lo tolera, pero "base" aquí significa "lo
   instalado", no "lo que vino con el juego".
8. **Los ids no son estables si se renombran registros**: `_2`, `_3` dependen
   del orden alfabético. Si un mod añade un `Doctor`, los sufijos se corren.
9. **`race_stats.json` pesa ~370 KB** porque incluye las 647 plantillas de PNJ.
   Si M1 no las necesita, se puede recortar a `races` sin tocar el exportador
   (o cargar solo el trozo que interese). Se dejan completas por la misma regla
   que el equipo: "todas las filas, las raras también".

## 8. Qué consume ya el juego: **nada**

Verificado en este worktree (2026-11-29):

- Ningún script de `game/scripts/` abre `skills.json`, `stat_presets.json` ni
  `race_stats.json`. `Damage` (M1) lee `constants.json`, `weapons.json` y
  `armors.json`, y recibe la skill como **un `float` suelto**
  (`skill_damage(kind, skill, consts)`).
- `technique_selector.gd` filtra por `min_skill`/`max_skill` sobre ese mismo
  `float`; el valor lo pasa quien llama (la arena usa el valor por defecto), no
  una plantilla.
- La arena (`arena.gd`) no tiene HP ni skills: el bloqueo es un interruptor del
  jugador.

Es decir: estos tres JSON son **datos listos**, no código enchufado. El primer
consumidor natural es `block_chance` (necesita `attack` y `defence` de dos
combatientes) y el generador de PNJ de M2 (necesita `stat_presets` + `race`).

## 9. Qué haría falta de fuera

**De Ghidra (carril F)** — no lo toqué:

1. La tabla de `StatsEnumerated`: qué número es cada skill. Sin ella,
   `heal_stat_raw` y `stats_good_raw`/`stats_bad_raw` no se pueden aplicar.
2. Cómo se combinan `combat_stats` + `stats_randomise` + multiplicadores de
   raza: ¿el sorteo es uniforme?, ¿se aplica antes o después del multiplicador?,
   ¿hay tope en 100?
3. Qué significan los enteros de una referencia (`ref.stats` es
   `strid|0|100|0`): el `100` del medio parece un peso o probabilidad, pero no
   está identificado; el mismo formato de 4 partes usan `ref.race` y
   `ref.weapons` con otros valores.
4. El orden de `ArmourRarity` (0-5) para `armour_grade_raw`.

**Del carril A** — lo mínimo para que esto se vea:

1. Un `fighter.gd` con las 33 skills (o al menos `attack`, `defence`, `dodge`,
   `toughness2`, la skill del arma) y HP.
2. Que el bloqueo deje de ser un booleano y consulte `block_chance` con las
   skills de los dos combatientes.
3. Un PNJ de prueba que cargue una plantilla (`maxxed` y `20` son buenos
   extremos) para comparar el feel.

**Del carril B**: nada bloqueante. `weapons.json` ya da la categoría
(`katana`, `sabres`…) que mapea 1:1 con los ids de skill de arma; falta que
alguien haga ese mapeo cuando el daño use skills (hoy `damage.gd` recibe un
número).

## 10. `scripts/validate_skills.py`

Solo librería estándar. Comprueba:

- JSON legible (rechaza `NaN`/`Infinity`/`1e400`) y forma `{"meta":…, lista}`.
- Campos obligatorios y tipos de las tres tablas; avisa de campos no declarados.
- `id` único y slug; `name` no vacío; `strid` sin separadores de referencias.
- En skills: `raw_field` con prefijo `float.`, `raw_field` → `id` coherente,
  `familia` conocida, `tipo` = el que corresponde a la familia, `name`/`id`/
  `raw_field` únicos, `meta.counts` y `meta.familia_tipo` cuadran.
- En plantillas: `meta.skills` igual (ids y orden) a `skills.json`; `values`
  cubre las 33 y no inventa skills; `0 ≤ valor ≤ 100` salvo valor declarado en
  `meta.outliers` y listado en `out_of_range`; `template_empty` = todo `1.0`;
  `used_by_characters` cuadra con `race_stats.json`; `meta.counts.by_source`
  suma `after_merge` y `records_by_source` suma `records_read`; cada conflicto
  apunta a un `strid` conocido, con ≥2 fuentes y diferencias reales; los
  mínimos/máximos por skill y globales se recalculan de los datos.
- En razas/PNJ: multiplicadores > 0, `speed_min ≤ speed_max`,
  `max_blood ≥ min_blood`, `armour_upgrade_chance` en 0–100, `stats_preset` y
  `race_ids` resuelven contra las otras listas, conteos de `meta` cuadran.
- `--selftest`: 15 mutaciones (id duplicado, familia inventada, tipo incoherente,
  `raw_field` que no cuadra, conteo mal, valor >100 sin declarar, skill
  inexistente, skill que falta, `template_empty` mentiroso, orden de skills
  cambiado, conflicto con strid falso, id de raza duplicado, `stats_preset`
  inexistente, `speed_min > speed_max`, `race_ids` con raza falsa) + un JSON con
  `NaN`. Sale 0 solo si el validador detecta **todos**.
- Salida: `== SKILLS OK ==` (0), `== SKILLS FALLA ==` (1) o
  `== SKILLS FALLA ==` (2 si falta un archivo).
