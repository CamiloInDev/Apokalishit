# M0 — protocolo del test A/B ciego

> Pre-registrado el 2026-11-29, después de una primera ronda inválida (el
> observador eligió siempre el segundo hueco: sesgo de orden). Este documento
> fija **cómo se vota y cómo se decide** antes de mirar los resultados.

## 1. Qué se compara

El mismo clip de golpe, con las mismas poses, en dos repartos temporales:

- **measured**: retimeado a los tiempos medidos de Kenshi
  (`0 → hesitate_s → impact_s → playback_s`).
- **uniform**: las mismas poses repartidas por igual en la misma duración.

El A/B **aísla el tiempo**: si cambiaran también las poses, no sabríamos qué
causó la preferencia. La comparación de animaciones distintas por técnica llega
después, con la referencia medida (`docs/referencia-kenshi.md`).

## 2. Diseño contra sesgos (arnés v2)

| Sesgo | Defensa |
|---|---|
| Elegir siempre el segundo | La etiqueta A/B y el orden de presentación son **independientes**: a veces A va primero y a veces B. El CSV guarda `present_first` y `chose_side`. |
| Votar cuando no se distingue | Tecla **4 = "eran iguales"**; se registra y se excluye del test. |
| Pares idénticos | Si el retime medido ya es uniforme, el par se excluye por defecto (no gasta intentos). |
| Fatiga | `--rounds=N` baraja la lista por rondas; no se repite la misma técnica seguida. |

Teclas: **1** gana A · **2** gana B · **3** empate · **4** eran iguales ·
**R** repite el par · **ESC** termina.

## 3. Cuántos intentos (fijar ANTES de votar)

`python scripts/ab_plan.py` da la tabla. Resumen (alfa 0.05, binomial exacto):

| Pares decididos | Victorias de measured | Potencia si la preferencia real es 70 % |
|---|---|---|
| 6 | 6/6 | 0.12 |
| 12 | 10/12 | 0.25 |
| 18 | 14/18 | 0.33 |
| 24 | 18/24 | 0.39 |
| 30 | 21/30 | 0.59 |

**Plan por defecto:** `re game -Play -AB --rounds=3` → 18 pares decididos
(6 técnicas × 3 rondas; los idénticos ya están fuera). Hacen falta **14/18**.
Si la diferencia es sutil, el test no la verá: eso también es un resultado.

## 4. Regla de parada (anti p-hacking)

1. Se vota **una sola vez por versión del clip**.
2. Se analiza con `python scripts/ab_summary.py`.
3. Si `measured` gana con p < 0.05 y sin sesgo de posición → hipótesis del
   retiming **apoyada**.
4. Si `uniform` gana con p < 0.05 → el reparto medido **empeora** el feel; hay
   que revisar el mapa de tiempos (o el clip).
5. Si no hay evidencia → **no se repite la votación con el mismo clip**. Se
   cambia el clip (poses de referencia) y se vuelve a empezar con una muestra
   nueva.

Repetir hasta que salga significativo es p-hacking; el protocolo lo prohíbe.

## 5. Cómo se corre

```bat
:: votar (ventana con teclado)
re game -Play -AB --rounds=3

:: analizar (excluye pares idénticos y "eran iguales", detecta sesgo de posición)
python scripts\ab_summary.py

:: planificar la muestra
python scripts\ab_plan.py
```

`--strict` sale con 1 si `measured` no gana de forma significativa; sirve para
CI cuando exista una ronda válida.

## 6. Qué decisión habilita

- **Apoyada** → el tiempo medido es la palanca correcta; M0 puede cerrar el
  criterio de feel y pasar a M1.
- **Rechazada** → el problema no es solo el tiempo: importan las poses
  (amago, torso, paso) que ya midió la referencia. Es el siguiente carril.
- **Sin evidencia** → con este clip genérico el tiempo no se percibe; se
  prioriza la animación de referencia (carril I) antes de volver a votar.
