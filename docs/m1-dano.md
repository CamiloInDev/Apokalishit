# M1 — daño (esqueleto)

> Estado: **hipótesis con constantes medidas**. El modelo está implementado y
> testeado en `game/scripts/damage.gd` + `game/scripts/test_damage.gd`, pero la
> *forma* de combinar los números aún no está confirmada en el binario. El carril
> F de Ghidra está en ello (`docs/m1-formula-ghidra.md`).

## 1. Qué está medido (no es hipótesis)

Todo sale del registro `GLOBAL CONSTANTS` (`type_27`, `strid` 110-gamedata.quack)
y lo exporta `scripts/export_constants_json.py` a `game/data/constants.json`.
Cada valor guarda su campo de origen en `source_fields`.

| Constante | Valor | Campo del FCS |
|---|---|---|
| daño de corte a skill 1 / 99 | 20 / 100 | `float.cut damage 1` / `float.cut damage 99` |
| daño contundente a skill 1 / 99 | 20 / 100 | `float.blunt damage 1` / `float.blunt damage 99` |
| multiplicador global | 0.75 | `float.damage multiplier` |
| resistencia mín / máx | -0.5 / 0.5 | `float.damage resistance min` / `max` |
| penetración (global) | 1.0 | `float.pierce damage multiplier` |
| sin arma | 1.5 | `float.unarmed damage mult` |
| bloqueo base | 70 | `float.base block chance` |
| bloqueo por 10 niveles | +12 / -15 | `float.block chance increase/reduction per 10levels` |
| peso por punto de fuerza | 20 | `long.weight strength diff 1x` |
| tope del penalizador de peso | 1.0 | `float.weight strength diff max` |
| carga base | 15 | `float.encumbrance base` |

Del equipo: `weapons.json` trae los multiplicadores `damage.cut/blunt/pierce`
(0–2) y `armors.json` la cobertura por parte y los bonus (`cut_def_bonus`,
`blunt_def_bonus`, `pierce_def_mult`). En las 94 armaduras los bonus medidos son
**0.0** y `pierce_def_mult` 1.0 (o 0.0 en algunas): la resistencia real la
calcula el motor con clase × material × calidad, y esa tabla no está en ningún
CSV.

## 2. El modelo implementado (hipótesis, marcada como tal)

`Damage.hit(weapon, armor, part, skill, consts)` devuelve `{cut, blunt, pierce,
total, resistance, part, model_status}` con `model_status = "hipotesis"`.

```
t        = clamp((skill - 1) / 98, 0, 1)
base(k)  = lerp(damage_1(k), damage_99(k), t)        # k = cut | blunt | pierce
bruto(k) = base(k) * arma.damage[k] * 0.75           # sin arma: *1.5, solo blunt
resist(k)= clamp(armor.bonus[k] + tabla(clase, material, k), -0.5, +0.5)
final(k)= max(0, bruto(k) * (1 - resist(k)))
bloqueo  = clamp(70 + (def - atk) / 10 * (12 si >=0, 15 si <0), 0, 100)
```

Casos de referencia (katana, `damage.cut = 1.0`):

| skill | corte bruto |
|---|---|
| 1 | 15 |
| 50 | 45 |
| 99 | 75 |

Sin arma a skill 1: 22.5 contundente (20 × 0.75 × 1.5).

## 3. Qué es hipótesis (y cómo se sabrá)

| Suposición | Qué la confirma |
|---|---|
| curva skill→daño lineal 1..99 | Ghidra: uso de `cut damage 1/99` y si hay tabla/curva |
| el 0.75 se aplica al bruto | Ghidra: dónde entra `damage multiplier` |
| penetración usa la base de corte | Ghidra: constantes de pierce |
| resistencia = bonus + tabla(clase, material) | Ghidra: la tabla que falta |
| bloqueo = 70 ± 12/15 por 10 niveles | Ghidra: fórmula y topes |
| `reach` no se usa todavía | Ghidra: escala de `long.length` |

Cuando F confirme, se cambian **solo** `skill_damage`, `class_material_resistance`
y `block_chance`; los tests de invariantes (monotonía, recortes, cero sin arma)
siguen valiendo y no hay que tocarlos.

## 4. Cómo se regenera y se comprueba

```bat
python scripts\export_constants_json.py     :: type_27 -> game/data/constants.json
python scripts\validate_equipment.py        :: armas/armaduras (exit 0)
%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe ^
  --headless --path game -s scripts/test_damage.gd
```

`re game -Test` corre la suite de daño junto con las otras cinco.

## 5. Límites conocidos

- No hay localización de golpe: `hit()` recibe la parte (`chest`, `left_arm`…);
  elegirla es del sistema de combate (M1.1). `type_16.csv` da las 9 partes con
  banderas (KO, muerte, mutilación, afecta skills/movimiento) pero **no** pesos
  de probabilidad de impacto.
- `armours.json` da cobertura en % por zona, no una probabilidad de impacto.
- El daño no se aplica aún en la arena: el modelo está listo, pero meterlo en
  `arena_model.gd` con una fórmula sin confirmar sería balancear a ciegas.
- La calidad (0–100) no entra todavía; las tablas de fabricante están en
  `type_51.csv` sin aplicar.
