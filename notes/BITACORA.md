# Bitácora

Una entrada por sesión. La pregunta va **antes** de abrir cualquier herramienta.

---

## AAAA-MM-DD — <título>

**Pregunta:** ¿...?
**Juego / build:**
**Tiempo:**

### Hecho
-

### Hallado
-

### Siguiente
-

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
