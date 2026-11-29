# M1 — instancias de arma (tipo × fabricante × modelo)

> Carril Q, 2026-11-29. Une `game/data/weapons.json` (carril B) con
> `game/data/weapon_grades.json` (carril M) y entrega un arma que `damage.gd`
> (carril L/F) consume **sin cambios**. Módulo: `game/scripts/equipment.gd`.
> Test: `game/scripts/test_equipment.gd` (99 checks). Los números de este doc
> salen de los dos JSON; se pueden rehacer a mano.

## 1. Qué es una instancia

Un arma de una partida no es el tipo pelado del catálogo: es el **tipo** (katana,
hacha…) **fabricado por una marca** (Ancient, Edgewalkers…) en un **modelo/grada**
(Rusted Junk, Edge Type 1…). Kenshi lo guarda así: el `WEAPON` trae las stats
base y el `WEAPON_MANUFACTURER` los factores que las deforman.

```
instancia = weapons.json.weapons[id] × weapon_grades.manufacturers[mid] × weapon_grades.materials[gid]
```

Los tres campos son ids (sin espacios). Con ellos se forma el id de instancia
que se guarda en la partida:

```
katana@ancient/refitted_blade
```

`Equipment.instance("katana", "ancient", "refitted_blade")` devuelve el arma ya
escalada; `instance_from_id("katana@ancient/refitted_blade")` la reconstruye.

## 2. API (`game/scripts/equipment.gd`)

| Función | Devuelve |
|---|---|
| `data()` | índices por id: `{grades, weapons, manufacturers, models}`. Se cachea una vez por proceso; `reload()` lo tira. |
| `load_grades(path)` | el JSON entero (`{meta, manufacturers, materials}`) o `{}`. |
| `manufacturers()` | los 10 fabricantes ordenados por nombre, con sus multiplicadores y cuántos modelos/tipos declara. Para el selector. |
| `manufacturer_by_id(id)` | el registro del fabricante o `{}` (con error). |
| `model_by_id(id)` | el registro del modelo o `{}` (con error). |
| `models_for(weapon_id, manufacturer_id="")` | modelos posibles, ordenados por nivel. Sin fabricante filtra por `weapon_type_ids` (selector de botín); con fabricante lista todos los suyos. |
| `instance(weapon_id, manufacturer_id, model_id)` | el arma escalada o `{}`. |
| `instance_from_id("tipo@marca/modelo")` | lo mismo, desde el id guardado. |
| `display_name(arma)` | `"Katana (Ancient, Refitted Blade, nivel 25)"` para el HUD. |

### 2.1 Qué trae la instancia

Es el registro de `weapons.json` **copiado en profundidad** más:

| Campo | Qué es |
|---|---|
| `damage.cut` | `cut` base × `cut_mod` del fabricante |
| `damage.blunt` | `blunt` base × `blunt_mod` |
| `damage.pierce` | igual que el base (ningún fabricante trae modificador de perforante) |
| `weight_kg` | `weight_kg` base × `weight_mod` |
| `strength_required` | **recalculado** = `2 × weight_kg` (con el peso ya escalado) |
| `value` | `value` base × `price_mod`, redondeado a entero — **NO verificado** |
| `price_verified` | `false` siempre (el precio es hipótesis) |
| `instance_id` | `"tipo@fabricante/modelo"` |
| `grade` | fabricante/modelo/nivel y sus mods (ver abajo) |
| `level` | `overall_level` del modelo (0-100; `animal` trae 0) |
| `min_cut` | `min_cut` del fabricante (absoluto, 1), **no aplicado** al daño |
| `applied` | `{cut_mod, blunt_mod, weight_mod, price_mod}` usados |
| `base` | `{damage, weight_kg, strength_required, value}` del catálogo, para auditar |
| `unverified` | lista de lo que es hipótesis (precio, apilado de atk/def, `min_cut`, nivel) |
| `id`, `name`, `category`, `reach`, `attack_mod`, `defence_mod`, `bleed_mult`… | intactos del catálogo |

`grade` = `{manufacturer_id, manufacturer_name, model_id, model_name, level,
chance, cut_mod, blunt_mod, price_mod, weight_mod, min_cut, attack_mod,
defence_mod, overall_scale, scale_length, specular_mult, compatible,
level_known, craft_list_fixed}`.

`grade.compatible` dice si el fabricante declara ese **tipo** de arma en
`weapon_type_ids`. No invalida la instancia: los dos catálogos no se solapan del
todo (Edgewalkers no declara `katana` y aun así el doc de gradas lo usa como
ejemplo). Sirve para avisar, no para bloquear.

### 2.2 Errores

`instance()` devuelve `{}` y avisa con `push_error` si:

- el tipo no está en `weapons.json`,
- el fabricante o el modelo no están en `weapon_grades.json`,
- **el fabricante no produce ese modelo** (la pareja no existe; doc de gradas §6.1).

`models_for()` con un tipo desconocido devuelve `[]` sin error (es un filtro).

## 3. Fórmulas y estado de cada una

| Cálculo | Fórmula | Estado |
|---|---|---|
| corte | `damage.cut × cut_mod` | **medido** (campos de `type_51`; cómo entra en la curva es hipótesis, ver §5) |
| contundente | `damage.blunt × blunt_mod` | **medido** |
| peso | `weight_kg × weight_mod` | **medido** |
| precio | `value × price_mod` | **hipótesis**: el motor lee un `price mod`, pero no se confirmó que sea el del fabricante ni que multiplique a `long.value` (`docs/m1-grades.md` §5.2) |
| fuerza requerida | `2 × weight_kg` escalado | **medido** (`docs/m1-formula-ghidra.md` §4.4, `docs/m1-equipo.md` §7) |
| `attack_mod` / `defence_mod` | **no se apilan** | hipótesis abierta: la regla (suma, gana el mayor, uno solo) no está verificada (§5.5). Se conservan los del arma; los del modelo viajan en `grade` |
| `min_cut` del fabricante | **no se aplica** | el suelo de daño lo pone `constants.json`; dónde entra el `min cut damage` no se localizó (§5.4) |
| `overall_level` | se expone, no multiplica | nivel de calidad 1-100, no stat de daño (§5.3) |
| escalas / `specular_mult` | solo viaja en `grade` | visuales; el alcance es `long.length`, no `scale_length` (§5.6) |

Requisito de fuerza: se **recalcula** en vez de heredarlo. Si se heredara el del
arma base, `weight_mod` no tendría ningún efecto sobre el penalizador de fuerza
y el mínimo de corte de `damage.gd` nunca cambiaría.

## 4. Ejemplos numéricos

Katana base (`weapons.json`): corte 1.0, contundente 0.0, 2.0 kg, fuerza 4.0,
valor 500, `attack_mod` +4, `defence_mod` −4.

| fabricante | modelo | nivel | `cut_mod` | `weight_mod` | `price_mod` | corte | peso | fuerza | valor |
|---|---|---|---|---|---|---|---|---|---|
| `unknown` | Rusted Junk | 5 | 1.0 | 1.0 | 0.3 | 1.0 | 2.0 | 4.0 | **150** |
| `ancient` | Refitted Blade | 25 | 0.9 | 0.7 | 0.8 | 0.9 | 1.4 | **2.8** | 400 |
| `edgewalkers` | Edge Type 1 | 70 | 1.1 | 1.0 | 1.4 | **1.1** | 2.0 | 4.0 | 700 |
| `homemade` | Mk I | 50 | 1.0 | 1.0 | 1.0 | 1.0 | 2.0 | 4.0 | 500 |

Con multiplicadores 1.0 (última fila) la instancia es **idéntica** al arma base:
es el invariante que vigila el test.

Hacha de fragmentos (`fragment_axe`): corte 0.3, contundente 1.8, 18.0 kg,
fuerza 36.0, valor 550. Con `ancient` / Mid-Grade Salvage (nivel 15):
corte 0.27, contundente 1.8, **12.6 kg**, **fuerza 25.2**, valor 440.

Efecto en el daño (`damage.gd`, skill 50, fuerza 50, sin armadura):

| arma | corte |
|---|---|
| katana base | 30.0 |
| katana Edgewalkers / Edge Type 1 | **31.5** |
| katana Ancient / Refitted Blade | **28.5** |

La subida no es del 10 % en el daño final: `cut_mult` entra lineal dentro de `t`
y la curva es un `lerp` entre 15 y 75 (`docs/m1-formula-ghidra.md` §4.1). Con el
mismo portador y poca fuerza, el hacha Ancient pega **menos contundente** que la
base porque pesa menos (`1.5 × fuerza × peso`).

## 5. Cómo lo consume `fighter.gd` / `Damage` (cableado, carril AO)

`Damage` **no cambió**: la instancia tiene **las mismas claves** que el registro
de `weapons.json` que ya consume.

- `Damage.hit(instancia, armadura, "chest", skill, consts, fuerza)` y
  `Damage.weapon_damage(...)` leen `damage.cut/blunt/pierce` y `weight_kg`; con
  el peso escalado, el contundente y el suelo de corte salen con la grada.
- `Damage.strength_required(instancia)` devuelve el requisito **recalculado**
  (hace `weapon.has("strength_required")` y lo usa tal cual).
- `Damage.is_unarmed()` sigue mirando `category`: `fists` sigue siendo desnudo
  aunque se le ponga marca (no se instancia en la práctica).

En `fighter.gd`:

| API | Qué hace |
|---|---|
| `equip_weapon_instance("tipo@marca/modelo")` | `Equipment.instance_from_id` y deja `weapon` + `weapon_id` (el **id de instancia**). También acepta el `Dictionary` de `Equipment.instance`. Si el id o la pareja no existen devuelve `false` y **no** toca el equipo anterior. |
| `equip_weapon_grade(tipo, marca, modelo)` | atajo: `Equipment.instance` + `equip_weapon_instance`; `false` si la pareja no existe (`docs/m1-grades.md` §6.1) |
| `equip("tipo@marca/modelo")` | `equip()` detecta el id de instancia (`is_instance_id`, con `@` y `/`) y lo enruta; un id de catálogo sigue igual |
| `weapon` / `weapon_id` | la instancia (lo que se pasa a `Damage`) y el id de instancia que hay que persistir |
| `weapon_text()` | línea de HUD: `id@marca/modelo` + `Equipment.display_name()` (`Katana (Ancient, Refitted Blade, nivel 25)`) |

La armadura va por el mismo camino: `equip_set()` acepta `{slot: id}`,
`{slot: {id, quality}}`, `[{id, quality}]` y el id guardado
(`"armoured_rags@70"`); con calidad usa `Equipment.armor_instance`
(`docs/m1-armor-grades.md` §4) y `armor_for(part)` devuelve la pieza instanciada.

La arena (`arena_model.gd`) lo usa en `_equip_demo`: katana
`katana@ancient/refitted_blade` (nivel 25) y el set por defecto a calidad 70,
tanto P1 como cada miembro de la escuadra (`docs/m2-combate.md` §1.9).

Nada de esto toca `game/data/`: las instancias que devuelve `Equipment` son
copias en profundidad (lo vigila la suite 24,
`game/scripts/test_fighter_equipment.gd`, 124 checks).

## 6. Lo que falta (antes de usar esto en una partida real)

1. **Ghidra**: confirmar que `cut damage mod` del fabricante multiplica al
   `cut damage multiplier` del arma al cargar el registro (hipótesis de
   `docs/m1-grades.md` §6.3) y dónde entra `min cut damage`.
2. **Ghidra**: cómo se apilan `attack_mod` / `defence_mod` del modelo con los del
   arma, y si `price_mod` multiplica a `value`. Hasta entonces el precio va con
   `price_verified: false` y los mods de skill solo en `grade`.
3. **Botín**: elegir `(fabricante, modelo)` con `models_for()` + `chance`
   (hoy 100 en todas las referencias, así que no discrimina) y crear la instancia
   con `equip_weapon_grade()`; la arena de momento clava Ancient / Refitted
   Blade (nivel 25) como equipo de demo.
4. **Inventario real**: no hay mochila ni equipo por personaje. `Fighter` guarda
   `weapon` / `armor_by_slot` en memoria y `weapon_id` / `armor_id` ya son ids de
   instancia listos para guardar, pero nada los serializa ni los cambia al
   recoger botín.
5. **Fabricación**: el nivel de la grada (y la calidad de la armadura) lo genera
   el juego al fabricar o comprar; esa fórmula no está medida
   (`docs/m1-armor-grades.md` §8.1). Hasta entonces la demo clava nivel 25 y
   calidad 70.
6. **Validación de datos**: si se regenera `weapon_grades.json`, correr
   `python scripts\validate_weapon_grades.py`; el test no sustituye al validador
   (comprueba el contrato del módulo, no la coherencia del volcado).

## 7. Verificación

```bat
:: la suite sola
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_equipment.gd

:: el cableado en el luchador (suite 24)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_fighter_equipment.gd

:: todas
re.cmd game -Test
```

Cubre: las tres tablas cargan y los conteos cuadran (48 tipos, 10 fabricantes,
29 modelos), multiplicadores 1.0 == base, Ancient cambia corte/peso/fuerza,
Edgewalkers sube el corte y `Damage.cut_damage` lo nota, el catálogo no se muta
(ni por referencia), ids desconocidos y parejas imposibles, `price_mod`
documentado, `models_for()` no vacío y ordenado, `strength_required` recalculado
y consumido por `Damage.strength_required`, `Damage.hit()` con una instancia y
`instance_from_id()`.
