# M1 — prótesis de miembro (carril BP)

> Carril BP, 2026-11-29. Cierra el hueco que dejó la amputación: una parte con
> `part_severed` no se podía reemplazar. Ahora hay **catálogo de prótesis por
> parte** (`game/data/prosthetics.json`), instalación sobre la parte amputada
> (`Fighter.attach_prosthetic`), efectos en combate, destrucción y
> guardado/carga.
>
> **Lo importante y honesto:** el volcado **no trae prótesis**. Los números de
> este carril son de diseño y van marcados. Lo único medido es qué partes se
> amputan (`type_16`), el ancla de precio (`economy.json`) y el rango de precios.
> Ver §2.

## 1. Comandos

```bat
:: validador del catalogo (exit 0 = ok, 1 = datos mal, 2 = falta un archivo)
python scripts\validate_prosthetics.py

:: sus 14 negativos (13 mutaciones + archivo inexistente)
python scripts\validate_prosthetics.py --self-test

:: todos los validadores del proyecto (ya incluye el de protesis)
python scripts\validate_all.py

:: la suite del carril (277 checks)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_prosthetics.gd

:: todas las suites
re.cmd game -Test
```

`test_prosthetics.gd` **aún no está en `scripts/game.ps1`** (el lanzador lo
edita otro carril). Nombre a añadir: `test_prosthetics.gd`.

## 2. Qué está medido y qué es supuesto

### Medido (sale del volcado)

| Dato | Origen | Uso |
|---|---|---|
| Solo se amputan `left_arm`, `right_arm`, `left_leg`, `right_leg` | `type_16` (`body_parts.json`): `severance = true`, `death = false` | partes que admiten prótesis |
| Ancla de precio `skeleton_repair_kit` = 500 | `economy.json` (categoría `robotics`) | `price = round(500 × price_mult)` |
| Rango de precios 1..120000 y pesos del catálogo | `economy.json` `items[].base_value` / `weight_kg` | el validador comprueba que los precios/pesos caen dentro |
| `engineer` como skill de instalación | `skills.json` (33 skills) | `requires_skill.id` |

### Supuesto (no hay dato)

`economy.json` solo tiene **dos** items `robotics`
(`skeleton_repair_kit` 500 y `authentic_skeleton_repair_kit` 250): son kits de
reparación, **ninguno es un miembro**. No hay registros de prótesis en el
volcado, así que:

| Supuesto | Por qué |
|---|---|
| `hp_bonus` (0.5 / 1.0 / 1.6) | cuánto aguanta una prótesis no está en el FCS |
| `strength_factor` (0.85 / 1.0 / 1.15) | idem |
| `move_factor` (0.85 / 1.0 / 1.10) | idem |
| `skill_penalty` (−15 % / −5 % / 0 en brazos, −10 % / −3 % / 0 en piernas) | idem; el −15 % de chatarra es el ejemplo del encargo |
| `price_mult` (1 / 3 / 8) | no hay valor de prótesis; se deriva del ancla real |
| `weight_kg` (2.0–4.0) | no hay peso de prótesis |
| `requires_skill` (0 / 25 / 50) | que haga falta ingeniería es diseño; el volcado no lo dice |
| **Que una prótesis destruida se pierda** y el miembro vuelva a estar amputado | comportamiento **documentado** de Kenshi, **no medido** en el volcado |
| Penalizaciones y factores **multiplican** si hay varias prótesis | no hay regla medida de apilado |
| `skill_penalty` solo afecta a skills físicas (`PHYSICAL_SKILLS`) | no hay tabla de qué skill toca cada miembro |

El validador obliga a que `meta.status` sea `supuesto`, así que una sesión futura
no puede publicar estos números como medidos sin cambiar el dato a propósito.

## 3. Catálogo (12 entradas = 4 partes × 3 tiers)

`hp_bonus` es la **fracción de la capacidad base de la parte** que añade la
prótesis. Con 150 de vida, un brazo base son 15 y una pierna 18.75.

| id | parte | hp_bonus | capacidad | fuerza | velocidad | skill | ingeniería | precio | peso |
|---|---|---|---|---|---|---|---|---|---|
| `scrap_left_arm` / `scrap_right_arm` | brazo | 0.5 | 22.5 | ×0.85 | — | −15 % | 0 | 500 | 2.5 |
| `industrial_left_arm` / `industrial_right_arm` | brazo | 1.0 | 30.0 | ×1.00 | — | −5 % | 25 | 1.500 | 3.2 |
| `military_left_arm` / `military_right_arm` | brazo | 1.6 | 39.0 | ×1.15 | — | 0 | 50 | 4.000 | 2.0 |
| `scrap_left_leg` / `scrap_right_leg` | pierna | 0.5 | 28.125 | — | ×0.85 | −10 % | 0 | 500 | 3.0 |
| `industrial_left_leg` / `industrial_right_leg` | pierna | 1.0 | 37.5 | — | ×1.00 | −3 % | 25 | 1.500 | 4.0 |
| `military_left_leg` / `military_right_leg` | pierna | 1.6 | 48.75 | — | ×1.10 | 0 | 50 | 4.000 | 2.6 |

- Izquierda y derecha son **idénticas** en stats (el validador lo exige); solo
  cambia el nombre y la parte.
- Los ids son `tier_parte` para que el emparejamiento sea verificable.
- Nombres en español y genéricos: **sin marcas reales ni nombres de Kenshi**
  (el validador tiene lista negra de marcas y de nombres del juego).
- Los tres tiers suben vida y precio y bajan la penalización (monotonía
  comprobada por el validador).

## 4. Instalación

```
attachable  = parte en {left_arm, right_arm, left_leg, right_leg}
              y part_severed[parte] == true
              y la prótesis declara ESA parte (izquierda/derecha)
              y skill(engineer) >= requires_skill.level
              y la parte no lleva ya otra prótesis
```

```gdscript
f.take_hit(...)                       # el brazo queda amputado (severance)
f.attach_prosthetic("left_arm", "scrap_left_arm")
# {ok: true, part, id, name, part_max_before/after, hp_before/after,
#  requires_skill, skill_level, skill_required}

f.prosthetic_of("left_arm")           # "scrap_left_arm"
f.has_prosthetic("left_arm")          # true
f.prosthetic_ids()                    # ["scrap_left_arm"]
f.prosthetic_text()                   # "brI scrap_left_arm"
f.detach_prosthetic("left_arm")       # vuelve a ser un muñón
```

Reglas de rechazo (`ok = false` y **no cambia nada**):

| caso | error |
|---|---|
| parte sana | `parte sana: no se instala una protesis en …` |
| parte que no se amputa (cabeza/pecho/estómago) | `parte sin protesis: …` |
| id desconocido | `protesis desconocida: …` |
| prótesis de la otra parte | `la protesis X es para right_arm, no para left_arm` |
| ya lleva una | `la parte … ya lleva protesis (…)` |
| ingeniería insuficiente | `ingenieria insuficiente: … pide 25 y hay 10` |

Al instalar: la parte recibe una **capacidad nueva** (`part_max × (1+hp_bonus)`)
y su daño vuelve a 0 (el miembro llega entero), así que la vida sube lo que
estuviera dañado el muñón. La parte **sigue marcada como amputada**
(`is_severed`): es la anatomía real; lo que cambia es que vuelve a ser usable.
`is_collapsed()` deja de ser cierto con una pierna protetizada.

### Desde el inventario

```gdscript
f.pick_up({"id": "scrap_left_arm"})        # el id es un item conocido
f.equip_from_inventory("scrap_left_arm")   # instala y CONSUME 1
f.install_prosthetic_from_inventory("left_leg", "scrap_left_leg")  # parte explícita
```

- Si la instalación falla (parte sana, ya hay prótesis, ingeniería), el item
  **no se consume**.
- **No ocupa slot de armadura**: `armor_by_slot` y `armor_set_text()` no cambian,
  y `armor_slot_for(parte)` sigue devolviendo la pieza que cubría esa parte.
  Una prótesis no es armadura y no tiene calidad 0–100.
- `Fighter.is_known_item()`, `item_weight()` y `inventory_weight()` ya la
  reconocen (peso del catálogo).
- Equipar un arma o una armadura desde el inventario no toca las prótesis.

## 5. Efecto en combate

```
capacidad de la parte  = part_max_base × (1 + hp_bonus)
is_usable(parte)       = part_damage < capacidad      # la prótesis la sostiene
skill física efectiva  = base × facción × Π (1 − skill_penalty)
fuerza efectiva        = effective_skill("strength") × Π strength_factor
velocidad efectiva     = (1 − estómago/heridas) × facción × Π move_factor
ataque                 = skill(arma) × skill_penalty × arm_skill_factor(brazo)
```

- `PHYSICAL_SKILLS` = ataque, destreza, athletics, dodge, defence y las skills
  de arma. **Fuerza va aparte** (`strength_factor`) para no penalizarla dos
  veces; toughness, medic, engineer y robotics **no** se tocan.
- Sin prótesis todos los productos valen 1.0 y el comportamiento es
  **exactamente** el anterior (lo comprueba `test_prosthetics.gd` §9 y siguen
  verdes `test_fighter`, `test_body_parts`, `test_faction_profile` y
  `test_enemy_ai`).

### Daño y destrucción

El daño de un golpe a una parte con prótesis va a `part_damage` como siempre;
la diferencia es que la parte aguanta hasta la capacidad con `hp_bonus`. Al
llegar a ella:

1. la prótesis **se pierde** (`take_hit()` devuelve `prosthetic_lost` con su id);
2. `prosthetics.erase(parte)` y `part_max` vuelve a la base;
3. el miembro queda amputado y **no usable** (`is_severed` sigue);
4. si era una pierna, vuelve el derribo (`is_collapsed`);
5. el daño **no se recorta**: la vida ya lo contó y el muñón queda por encima de
   su capacidad, que es lo que abre el sangrado del miembro perdido.

Esto es la regla de Kenshi documentada (la prótesis destruida no se recupera),
marcada como **SUPUESTO** porque el volcado no permite medirla (§2). No se
modela la reparación de la prótesis (`skeleton_repair_kit` + skill `robotics`):
el item existe en `economy.json` pero queda fuera de este carril.

`detach_prosthetic()` es la salida voluntaria: deja el muñón con
`part_damage = capacidad base`, baja la vida y **no** devuelve el item al
inventario (no hay botín de prótesis).

## 6. Persistencia: decisión de esquema

`prosthetics` va **dentro del bloque `combat`**, como clave nueva:

```json
{
  "player": {
    "combat": {
      "version": 1,
      "part_severed": {"left_arm": true, "...": false},
      "prosthetics": {"left_arm": "scrap_left_arm"},
      "...": "..."
    }
  }
}
```

**No se sube `COMBAT_STATE_VERSION` ni la versión del archivo** (sigue 2). La
clave es **opcional al cargar**:

- ausente o `null` → se carga sin prótesis (un guardado anterior al carril vale);
- presente → se valida **entera** antes de aplicar: parte amputable, id de
  texto, id conocido de **esa** parte y parte marcada como amputada en el mismo
  bloque. Cualquier incoherencia → `load_combat()` devuelve `false` y **no toca
  nada** (la condición es todo-o-nada);
- `GameState` la conoce (`COMBAT_KEYS`) y la pasa al `Fighter`; `metadata()`
  cuenta las prótesis en `prosthetics`.

Por qué no subir la versión: la clave es aditiva y opcional, y subirla obligaría
a una migración v2→v3 (y a tocar los 351 checks de `test_game_state.gd`) sin
ganar nada: un motor viejo que leyera un guardado nuevo ignoraría la clave y
cargaría el resto, y un motor nuevo lee los viejos sin migrar. La decisión queda
también en el comentario de `Fighter.serialize_combat()`.

`reset()` (cuerpo sano) **quita las prótesis** y devuelve las capacidades base:
un miembro intacto no lleva prótesis y `attach_prosthetic()` la rechazaría. Por
eso un guardado v1 migrado (que hace `reset()`) no inventa prótesis.

## 7. Datos, validador y tests

- `game/data/prosthetics.json`: `meta` (medido/supuesto, ancla, rango),
  `parts`, `tiers` y `entries`. Sin exportador: se escribe a mano porque el
  volcado no tiene la tabla.
- `scripts/validate_prosthetics.py` (añadido a `validate_all.py`):
  - cruza el ancla y los precios con `economy.json` (`price = 500 ×
    price_mult`, rango real y pesos dentro del rango real);
  - cruza las partes con `body_parts.json` (`severance`, no `death`);
  - cruza `meta.skill_id` con `skills.json`;
  - exige 12 entradas, ids `tier_parte` únicos, rangos, monotonía por tier,
    simetría izquierda/derecha y ausencia de marcas reales / nombres de Kenshi.
  - `--self-test`: 14 negativos.
- `game/scripts/test_prosthetics.gd`: **277 checks** en 9 bloques (catálogo,
  instalación, efectos, daño/destrucción, desmontaje, serialización,
  guardado/carga, inventario, no-regresión).
- Mientras `test_prosthetics.gd` no esté en `scripts/game.ps1`, **`test_text_pack`
  falla a propósito**: comprueba que toda suite `test_*.gd` está en el lanzador.
  Añadir `'test_prosthetics.gd'` a la lista de `game.ps1` cierra ese check.

## 8. Qué falta

1. **Visual del miembro**: el maniquí no cambia al instalar; no hay malla de
   prótesis ni hueso/material distinto. Es lo primero que se notará en la arena.
2. **NPCs robotizados**: nada del carril de IA mira `prosthetics`; una escuadra
   no lleva prótesis ni las instala. Falta que el perfil de facción/rol decida
   "este rival lleva brazo militar".
3. **Reparación**: `skeleton_repair_kit` (robotics) y la skill `robotics` no se
   usan; una prótesis dañada no se repara, solo se pierde.
4. **Mercado y botín**: las prótesis no están en `economy.json` (no existen como
   item real), así que no salen en tiendas ni en el botín de arena. Habría que
   decidir si se añaden como items propios del juego.
5. **Precio medido**: hoy es `500 × price_mult`; sin registros de prótesis en el
   volcado no hay nada mejor que el ancla.
6. **Penalizaciones medidas**: qué skill paga cada miembro (¿destreza? ¿dodge?
   ¿athletics?) y cuánto es diseño. La lista `PHYSICAL_SKILLS` es el supuesto.
7. **Peso y carga**: el peso de la prótesis cuenta en el inventario, pero una
   vez instalada no pesa (no hay límite de carga modelado).
8. **Interfaz**: la arena no tiene tecla para instalar/desmontar ni muestra la
   prótesis en el HUD (solo `parts_text()` añade `·pro` y `prosthetic_text()`
   existe para cuando se cablee).
9. **HUD/limb**: el mapeo `limb` de la técnica sigue mandando la parte; no hay
   regla de "golpe dirigido a la prótesis" más allá de la parte.
