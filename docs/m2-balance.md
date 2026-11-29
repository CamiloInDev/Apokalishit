# M2 — balance medido con el motor real (carril AE)

> Estado: **medido con el código de producción**, no a ojo. Simulador
> `game/scripts/sim_combat.gd` (SceneTree sin escena) + test
> `game/scripts/test_sim_combat.gd` (59 checks, fuera de `game.ps1`).
> Fotografía del modelo **actual**: HP 150 provisional, set de armadura por
> defecto (5 piezas), katana, `ninja_40` vs `retired_soldier`, KO 75 s medido
> (sin sangrado modelado) y stun **de prototipo**.
>
> **§10 tiene los números después de los arreglos** del carril J (stun del
> bloqueo, brazo inutilizado, KO por stun apagado y **sangre modelada**): el TTK
> pasa de 9 a 17 golpes y el KO por stun del 91,5 % al 0 %, con la **sangre**
> decidiendo el 56 % de los duelos.
>
> Cada número va marcado como **[dato]** (sale de `combat.json`, `weapons.json`,
> `armors.json`, `stat_presets.json`, `body_parts.json` o del código medido) o
> **[decisión]** (elección de esta simulación o constante provisional del
> proyecto). Lo que había que arreglar está en §5 y §6; lo arreglado, en §10.

## 1. Qué mide y cómo se corre

```bat
:: el balance (200 duelos por defecto)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/sim_combat.gd -- --fights=200

:: los invariantes del simulador (59 checks)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_sim_combat.gd
```

| Flag | Default | Qué hace |
|---|---|---|
| `--fights=N` | 200 | duelos |
| `--seed=N` | 20261129 | semilla maestra (todo lo aleatorio se deriva de ella) |
| `--weapon=ID` | `katana` | arma de **los dos** luchadores (`weapons.json`) |
| `--armor=default\|none\|ID` | `default` | set por defecto / sin armadura / una pieza suelta |
| `--skills=A,B` | `ninja_40,retired_soldier` | plantillas `STATS` de P1 y P2 |
| `--no-stun-ko` | — | **contrafactual**: sin KO por el 2.º umbral de stun |

El simulador **no reimplementa nada**: llama al mismo camino que la arena
(`arena_model.gd`):

```
técnica aleatoria (TechniqueSelector por `chance`)
  → defender.block_roll(attacker.attack_skill_effective(), consts)   # Damage.block_chance
  → parte = limb de la técnica; 4 → PART_CYCLE                       # combat_data.gd
  → Damage.hit(arma, defender.armor_for(parte), parte, skill, consts) # tabla clase × material
  → bloqueado: Fighter.scale_damage(×0,25)                            # PROVISIONAL
  → defender.take_hit(dmg, parte)                                     # vida por zona + stun
  → KO: hp 0 / ko_by_stun / parte con `death`
```

**Decisiones de la simulación** (no son dato, §7 de `m2-combate.md` sigue
mandando sobre el motor):

1. **Los dos atacan, alternando turnos**, y quién empieza cambia por duelo
   (par/impar) para no sesgar el resultado. El espejo `ninja_40` vs `ninja_40`
   da 484/516: sin sesgo de lado (§3, escenario D).
2. **Un turno = una técnica.** `combo_hits = 2` son dos impactos de la misma
   técnica (como en la arena), no dos turnos.
3. **El reloj suma el `playback_s` medido** de cada técnica lanzada; no hay idle
   ni recuperación modelados (Kenshi no los expone en el volcado). Los segundos
   son un **suelo**: un combate real tarda más.
4. **El duelo termina con el primer KO.** No hay sangrado ni heridas que alarguen
   el KO de 75 s.
5. `TTK en golpes` = técnicas lanzadas por el **ganador**; `ataques del duelo` =
   turnos totales (los dos lados); `segundos` = reloj del duelo.
6. `combo_hits`, `chance`, `playback_s`, `limb`, skills, armas y armaduras salen
   del JSON **[dato]**; la elección del par de plantillas y del set es **[decisión]**
   (los ids son reales, elegirlos es de demo).

## 2. El escenario de referencia

**[dato]** `ninja_40`: katana 50 · defensa 10 · toughness 35.
`retired_soldier`: katana 10 · defensa 25 · toughness 25.
Fuerza 20/25, muy por encima del requisito de la katana (4), así que el suelo de
corte no se penaliza.

**[dato]** Bloqueo a skill plena (`Damage.block_chance`, base 70, +1,2 / −1,5
por nivel): cuando ataca P1 (skill 50) P2 bloquea **32,5 %**; cuando ataca P2
(skill 10) P1 bloquea **70 %**.

**[dato]** Daño de la katana a skill 50 con el set: pecho **16,0** (camisa,
slot 8), pierna **16,8** (pantalón), estómago 16,0, cabeza/brazos **7,0**.
Sin armadura: **30**. Es lo que ya decía `docs/m2-combate.md` §1.3.

**[decisión]** `Fighter.PROVISIONAL_MAX_HP = 150`, reparto por parte
(cabeza 18 · pecho 37,5 · estómago 27 · brazos 15 · piernas 18,75) y bloqueo que
deja pasar el 25 %.

## 3. Resultados (1000 duelos, semilla 20261129)

Todos con el mismo motor: A–E con la misma semilla (20261129) y F con otra para
comprobar que no es suerte de una semilla. La columna «mediana» es el p50 real,
no la media.

| Escenario | Golpes del ganador (mediana · p10–p90) | Ataques del duelo (mediana) | Segundos (mediana · p10–p90) |
|---|---|---|---|
| **A. Referencia** (set, katana, ninja vs soldado) | **10** · 7–13 | 19 | **24,1** · 15,9–34,3 |
| B. Sin KO por stun (contrafactual) | **20** · 9–49 | 39,5 | **50,5** · 22,7–124,9 |
| C. Sin armadura | **5** · 1–17 | 9 | **9,9** · 1,6–42,6 |
| D. Espejo (ninja vs ninja) | **10** · 7–14 | 20 | **24,9** · 16,4–36,2 |
| E. Puños (`--weapon=fists`) | **55** · 27–67 | 109 | **160,4** · 80,8–197,0 |
| F. Referencia con semilla 7 | **10** · 7–13 | 19 | **23,9** · 16,0–33,9 |

A y F (semillas distintas) coinciden: los números no son suerte de una semilla.

### 3.1 Bloqueo, daño y motivo de KO

| Escenario | Bloqueo global | P1 ataca → bloquea P2 | P2 ataca → bloquea P1 | Daño/impacto (media · mediana) | KO por vida | KO por stun | KO por parte mortal | Vida al KO |
|---|---|---|---|---|---|---|---|---|
| **A. Referencia** | **59,4 %** | 45,2 % | 74,4 % | 5,05 · 3,43 | **0,0 %** | **90,7 %** | 9,3 % | **75,7 / 150** |
| B. Sin KO por stun | 71,0 % | 64,5 % | 77,5 % | 3,79 · 2,10 | 41,6 % | 0,0 % | 58,4 % | 21,5 / 150 |
| C. Sin armadura | 72,9 % | 68,4 % | 77,4 % | 9,77 · 4,50 | 20,8 % | 0,0 % | 79,2 % | 65,9 / 150 |
| D. Espejo | 39,3 % | 39,5 % | 39,1 % | 6,85 · 5,96 | 0,8 % | 77,3 % | 21,9 % | 53,8 / 150 |
| E. Puños | 80,0 % | 79,3 % | 80,6 % | 2,49 · 1,37 | **99,4 %** | 0,0 % | 0,6 % | 0,1 / 150 |

Victorias en A: **P1 989 · P2 11** (el de katana 50 gana casi siempre). En D,
484/516. En C, 686/314. En E, 591/409.

### 3.2 Impactos por parte (escenario A)

| Parte | % de impactos | Daño medio | Pieza que la cubre |
|---|---|---|---|
| `head` | 11,8 % | 3,41 | `armoured_hood` (plate/medium) |
| `chest` | 12,9 % | 7,36 | `chain_shirt` (slot 8) |
| `stomach` | 11,1 % | 6,85 | `chain_shirt` |
| `left_arm` | 22,0 % | 3,03 | `armoured_rags` |
| `right_arm` | 22,5 % | 3,20 | `armoured_rags` |
| `left_leg` | 10,1 % | 7,93 | `drifter_s_leather_pants` |
| `right_leg` | 9,7 % | 7,81 | `drifter_s_leather_pants` |

**El 44,5 % de los impactos van a los brazos** porque `PART_CYCLE` rota
`chest → head → right_arm → stomach → left_leg → left_arm → right_leg`
(2 de 7 a brazos) y las técnicas `ground attack L/R` mandan `limb 0/1`, también
brazos. La cabeza solo recibe el 11,8 % pese a ser la zona más letal.

## 4. Lectura: ¿es absurdo el TTK?

**Duración: no.** ~10 golpes del ganador y ~24 s de reloj es un duelo corto
pero razonable para una escaramuza (y el reloj es un suelo, §1.3). El p90 de
34 s no rompe nada.

**Mecanismo: sí, y el problema no es cuánto dura sino *por qué* termina.**

1. **El 90,7 % de los duelos los termina el stun de prototipo, no la vida.** El
   que cae conserva **75,7 de 150** de media. La barra de vida no decide nada
   hoy: es un marcador que nadie agota. El único KO *medido* de Kenshi es el de
   sangre (−25 → 75 s), que **no está modelado**; el stun es una interrupción de
   prototipo (`docs/m2-combate.md` §1.2 y §4).
2. **La armadura acorta el combate.** `cut into stun` sale de la pieza: sin
   armadura no hay stun **en absoluto** (escenario C, 0 %), y el duelo pasa a
   decidirse por el flag `death` de cabeza/pecho/estómago (**79,2 %**), con
   **65,9 de vida** todavía en el cuerpo. La armadura protege la vida y a la vez
   alimenta el reloj de stun: protege y mata.
3. **Quitando el KO por stun (B) el TTK sube a ~20 golpes / ~50 s**, que para
   Kenshi no es nada raro, pero el 58,4 % de los KO pasan a ser «parte mortal
   destruida» con 21,5 de vida restante: el flag `death` es un **segundo reloj**
   que compite con la barra. Pecho a 37,5 de vida y ~7,4 por impacto = ~5
   impactos al pecho; con 12,9 % de los impactos al pecho, eso llega antes que
   agotar 150.
4. **La varianza es enorme**: en B el TTK va de 9 a 49 golpes (p10–p90). La
   causa es la degradación del brazo que empuña: cada impacto al brazo derecho
   baja `attack_skill_effective()` ×(1 − fracción), y con 22,5 % de los impactos
   al brazo derecho la skill se hunde a mitad de combate. Los duelos largos son
   los que ya no hacen daño.
5. **Los puños (E) no son viables**: 55 golpes / 160 s, 80 % de bloqueo y
   **99,4 % de KO por vida**. El golpe desnudo hace 2,49 de media, pero el
   bloqueo base 70 no perdona: con unarmed 60/10 contra defensas 10/25 las
   probabilidades teóricas son **0 % y 70 %** (media 35 %), y aun así bloquean
   el **80 %** de las tiradas, porque en cuanto el brazo se destruye la skill
   efectiva es 0 y el bloqueo sube a **82–100 %** (§5.2). Es el síntoma más
   claro del defecto del brazo.

**El desequilibrio de skills no es un bug**: 50 vs 10 de katana da 98,9 % de
victorias. Lo que sorprende es que la defensa 25 del soldado no compense: con
el brazo derecho destruido la skill del ninja cae, pero su daño base (suelo de
15 de corte) sigue pegando. Aun así, es el resultado esperado de un 5:1 de
skill.

## 5. Defectos de integración que el simulador destapó

Ninguno se ha tocado: `fighter.gd` y `damage.gd` son de otros carriles.

### 5.1 Un golpe bloqueado genera el **100 % del stun**

`Fighter.scale_damage()` escala `cut/blunt/pierce` y `total`, pero **copia
`stun` sin tocar** (`fighter.gd`, líneas del `scale_damage`). Luego
`take_hit → stun_for()` prefiere `damage.stun` antes que recalcular
`cut × cut_into_stun`. Resultado: un golpe bloqueado hace el 25 % del daño y el
**mismo stun** que si entrara limpio. Con el 59,4 % de golpes bloqueados, la
mayor parte del stun que provoca el KO viene de golpes que el rival bloqueó.

Arreglo de dos líneas (en `fighter.gd`, carril del luchador): escalar `stun` en
`scale_damage` o hacer que `stun_for` recalcule siempre desde el corte final.
Después hay que **volver a medir** (§8): cambia el TTK.

### 5.2 Brazo del arma destruido: la skill es 0 pero se sigue atacando

`attack_skill_effective()` devuelve 0 si `right_arm` no es usable («un brazo
destruido **deshabilita** el ataque», `docs/m2-combate.md` §1.3). La simulación
(y la arena, que solo llama a `Damage.hit` con esa skill) sigue atacando con
skill 0: daño en el suelo de la curva (15 de corte bruto) y, peor, el rival
bloquea contra skill 0, o sea al máximo (~82–100 %). Eso alarga los combates y
dispara el % de bloqueo por encima del teórico (45,2 % vs 32,5 % en A; 80 % en
E). Falta decidir en el carril del luchador si un brazo destruido **impide
atacar** (interrumpir la técnica) o solo penaliza.

### 5.3 La vida no se agota nunca (0,0 % de KO por vida en A)

Consecuencia de 5.1 + stun como KO: el 90,7 % de las victorias llegan con el
rival a ~76/150. No es un bug del simulador; es el modelo actual.

## 6. Qué ajustar (todo **[decisión]**, en este orden)

1. **Quitar el KO por stun del camino jugable** (o subir el umbral 90 → ~300)
   hasta que el carril X cierre la semántica de `+0x118`. Que el stun quede como
   **interrupción/tambaleo** (que ya funciona) y no como KO. Sin este cambio,
   cualquier ajuste de vida es cosmético.
2. **Arreglar 5.1** (stun del golpe bloqueado) antes de mirar números: hoy el
   bloqueo no protege del reloj de stun, que es lo que decide.
3. **Decidir 5.2** (brazo destruido = sin ataque). Es lo que hace que los duelos
   largos existan; sin eso, el TTK p90 y el 80 % de bloqueo de los puños son
   artefactos.
4. **Vida por parte / `death` flag**: con el stun fuera, el 58,4 % de los KO son
   por destrucción de órgano con ~21 de vida. Si la intención es que la vida
   decida, subir la fracción de pecho/cabeza/estómago (hoy 0,25 / 0,12 / 0,18)
   o bajar el daño; si no, aceptar el flag `death` como reloj principal y
   documentarlo. Dato que lo cerraría de verdad: `RACE.combat anatomy` y las
   tres bolsas (`HP` + desgaste + curación) del `MedicalSystem`.
5. **Sin armadura** (C): p10 de **1–2 golpes** hasta la muerte por órgano. Si el
   sin-armadura debe ser jugable, el reparto de vida por parte está mal
   calibrado para las zonas con `death` (pecho 37,5 aguanta 3,5 impactos de 10,8).
6. **Sangrado**: el KO medido (75 s, −25 de sangre) no existe en la simulación.
   Es el que debería sustituir al stun como condición de derrota; su fórmula
   está en `docs/m2-combate.md` §5.5 y necesita el recurso `blood`, `bleed_rate`
   y `weapons.json.bleed_mult` (ya medido).

Lo que **no** hay que tocar por este informe: `Damage.hit`, la tabla clase ×
material, `block_chance` ni el reparto `limb`→parte. Sus números son datos y el
simulador los consume sin cambios.

## 7. Invariantes del test (`test_sim_combat.gd`, 59 checks)

| Invariante | Qué comprueba |
|---|---|
| validación | defaults válidos, `--armor=none` y una pieza; arma/armadura/plantilla desconocidas se detectan sin romper |
| determinismo | misma semilla = mismo `JSON.stringify(summary)`; otra semilla = otro resumen |
| TTK | mediana de golpes ≥ 1 y de segundos > 0; p10 ≤ mediana ≤ p90 |
| finitos | todos los agregados pasan `is_finite` (sin NaN/inf) |
| 100 duelos | 100 completados, **0** sin KO, **0** sin técnica, **0** NaN, **0** vida/dano negativos, **0** de daño nulo, bloqueo en 0..100 |
| vida | `min_hp ≥ 0`; un golpe de 1000 deja 0 y `applied` no supera la vida previa |
| partes | las 7 aparecen y sus % suman 100 (±0,5) |
| KO | vida + sangre + stun + parte mortal = duelos; victorias + sin KO = duelos |
| sangre | se pierde sangre en los duelos (`blood_lost_total > 0`) y la sangre al KO es finita |
| armadura | con set el daño medio por impacto **baja** frente a sin armadura (4,86 < 8,78 en el caso del test) |
| contrafactual | `--no-stun-ko` deja `ko_stun = 0` y todos los KO son por vida/parte; no acorta el duelo |

```bat
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_sim_combat.gd     :: == SIM COMBATE TEST OK == (59 checks)
```

## 8. Límites y qué invalidaría estos números

- **Modelo en movimiento**: el stun como KO, el ×0,25 del bloqueo y la vida 150
  son provisionales. Cualquier cambio en `fighter.gd` mueve el TTK: se vuelve a
  correr el simulador, no se edita la tabla a mano.
- **Sin sangrado, sin idle, sin recuperación de técnica, sin esquivas ni
  derribos**: los segundos son un suelo y el TTK en golpes no cuenta el coste de
  reengancharse tras un tambaleo.
- **Una capa de armadura por parte** (el modelo no apila camisa + cuerpo): el
  daño con set es el de la pieza de mayor cobertura, no el de Kenshi.
- **`strength` = 50 por defecto** en `Damage.hit` (la arena no lo pasa). Con
  katana no importa (no tiene contundente y el requisito es 4); con mazas o
  hachas **sí**: esas corridas no son válidas hasta pasar la fuerza real.
- **El reloj no penaliza el amago ni usa el `attack rate` de destreza** (no
  medido).
- Las cifras son de 1000 duelos (para que los percentiles no bailen). La corrida
  de verificación de 200 duelos da lo mismo dentro del ruido: mediana **9**
  golpes y **23,6 s** (A).

## 9. Archivos

| Archivo | Cambio |
|---|---|
| `game/scripts/sim_combat.gd` | nuevo: simulador de duelos (SceneTree) + clase `DuelSim` reutilizable |
| `game/scripts/test_sim_combat.gd` | 59 invariantes; **no** se añade a `game.ps1` |
| `docs/m2-balance.md` | este documento |

No se ha tocado `fighter.gd`, `damage.gd`, `combat.json`, `weapons.json`,
`armors.json`, `game.ps1` ni `MEMORIA.md`.

## 10. Post-arreglos (carril J)

Los tres defectos de §5 se han arreglado **en el luchador, en la arena y en el
simulador**, y se ha añadido el KO medido (sangre). Medido el 2026-11-29, 200
duelos, misma semilla (20261129), mismo escenario A (`ninja_40` vs
`retired_soldier`, katana, set por defecto):

| Métrica (200 duelos) | **Antes** | Después (sin sangre) | **Después (con sangre)** |
|---|---|---|---|
| TTK del ganador (mediana · p10–p90) | **9** · 7–14 golpes | 22 · 9–50 | **17** · 9–30 |
| Segundos (mediana · p10–p90) | **23,6** · 16,2–34,9 | 55,5 · 22,7–129,7 | **45,0** · 22,7–78,8 |
| Bloqueo global | **60,0 %** | 72,5 % | 67,3 % |
| Daño por impacto (media · mediana) | 5,00 · 3,34 | 3,61 · 2,10 | 4,15 · 2,33 |
| KO por **vida** | **0,0 %** | 42,0 % | **4,0 %** |
| KO por **sangre** | — (no existía) | — | **56,0 %** |
| KO por **stun** | **91,5 %** | 0,0 % | **0,0 %** |
| KO por **parte mortal** (`death`) | 8,5 % | 58,0 % | **40,0 %** |
| Vida al KO (media · mediana) | 78,0 · 77,4 | 21,6 · 2,3 | 38,4 · 36,7 |
| Victorias P1 / P2 | 198 / 2 | 171 / 29 | 172 / 28 |

Qué se tocó:

1. **Stun del golpe bloqueado** (`fighter.gd`): `scale_damage()` escala tambien
   el campo `stun`, y `stun_for()` recalcula la base **siempre** desde el corte
   final (`cut × cut_into_stun`) en vez de fiarse del `stun` heredado. Un bloqueo
   deja pasar el 25 % del daño y ahora tambien el 25 % del stun (el test de
   `test_body_parts.gd` lo comprueba con tolerancia 1e-4).
2. **Brazo que empuña destruido** (`arena_model.gd`): `p1_can_attack()` y
   `_new_attack()` no arrancan la técnica si `attack_skill_effective() <= 0`
   (HUD `brazo inutilizado`). En la arena no se llega a ella porque P2 no ataca,
   pero el camino queda cerrado.
3. **KO por stun apagado** (`fighter.gd`): `ENABLE_STUN_KO := false` (y
   `stun_ko_enabled` por instancia). El stun queda como **interrupción**; el KO
   viene de la vida, de una parte mortal o de la **sangre**.
4. **Sangre** (`fighter.gd` + `sim_combat.gd`): bolsa `blood` con `bleed_rate`,
   `blood_loss_accum` y `blood_ko_timer`. Fórmula y umbral en
   `docs/m2-combate.md` §1.6: `sangre <= −25` → KO de **75 s + heridas**; solo
   sangran las partes destruidas (`0.002·|daño|`), la tasa lleva `×1.2`, el
   `bleed rate` racial y el **`bleed mult` del arma** (katana 1.2, maza 0.3); la
   pérdida puntual por golpe usa `immediate blood loss` 0.2. La simulación ya
   reporta `KO por ... sangre` y la sangre al KO.

Lectura de los números nuevos:

- **La sangre es el reloj principal**: el **56 %** de los KO son por desangrado
  (antes no existía), el 40 % por parte mortal y solo el 4 % por agotar la barra.
  La vida media al KO sube a ~37/150 porque el que cae suele hacerlo por sangre,
  no por daño acumulado.
- **El TTK baja a ~17 golpes / 45 s**: el desangrado llega antes que la vida
  (que sola daba 22 / 55 s) y se parece al contrafactual B de §3 (~20 / 50 s).
- **La barra de vida casi no decide** (4 %). Es lo esperable en Kenshi, donde se
  cae por sangre o por un órgano reventado; si se quiere que la vida pese más hay
  que subir la fracción de pecho/cabeza/estómago o el `BLOOD_LOSS_SCALE` bajarlo.
- **El bloqueo (67,3 %) sigue inflado por el brazo**: el simulador no usa
  `p1_can_attack()` y sigue atacando con skill 0 (§5.2). En la arena ese ataque
  no sale.
- **`--no-stun-ko` es redundante**: el KO por stun está apagado de serie, así que
  el contrafactual y el escenario real dan lo mismo (`ko_stun = 0`).
- Lo que **sigue** sin ser el motor: los estáticos `k1/k2` del sangrado (hoy un
  `BLOOD_LOSS_SCALE` calibrado), la interpolación `min/max blood` por stats, los
  efectos temporales y el tratamiento de heridas. El `death` de cabeza/pecho es
  el segundo reloj (40 % de los KO).
