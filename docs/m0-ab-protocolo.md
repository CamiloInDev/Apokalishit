# M0 — protocolo del test A/B ciego

> Pre-registrado el 2026-11-29, después de una primera ronda inválida (el
> observador eligió siempre el segundo hueco: sesgo de orden). Este documento
> fija **cómo se vota y cómo se decide** antes de mirar los resultados.
> Actualizado al añadir el clip lateral y `--mods`: ahora hay **dos muestras**
> (sagital y lateral) y se deciden por separado.
>
> **Para quien va a votar:** [`m0-ab-como-votar.md`](m0-ab-como-votar.md)
> (qué se compara, teclas, cuánto tarda y qué no demuestra).

## 1. Qué se compara

El mismo clip de golpe, con las mismas poses, en dos repartos temporales:

- **measured**: retimeado a los tiempos medidos de Kenshi
  (`0 → hesitate_s → impact_s → playback_s`).
- **uniform**: las mismas poses repartidas por igual en la misma duración.

El A/B **aísla el tiempo**: si cambiaran también las poses, no sabríamos qué
causó la preferencia. La comparación de animaciones distintas por técnica llega
después, con la referencia medida (`docs/referencia-kenshi.md`).

## 2. Qué clip se ve en cada intento

`ClipSelector` elige por técnica (`docs/m0-clips.md`):

- **sagital** (`bone_clip.gd`) para los cortes descendentes;
- **lateral** (`clip_lateral.gd`) para los cortes laterales/cruzados.

El par A/B nunca mezcla clips: `measured` y `uniform` son **del mismo clip**. La
columna `clip` del CSV y el HUD dicen cuál se está viendo. Ojo: las dos muestras
son **independientes** (§6).

## 3. Diseño contra sesgos (arnés v2)

| Sesgo | Defensa |
|---|---|
| Elegir siempre el segundo | La etiqueta A/B y el orden de presentación son **independientes**: a veces A va primero y a veces B. El CSV guarda `present_first` y `chose_pos`. |
| Confundir etiqueta con posición | La interfaz solo muestra **la PRIMERA**/**la SEGUNDA**; las teclas 1/2 son posición y el análisis cuenta `chose_pos`, nunca A/B. |
| Votar cuando no se distingue | Tecla **4 = "eran iguales"**; se registra y se excluye del test. |
| Pares idénticos | Si el retime medido ya es uniforme, el par se excluye por defecto (no gasta intentos). |
| Fatiga | `--rounds=N` baraja la lista por rondas; no se repite la misma técnica seguida. |
| Pocos laterales | `--mods` suma Nitoryu; sin el flag la cola por defecto es solo la base (y la base no aporta laterales votables). |

Teclas: **1** la PRIMERA · **2** la SEGUNDA · **3** no distingo · **4** eran
iguales · **R** repite el par · **ESC** termina.

## 4. Cómo votar el clip lateral

Por defecto la cola es solo `combat.json` (6 técnicas, todas sagitales: los dos
`Cut left` caen en el filtro de pares idénticos). Para votar el barrido:

```bat
:: votar base + Nitoryu, con 3 rondas barajadas
re game -Play -AB --mods --rounds=3

:: analizar: total + desglose por clip
python scripts\ab_summary.py
```

Qué entra con `--mods` (medido sobre los JSON de esta rama):

| cola | técnicas | laterales | notas |
|---|---|---|---|
| por defecto | 6 | 0 | solo base; los `Cut left` son pares idénticos |
| `--mods` | 38 | **6** | 6 base + 32 Nitoryu; laterales no idénticos (`nitoryu_x_cut`, `twin_sweep`, `figure_eight`, `fan_sweep`, `twin_body_cut`, `spin`) |
| `--mods --controls` | 46 | 14 | añade los 8 pares idénticos (`Cut left`×2 y 6 Nitoryu `chop left`), pero el resumen **los excluye** (`same_timing=1`): sirven para ver el clip, no para concluir |

Las dos muestras de la tabla se mezclan según su proporción. Con
`--mods --rounds=3` son 114 pares y se esperan ~19 laterales; con
`--mods --rounds=2`, 76 pares y ~12 laterales. El número exacto sale en la línea
`[ab] clips en la cola: N sagital / M lateral`.

**No se puede forzar “solo laterales” todavía**: si hace falta una muestra
grande de barridos, se añade un filtro por clip en una pasada futura (no se hace
aquí para no cambiar el arnés ya pre-registrado).

## 5. Cuántos intentos (fijar ANTES de votar)

`python scripts/ab_plan.py` da la tabla. Resumen (alfa 0.05, binomial exacto):

| Pares decididos | Victorias de measured | Potencia si la preferencia real es 70 % |
|---|---|---|
| 6 | 6/6 | 0.12 |
| 12 | 10/12 | 0.25 |
| 18 | 14/18 | 0.33 |
| 24 | 18/24 | 0.39 |
| 30 | 21/30 | 0.59 |

**Plan por defecto (sagital):** `re game -Play -AB --rounds=3` → 18 pares
decididos (6 técnicas × 3 rondas; los idénticos ya están fuera). Hacen falta
**14/18**.

**Plan por clip (lateral):** `--mods --rounds=3` → ~19 pares laterales de 114
intentos totales. Se decide con la fila `lateral` del resumen, no con el total.
Si la diferencia es sutil, el test no la verá: eso también es un resultado.

## 6. Regla de parada (anti p-hacking)

1. Se vota **una sola vez por versión del clip** y por clip.
2. Se analiza con `python scripts/ab_summary.py`.
3. **Sagital y lateral no se suman en un mismo p-valor.** El total del resumen
   junta planos distintos; la decisión se toma por la fila del clip votado
   (`sagital` o `lateral`). El script avisa cuando hay más de un clip.
4. Si `measured` gana con p < 0.05 y sin sesgo de posición **en ese clip** →
   hipótesis del retiming **apoyada** para ese plano.
5. Si `uniform` gana con p < 0.05 → el reparto medido **empeora** el feel de ese
   clip; hay que revisar el mapa de tiempos (o el clip).
6. Si no hay evidencia → **no se repite la votación con el mismo clip**. Se
   cambia el clip (poses de referencia) y se vuelve a empezar con una muestra
   nueva.

Repetir hasta que salga significativo es p-hacking; el protocolo lo prohíbe.
Que el lateral gane y el sagital no (o al revés) es un resultado válido: dice
que el problema está en ese plano de golpe, no en el retiming global.

## 6.1 Resultado de la primera ronda (2026-11-29)

18 pares (6 técnicas × 3 rondas), sin sesgo de posición (primero/segundo 8/10):

| clip | n | measured | uniform | p |
|---|---|---|---|---|
| sagital | 6 | 2 | 4 | 0.6875 |
| descendente | 12 | 7 | 5 | 0.7744 |
| **total** | **18** | **9** | **9** | **1.0000** |

**Sin evidencia.** No es “el feel no es Kenshi”: es que **el reparto temporal
solo no se percibe** cuando todas las técnicas comparten un clip genérico. La
decisión (regla 6) es **no repetir** esta votación; se construye una biblioteca
de clips distintos por animación base (BE/BF/BG) y se vuelve a votar con
`--mods --rounds=3`.

## 6.2 Auditoría del CSV: el voto se lee por POSICIÓN (2026-11-29)

La ronda 2 se **descartó** (`game/data/ab_results_ronda2_descartada.csv`): quien
votó creía que **1 = la primera reproducción**, mientras el HUD hablaba de
etiquetas **A/B** que además se sortean por par. En los pares en los que B se
presentó primero, ese voto significa lo contrario. No fue un fallo de datos:
fue un fallo de interfaz.

Reglas desde ahora:

1. **La interfaz nunca pide razonar sobre etiquetas.** En pantalla solo existen
   **la PRIMERA** y **la SEGUNDA**; las teclas **1 = la PRIMERA** y
   **2 = la SEGUNDA** son posiciones. A/B queda como etiqueta interna del
   sorteo y del CSV.
2. **El análisis usa `chose_pos`** (`primero`/`segundo`), no la etiqueta. La
   columna se añadió **al final del bloque de posición**, sin quitar ni
   reordenar las existentes (`clip` sigue siendo la última columna).
3. `present_first` + `choice` sirven solo para **auditar** que `chose_pos` es
   coherente (`choice == present_first → primero`); no para contar votos.
4. `scripts/ab_summary.py` lee `chose_pos` y, si el CSV es antiguo y no la
   trae, cae a `chose_side` (mismo significado). Un CSV con `same_timing=1` o
   `same_perceived=1` se sigue excluyendo igual.
5. La ronda descartada **no se analiza ni se suma** a ninguna muestra.

## 7. Cómo se corre

```bat
:: votar la base (6 pares de katana sin mods)
re game -Play -AB

:: sesión corta: 12 pares repartidos por clip (~2-3 min)
re game -Play -AB --mods --quick

:: votar la biblioteca completa: 38 pares (~8 min) — la sesión recomendada
re game -Play -AB --mods

:: la misma sesión con tres rondas (114 pares, ~25 min)
re game -Play -AB --mods --rounds=3

:: comprobar qué se lanzaría, sin abrir ventana
re game -Play -AB --mods -DryRun

:: analizar (excluye pares idénticos y "eran iguales", detecta sesgo de posición
:: y separa el resultado por clip)
python scripts\ab_summary.py

:: planificar la muestra
python scripts\ab_plan.py
```

`--strict` sale con 1 si `measured` no gana de forma significativa; sirve para
CI cuando exista una ronda válida. **Evalúa el total**: con dos clips, el propio
script avisa de que hay que mirar el desglose.

## 8. Qué decisión habilita

- **Apoyada (sagital)** → el tiempo medido es la palanca correcta en el corte
  descendente; M0 puede cerrar el criterio de feel y pasar a M1.
- **Apoyada (lateral)** → el barrido medido (`kiriharai`) se percibe mejor con
  sus tiempos; el segundo clip entra como base del repertorio.
- **Rechazada** → el problema no es solo el tiempo: importan las poses (amago,
  torso, paso) que ya midió la referencia. Es el siguiente carril.
- **Sin evidencia** → con este clip genérico el tiempo no se percibe; se
  prioriza la animación de referencia (carril I) antes de volver a votar.
