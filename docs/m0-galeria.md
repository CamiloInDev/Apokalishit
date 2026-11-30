# Galería de clips M0 — ver el trabajo sin votar

> **Carril BN (vitrina de animación).** La arena enseña **un** ataque al azar y el
> test A/B pide votar a ciegas. La galería es lo contrario: una escena autónoma
> para **recorrer y mirar** todo lo reconstruido, con sus tiempos, sus claves y el
> control temporal al lado. No vota, no escribe CSV y no toca la arena.
>
> Escena: `game/scenes/clip_gallery.tscn` · script `game/scripts/clip_gallery.gd`
> · test `game/scripts/test_clip_gallery.gd` (356 checks sin volcado, 370 con
> volcado). Última pasada: 2026-11-29.

## 1. Qué se ve

La escena monta **el maniquí `.glb` propio** (`m0_mannequin.glb`, 20 huesos y la
katana en `hand.R`) sobre un piso, con una luz direccional y la **misma cámara
3/4 que la arena** (`(2.2, 2.0, 3.4)` mirando a `(0, 1.1, 0)`), pero sin
depender de `arena_model.tscn`. Delante hay un HUD con todo lo que se está
mirando y una leyenda de teclas.

Hay **dos modos** de lista, que se alternan con `T`:

| modo | cuántos | qué enseña |
|---|---:|---|
| **bases** (por defecto) | **14** | las animaciones base con clip denso: nombre legible, tipo de clip, duración, claves, tracks, densa/5 poses y **todas** las técnicas que la usan |
| **técnicas** | **82** | una entrada por técnica jugable: `id`, animación base, clip con el que se dibuja, `playback_s`, claves, densa/5 poses y marca de mod |

Las 82 son **44 de `combat.json` + 38 de `combat_mods.json`**, sin duplicados y
en el orden de los dos ficheros. Las 14 bases cubren **45** de esas técnicas; las
otras 37 (`attack1`, `ma chudan`, patadas…) no tienen volcado denso y se ven con
su clip de 5 poses (el HUD lo dice).

### 1.1 Las 14 bases

| base | tipo de clip | técnica representativa | `playback_s` |
|---|---|---|---:|
| `chop down` | descendente | `Downward cut` | 0.863 |
| `chop left` | lateral | `Cut left` | 0.688 |
| `chop down static` | descendente | `Downward cut static` | 1.083 |
| `bigchopv2` | bigchop | `heavy downcut v2` | 2.024 |
| `heavy downcut` | pesado | `heavy downcut` | 1.167 |
| `heavy swing` | pesado | `heavy swing` | 2.051 |
| `desperate attack` | sagital | `ground attack L` | 1.667 |
| `downward combo` | combo | `Downward combo` | 1.444 |
| `blk front hi` | sagital | `Block up` | 0.361 |
| `blk rear hi` | sagital | `Block up rear` | 0.417 |
| `blk rear left` | sagital | `Block right rear` | 0.417 |
| `blk right` | sagital | `Block right` | 0.455 |
| `blk thrust` | sagital | `Block thrust` | 0.472 |
| `block left upper` | sagital | `Block left` | 0.795 |

La técnica representativa es **la primera del JSON** que usa esa base; su
`playback_s` es el que se ve en modo bases. En modo técnicas cada una lleva el
suyo (la misma base puede reproducirse a otra velocidad según la técnica).

## 2. Teclas

| tecla | qué hace |
|---|---|
| `←` / `A` | entrada anterior |
| `→` / `D` | entrada siguiente |
| `ESPACIO` | reproduce el clip desde el principio |
| `L` | bucle sí/no (por defecto **sí**) |
| `S` | alterna **tiempos medidos** ↔ **reparto regular** (el control del A/B) |
| `T` | alterna **bases** (14) ↔ **todas las técnicas** (82) |
| `F` | rótulo sobre el maniquí con el nombre y la duración |
| `ESC` | salir |

Todas están escritas en la leyenda inferior de la pantalla. El HUD **no usa las
palabras `measured`/`uniform`**: dice `MEDIDOS (fases del FCS)` y
`REPARTO REGULAR (control del A/B)`, para que la etiqueta interna del
experimento no aparezca encima de la animación.

## 3. HUD

Modo bases:

```text
GALERIA DE CLIPS M0 · MODO BASES (14) · base 2 de 14

Animacion base: chop left
Tipo de clip: lateral
Tecnica representativa: Cut left
Duracion medida (playback): 0.688 s · 334 claves · 20 tracks
Reconstruccion: densa, reconstruida de la medida (hasta 20 claves por hueso)
Tecnicas que la usan (3): Cut left, nitoryu_off_hand_cut, nitoryu_cross_slash

Tiempos: MEDIDOS (fases del FCS)
Bucle: si · Rotulo: no
```

Modo técnicas:

```text
GALERIA DE CLIPS M0 · MODO TECNICAS (82) · 45 de 82

Tecnica: nitoryu_off_hand_cut
Animacion base: chop left
Origen: MOD (Nitoryu) · Se dibuja con el clip: lateral
Duracion medida (playback): 0.688 s · 334 claves · 20 tracks
Reconstruccion: densa, reconstruida de la medida (hasta 20 claves por hueso)

Tiempos: MEDIDOS (fases del FCS)
Bucle: si · Rotulo: no
```

- **densa** = reconstruida de la medida con 12–26 claves por hueso
  (`docs/m0-clip-fit.md`).
- **5 poses** = respaldo cuando no está el volcado local de esa base. No es un
  error: el juego tampoco depende del volcado.
- **claves** cuenta las claves del clip reconstruido (todos los tracks); en un
  clip denso son cientos, en uno de 5 poses son 60 (12 tracks × 5).
- El rótulo de `F` superpone el nombre (base o `id`) y la duración sobre el
  cuerpo, con contorno para que se lea.

## 4. Cómo se usa para revisar fidelidad (sin votar)

1. Abrir la galería y recorrer las 14 bases. El clip ya está **retimeado al
   `playback_s`** de la técnica, no a la duración cruda de la animación base.
2. Poner `F` y mirar el rótulo mientras se reproduce: sirve para comprobar que
   el pico cae cerca del `hesitate` y el golpe del `impact`, sin tener que
   mirar el CSV.
3. Pulsar `S` en la misma base: el clip cambia al **mismo juego de poses**
   repartido por igual en el tiempo. Se puede alternar `S` varias veces
   (`ESPACIO` reinicia) para **ver** cuánto aporta el retiming medido.
   Esto es exactamente el contraste del A/B, pero aquí se sabe cuál es cuál.
4. En modo técnicas, recorrer las 82 para ver qué bases están cubiertas y
   cuáles caen al clip de 5 poses (`Origen: base` / `MOD (Nitoryu)` y la línea
   de reconstrucción lo dicen).
5. Las comprobaciones de fidelidad numérica siguen en
   `scripts/compare_clips.py`, `test_clip_fit.gd` y `test_acceptance_clips.gd`;
   la galería no sustituye esas medidas, las hace mirar.

## 5. Cómo se abre

Sin ventana, para comprobar que carga:

```bat
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game --quit-after 240 scenes/clip_gallery.tscn
```

Con ventana:

```bat
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --path game scenes/clip_gallery.tscn
```

`re game -Play` **no** sirve: `scripts/game.ps1` solo conoce `-Play` y `-Play
-Model`. Para tener un acceso directo habría que añadir un interruptor (por
ejemplo `-Gallery`) y lanzar la escena con `--path $Game scenes/clip_gallery.tscn`.
No se tocó `game.ps1` (lo hace el coordinador).

### 5.1 Clips densos

El volcado de la referencia vive en `re/kenshi/reference/` (ignorado por git).
Sin él, la galería se ve con los clips de 5 poses y lo dice en el HUD. Para
enseñar los densos desde un worktree o una máquina sin el volcado en la ruta
habitual, se apunta la variable que ya usa `clip_fit.gd`:

```bat
set CLIP_FIT_REFERENCE_DIR=C:\ruta\a\re\kenshi\reference
```

Con el volcado, las 14 bases son densas (12–26 claves por hueso) y las 45
técnicas que las usan también; las otras 37 siguen en 5 poses porque su base no
tiene volcado.

## 6. Test

```bat
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_clip_gallery.gd
== CLIP GALLERY OK ==
```

Comprueba: la escena carga con maniquí, cámara, luz, piso, idle y clip; el modo
bases lista **14** (orden documentado, 45 técnicas cubiertas); cada base
construye clip válido con `duration == playback_s`; el control de `S` conserva
las mismas poses y reparte las claves por igual (y en denso conserva el número
de claves); el modo técnicas lista **82** (44 + 38, sin duplicados, en el orden
de los JSON) y **cada una** construye clip válido con `duration == playback_s`,
con su base y su marca de mod; el HUD no filtra `measured`/`uniform` en modo
medido; y las teclas responden, incluida `T` y `ESC` sin romper la escena.

El resultado depende del volcado: **356 checks** sin referencia (14 bases + 82
técnicas en 5 poses) y **370** con referencia (las 14 bases densas). Es la
**suite 40** que el coordinador añade a `scripts/game.ps1`; el test no edita el
lanzador.

## 7. Límites

- **No es una votación.** No escribe `ab_results.csv`, no etiqueta pares y no
  oculta qué versión se ve. Para el A/B ciego sigue estando `re game -Play -AB`.
- **Solo animación.** El maniquí está quieto en el sitio: no hay
  desplazamiento, hit-stop, daño ni rival. La cámara no se mueve y no hay
  órbita; es la composición fija de la arena.
- **El maniquí siempre lleva la katana.** Las técnicas de puño/patada
  (`ma chudan`, patadas…) se ven con la espada en la mano: el clip es el gesto
  de huesos, no el arma de la técnica.
- **Solo 45 de las 82 técnicas tienen base densa.** Las demás usan el clip de 5
  poses de su base y el HUD lo indica.
- **Sin volcado local** no hay clips densos: se ven los de 5 poses (y el HUD lo
  dice). La galería nunca lee el volcado desde `res://` ni lo hornea.
- **Sin texto de Kenshi.** Nombres de base, ids de técnica y números propios;
  ninguna cadena del juego original.
- **No toca nada más.** No modifica `arena_model.gd`, `ab_test.gd`,
  `clip_selector.gd`, los `clip_*.gd`, `game/data/` ni `scripts/game.ps1`.
