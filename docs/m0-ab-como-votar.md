# M0 — cómo votar el test ciego

> Guía corta para quien se sienta a votar. El diseño contra sesgos, el plan de
> muestra y la regla de parada están en [`m0-ab-protocolo.md`](m0-ab-protocolo.md);
> aquí solo está lo que hay que saber para hacerlo bien.

## Qué vas a ver

Dos reproducciones del **mismo ataque**, con el mismo maniquí y las mismas
poses. Lo único que cambia es **cómo se reparte el tiempo** entre el amago, el
golpe y la recuperación:

- una usa los **tiempos medidos de Kenshi** (`0 → hesitate → impacto → fin`);
- la otra reparte esos mismos fotogramas **por igual** en la misma duración.

El juego **no dice cuál es cuál**, y el orden de las dos se sortea en cada par.
Eso es a propósito: si supieras cuál es la medida, o si siempre ganara la
segunda, el test no valdría.

## Por qué existe

Para separar el **tiempo** de las **poses**. Si cambiaran las dos cosas a la
vez, una preferencia no diría qué la causó. Con el mismo clip y distinto
reparto temporal, el voto aísla el retiming. Si no se percibe, el problema no
es el tiempo: son las poses (amago, torso, paso), que es el siguiente carril.

## Cómo se vota

1. Al abrir la escena sale una pantalla de instrucciones (una sola vez).
   **ESPACIO o ENTER** empieza; **ESC** sale.
2. Mira las dos reproducciones seguidas. El HUD te dice cuál estás viendo:
   **la PRIMERA** o **la SEGUNDA**, y **no** revela cuál es la medida.
3. Cuando terminen las dos, pulsa:

| Tecla | Qué significa |
|---|---|
| **1** | se sintió mejor **la PRIMERA** |
| **2** | se sintió mejor **la SEGUNDA** |
| **3** | no distingo / empate |
| **4** | eran iguales |
| **R** | repetir el par (mismo orden) |
| **ESC** | terminar y ver el resumen |

**No tienes que recordar A/B; solo di cuál de las dos que acabas de ver te
pareció mejor.**

Las teclas se refieren siempre a **la posición** en la que viste cada versión,
no a ninguna etiqueta: la primera que viste es "la PRIMERA" y la segunda es
"la SEGUNDA", aunque el orden cambie en el siguiente par.

**Si dudas, pulsa 3 o 4.** Es una respuesta válida y honesta: el análisis las
excluye. No hay premio por elegir un lado.

## Cuánto tarda

- Modo corto (`--quick`): **12 pares** repartidos entre las formas de golpe,
  unos **2–3 minutos**. Es la sesión recomendada para una primera pasada (sin
  `--mods` la base solo aporta 6 técnicas, así que la muestra se queda en 6).
- Base (por defecto): **6 pares** (6 técnicas, una ronda), ~1 minuto; con
  `--rounds=3`, **18 pares** y 2–3 minutos.
- Con `--mods`: **38 pares**, unos **8 minutos**.
- Con `--mods --rounds=3`: **114 pares**, unos **10–15 minutos**.
- El HUD muestra **"par 3 de 18"** y una barra de progreso, así que siempre
  sabes cuánto queda.
- Se puede votar en varias sentadas: el CSV se reescribe con lo votado en la
  sesión, así que termina una sesión antes de empezar otra.

## Qué pasa al terminar

Al votar el último par (o al pulsar ESC) sale un **resumen en pantalla** con:

- cuántos pares cuentan, cuántos votos para cada versión y empates;
- el **p-valor** binomial bilateral (mismo cálculo que `scripts/ab_summary.py`);
- cuántas veces elegiste **la PRIMERA** y cuántas **la SEGUNDA**, con un
  **aviso** si casi siempre eliges el mismo hueco (sesgo de posición);
- una frase llana: *"la versión con los tiempos medidos gana"* / *"la versión
  con los tiempos repartidos gana"* / *"no hay evidencia"*;
- la ruta del CSV: `game/data/ab_results.csv`.

El análisis completo, con desglose por forma de golpe y por técnica, es:

```bat
python scripts\ab_summary.py
```

El CSV guarda tu voto **por posición** (columna `chose_pos`: `primero`/
`segundo`), que es la única lectura no ambigua; las etiquetas internas siguen
en otras columnas solo para auditar. El CSV **no se versiona** (está en
`.gitignore`). Si sales sin votar ningún par, no se escribe: se conserva el de
la sesión anterior.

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
