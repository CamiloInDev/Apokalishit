# Bitácora

Una entrada por sesión. La pregunta va **antes** de abrir cualquier herramienta.

---

## 2026-11-29 — Rig del brazo: katana empuñada y poses sagitales

**Pregunta:** ¿por qué las poses del brazo salen giradas/laterales en la arena
con modelo, y por qué la katana flota?
**Juego / build:** Kenshi 1.0.68 (solo datos ya extraídos)
**Tiempo:** 1 sesión

### Hecho
- **Katana empuñada**: `crear_katana()` en `make_m0_mannequin.py` fija
  `matrix_world` (giro −140° en X + traslación) después de emparentar al hueso,
  en vez de `location`/`rotation_euler` en espacio de hueso. Antes el mango
  estaba a 1.5 m de la mano; ahora la caja del arma contiene el hueso `hand.R`.
- **Rotación de la hoja**: de −80° (al frente) a −140° (colgando adelante/abajo).
  Con −80°, al girar el hombro adelante en el impacto la punta terminaba a 2.15 m
  de altura, apuntando al cielo.
- **Poses en plano sagital**: nuevo `game/scripts/bone_pose.gd` con
  `rotate_bone(sk, idx, angle)`; el eje se calcula desde el `rest` global del
  hueso (`sagittal_axis`), así no depende del `roll`.
- **Arena**: `arena_model.gd` usa `BonePose`, `ARM_SIGN = ELBOW_SIGN = +1`.
- **Tests**: nueva suite `test_arm.gd` (14 checks) + `re game -Test` corre 4.
- **Capturas sin GUI**: `game/scripts/shot_poses.gd` renderiza las 3 poses a
  `game/shots/` (ignorado por git).

### Hallado
1. **`Skeleton3D.set_bone_pose_rotation()` está roto en 4.7.2** cuando el `rest`
   local del hueso no es la identidad: pasar la rotación **identidad** movía la
   mano 0.85 m (hombro) y 0.71 m (húmero). Reproducido en un esqueleto sintético
   de 3 huesos, así que no es cosa del `.glb`. `set_bone_pose(bone, rest * R)`
   sí respeta la jerarquía y es lineal con el ángulo.
2. El `roll` de los huesos no era la causa (probado con roll 90: seguía igual);
   el eje se resuelve midiendo el `rest` global.
3. Un `.glb` regenerado **no se reimporta** cuando se lanza un script con `-s`
   (el modo script no escanea imports): hay que borrar `.godot/imported/<glb>-*`.
4. La lectura de una imagen ya vista en la sesión puede devolver la versión
   anterior; para comparar hay que escribir a un nombre nuevo.

### Siguiente
- Clip de hueso real en Blender (`m0.blend`) y retimearlo; incluye la muñeca
  (hoy la hoja cuelga en el amago).
- Test A/B ciego.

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
