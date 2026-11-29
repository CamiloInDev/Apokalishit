# M0 — cómo votar el test A/B ciego

> Guía corta para quien se sienta a votar. El diseño contra sesgos, el plan de
> muestra y la regla de parada están en [`m0-ab-protocolo.md`](m0-ab-protocolo.md);
> aquí solo está lo que hay que saber para hacerlo bien.

## Qué vas a ver

Dos reproducciones del **mismo ataque**, con el mismo maniquí y las mismas
poses. Lo único que cambia es **cómo se reparte el tiempo** entre el amago, el
golpe y la recuperación:

- una usa los **tiempos medidos de Kenshi** (`0 → hesitate → impacto → fin`);
- la otra reparte esos mismos fotogramas **por igual** en la misma duración.

El juego **no dice cuál es cuál**, y el orden en pantalla (A primero o B
primero) cambia al azar en cada par. Eso es a propósito: si supieras cuál es la
medida, o si siempre ganara la segunda, el test no valdría.

## Por qué existe

Para separar el **tiempo** de las **poses**. Si cambiaran las dos cosas a la
vez, una preferencia no diría qué la causó. Con el mismo clip y distinto
reparto temporal, el voto aísla el retiming. Si no se percibe, el problema no
es el tiempo: son las poses (amago, torso, paso), que es el siguiente carril.

## Cómo se vota

1. Al abrir la escena sale una pantalla de instrucciones (una sola vez).
   **ESPACIO o ENTER** empieza; **ESC** sale.
2. Mira las dos reproducciones seguidas. El HUD te dice cuál estás viendo
   (`ahora: A` / `ahora: B`) y **no** revela cuál es la medida.
3. Cuando terminen las dos, pulsa:

| Tecla | Qué significa |
|---|---|
| **1** | se sintió mejor **A** |
| **2** | se sintió mejor **B** |
| **3** | no distingo / empate |
| **4** | eran iguales |
| **R** | repetir el par (mismo orden y misma asignación) |
| **ESC** | terminar y ver el resumen |

**Si dudas, pulsa 3 o 4.** Es una respuesta válida y honesta: el análisis las
excluye. No hay premio por elegir un lado.

## Cuánto tarda

- Base (por defecto): **18 pares** (6 técnicas × 3 rondas), unos **2–3 minutos**.
- Con `--mods --rounds=3`: **114 pares**, unos **10–15 minutos**.
- El HUD muestra **"par 3 de 18"** y una barra de progreso, así que siempre
  sabes cuánto queda.
- Se puede votar en varias sentadas: el CSV se reescribe con lo votado en la
  sesión, así que termina una sesión antes de empezar otra.

## Qué pasa al terminar

Al votar el último par (o al pulsar ESC) sale un **resumen en pantalla** con:

- cuántos pares cuentan, cuántos votos para cada versión y empates;
- el **p-valor** binomial bilateral (mismo cálculo que `scripts/ab_summary.py`);
- una frase llana: *"A gana"* / *"no hay evidencia suficiente"* / *"sesgo de
  posición"*;
- la ruta del CSV: `game/data/ab_results.csv`.

El análisis completo, con desglose por forma de golpe y por técnica, es:

```bat
python scripts\ab_summary.py
```

El CSV **no se versiona** (está en `.gitignore`). Si sales sin votar ningún par,
no se escribe: se conserva el de la sesión anterior.

## Qué NO demuestra

- **No** demuestra que el juego "se sienta como Kenshi": solo dice si, con este
  clip y estas poses, el reparto temporal medido se percibe mejor que el
  uniforme.
- **No** valida las 82 técnicas: cada forma de golpe (sagital, descendente,
  lateral…) es una muestra distinta y se decide por separado.
- **No** mide diversión, dificultad ni legibilidad del combate.
- Un resultado **sin evidencia también es un resultado**: significa que con
  este clip el tiempo no se percibe, y el protocolo prohíbe repetir la misma
  votación hasta que salga significativa.

## Si algo va mal

- **"NO HAY PARES QUE VOTAR"**: el filtro por defecto (katanas, sin pares
  idénticos) dejó la cola vacía. Prueba `re game -Play -AB --mods` o
  `re game -Play -AB --controls`.
- Teclas fuera de rango (letras, números del teclado numérico, etc.) se ignoran:
  no rompen el par ni registran nada.
- Para cerrar la ventana en cualquier momento: **ESC**.
