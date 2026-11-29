# Plantilla — Ficha de mecánica

Copiar un bloque por mecánica. Borrar lo que no aplique. Regla: si alguien sin el
binario no puede reimplementarla leyendo esto, falta información.

---

## MEC-000 — <nombre de la mecánica>

**Estado:** `observada` | `medida` | `validada`
**Confianza:** alta / media / baja
**Build analizado:** `appid:depot:manifest` o `sha256 del exe`
**Fecha:** AAAA-MM-DD

### 1. Propósito
¿Qué problema de diseño resuelve? ¿Qué siente el jugador?
Una o dos frases. Sin esto, la ficha es una lista de números sin sentido.

### 2. Bucle
- **Disparador:** qué la activa (input, colisión, tick, evento).
- **Acción:** qué hace el sistema internamente.
- **Feedback:** qué percibe el jugador (visual, sonido, número en pantalla).

```
[disparador] -> [cálculo] -> [aplicación de estado] -> [feedback]
```

### 3. Variables y parámetros

| Nombre | Tipo | Valor medido | Unidad | Notas |
|---|---|---|---|---|
| base_damage | float | 12.0 | hp | a nivel 1 |
| falloff | float | 0.85 | /m | por metro de distancia |

### 4. Fórmula / regla

```
damage = base * pow(falloff, max(0, dist - range_min))
damage = clamp(damage, min_damage, max_damage)
```

- **Curva:** lineal / exponencial / sigmoide / tabla / interpolada
- **Topes:** mínimo, máximo, saturación
- **Orden de operaciones:** (importa cuando hay redondeos o truncamientos a int)

### 5. Estados y transiciones

| Estado | Entra cuando | Sale cuando | Efecto |
|---|---|---|---|
| idle | ... | ... | ... |
| cooldown | ... | timer = 0 | no dispara |

### 6. Casos límite (los que revelan la implementación)
- Distancia 0:
- Valor negativo / división por cero:
- Simultaneidad (dos eventos en el mismo tick):
- Redondeo (int vs float):
- Persistencia entre sesiones:

### 7. Evidencia
- **Observación en juego:** qué se probó, cuántas muestras, tabla de datos.
- **Dónde se confirmó:** `símbolo::función` / RVA del build / offset de config.
  (Solo como trazabilidad, nunca como instrucción de copia.)
- **Capturas/saves:** ruta dentro de `re/<slug>/memory/`.

### 8. Reimplementación de referencia
Pseudocódigo propio, independiente del original:

```python
def compute_damage(base, dist, falloff=0.85, range_min=2.0, minimum=1.0):
    d = base * falloff ** max(0.0, dist - range_min)
    return max(minimum, d)
```

### 9. Qué NO se copia
- Nombres, arte, sonidos, textos, niveles.
- Constantes de *feeling* no esenciales (si no cambian la mecánica, se ajustan a gusto).

### 10. Pendientes
- [ ] validar caso límite X
- [ ] medir comportamiento en dificultad alta
