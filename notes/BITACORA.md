# Bitácora

Una entrada por sesión. La pregunta va **antes** de abrir cualquier herramienta.

---

## 2026-11-29 — Retiming + modelo M0 (continuación)

**Pregunta:** ¿con qué seguimos y por qué el MCP de Ghidra se desconectó?
**Juego / build:** Kenshi 1.0.68 (solo datos ya extraídos)
**Tiempo:** 1 sesión

### Hecho
- **Ghidra reparado**: el MCP no arrancaba por `kenshi.lock` huérfano, retenido
  por 3 `pyghidra-mcp` vivos del 28/11. Nuevo `re ghidra-fix` (mata huérfanos,
  borra locks, `-Verify` prueba arranque real).
- **git init** + primeros commits (antes no había repo pese al `.gitignore`).
- **Retiming**: `game/scripts/retiming.gd` (mapa piecewise-linear, remapeo de
  claves, recorte, `length`), `swing_clip.gd` (clip propio de 4 poses),
  `arena.gd` ahora posa desde el clip retimeado. 40 checks en `test_retiming.gd`.
- **Modelo low-poly**: `blender/make_m0_mannequin.py` genera por CLI headless
  maniquí de 204 tris, 20 huesos, katana en `BoneAttachment3D`; importa en Godot.
- **Arena con modelo**: `arena_model.gd` + `arena_model.tscn`, `re game -Play -Model`.
- `re game -Test` corre 3 suites y agrega exit code (0).

### Hallado
- Un `pyghidra-mcp` huérfano **mantiene el lock** del proyecto: cualquier sesión
  posterior de Ghidra muere con `LockException`. Por eso no aparecían sus tools.
- `Animation.track_interpolate()` **no existe** en Godot 4.7: hay que interpolar
  las claves a mano (`track_get_key_value` + `Quaternion.slerp`).
- Las lambdas de GDScript capturan **por valor**: para leer `tl.t` desde una señal
  hay que acumular en Array/Dictionary, no asignar a una local.
- `min()` devuelve Variant y con inferencia estricta rompe el parseo: usar `mini()`.
- Con claves de rotación, un salto de más de π entre keys hace que el slerp tome
  el camino largo: el arco se mantiene < π por tramo.

### Siguiente
- Ver `re game -Play -Model` y ajustar `ARM_SIGN`/`ELBOW_SIGN` y cámara.
- Llevar el arco a keyframes de hueso en `blender/m0.blend` y retimearlo.
- Test A/B ciego.

---

## 2026-11-28 — Arranque del proyecto

**Pregunta:** ¿qué toolkit necesito para extraer mecánicas de un juego de Steam?
**Hecho:** estructura del repo, `Get-Tools.ps1`, `detect.ps1`, `peinfo.py`,
plantillas de metodología/legal/ficha.
**Hallado:** —
**Siguiente:** elegir el juego objetivo y correr el triage.

## 2026-11-28 — Toolkit verificado + decisión MCP

**Pregunta:** ¿Ghidra sirve tal cual o necesito un MCP?
**Hecho:** descarga de 8 herramientas; `DumpDecomp.java` probado (473 funciones
de notepad.exe volcadas); JDK 25 portátil; MCP headless (`pyghidra-mcp`).

**Hallado (bloqueos reales):**
1. Ghidra 12.2 exige **JDK 25** (no 21). El winget de Microsoft se quedaba
   esperando UAC → se instaló Temurin 25 portátil.
2. La **`ñ`** del nombre de la carpeta rompe Ghidra: Java corrompe el classpath
   (`Opaque part contains invalid character`). Solución: Ghidra y JDK viven en
   `%USERPROFILE%\rea-tools` (ASCII) y `tools/` los enlaza con junctions.
3. La política de ejecución bloquea `.ps1` → lanzador `re.cmd`.

**Decidido:** usar **pyghidra-mcp** (headless, streamable HTTP) en vez del plugin
de GUI, porque el agente no puede operar la CodeBrowser.

**Siguiente:** conectar el MCP y apuntarlo al ejecutable del juego elegido.
