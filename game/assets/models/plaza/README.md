# Modelos de la plaza — kkyqr Low Poly City Kit (CC0 1.0)

Los `.glb` de esta carpeta son 9 piezas del **Low Poly City Kit** de kkyqr,
pasadas por `blender/kit_normalize.py` (1 unidad = 1 metro, base en el origen,
frente a −Z de glTF) y con nombres `<pieza>_norm.glb`.

- Fuente: https://github.com/kayquer/kit-cidade-lowpoly
- Licencia: **CC0 1.0 Universal** (dominio público; atribución opcional).
  https://github.com/kayquer/kit-cidade-lowpoly/blob/main/LICENSE
- Autor: kkyqr (Kayquer). Kit de 129 modelos low-poly, colores planos, sin
  texturas, ≤1.500 triángulos por modelo.

Piezas usadas y altura objetivo (ver `blender/kits/plaza_targets.json` y el
manifest `blender/kits/plaza_manifest.json`):

| Fuente | Uso | Altura objetivo |
|---|---|---|
| `residencial/casa_simples.glb` | casa con techo de zinc | 4,4 m |
| `residencial/casa_sobrado.glb` | casa de dos plantas con zinc | 6,0 m |
| `comercial/mercado.glb` | tienda con toldo | 3,6 m |
| `mobiliario/cerca_madeira.glb` | cerca | 1,15 m |
| `mobiliario/barril_chuva.glb` | bidones | 0,95 m |
| `mobiliario/placa_educativa.glb` | cartel del sitio | 1,9 m |
| `mobiliario/banco_praca.glb` | banco | 0,90 m |
| `mobiliario/poste_luz.glb` | faroles | 4,2 m |
| `vegetacao/arbustos.glb` | arbustos | 1,0 m |

El tejado del kit era teja roja (`telhado_vermelho`); el juego lo sustituye por
un material de zinc galvanizado (`_tint_roofs`) y apaga la losa de pasto que
traen las casas (`_tint_material`). No se reutiliza nada de Kenshi.
