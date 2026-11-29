#!/usr/bin/env python3
"""ogre_mesh.py - lee una malla `.mesh` de OGRE y la vuelca a OBJ + JSON.

Los `.mesh` de Kenshi y de sus mods son `[MeshSerializer_v1.8]` / `v1.100` de
OGRE. Este parser lee lo justo para MEDIR: vertices, triangulos, AABB,
materiales y el nombre de los submeshes. No interpreta materiales ni texturas
(el `.material` de Kenshi no se carga) ni animaciones de morph.

Formato (OgreMeshFileFormat.h), tal y como lo escribe Kenshi:

    fichero = uint16 0x1000 + "[MeshSerializer_vX]\n" + chunks
    chunk   = uint16 id + uint32 length (incluye la cabecera de 6 bytes) + datos

    0x3000 MESH            uint8 skeletallyAnimated + chunks
      0x4000 SUBMESH       string material (hasta '\\n') + uint8 shared
                           + uint32 indexCount + uint8 indexes32 + indices
                           + [0x5000 GEOMETRY] + 0x4010 operacion
                           + 0x4100 asignacion de hueso (repetible)
      0x5000 GEOMETRY      uint32 vertexCount + 0x5100 declaracion
                           + 0x5200 vertex buffer (repetible)
      0x9000 BOUNDS        7 floats: min(3) max(3) radio
      0xA000 nombres de submesh (0xA100 cada uno)

    0x5100 DECLARACION     elementos 0x5110; cada uno = 10 bytes
                           uint16 source, uint16 tipo, uint16 semantica,
                           uint16 offset, uint16 indice
    0x5200 VERTEX BUFFER   uint16 bindIndex, uint16 vertexSize, 0x5210 datos
    0x5210 VERTEX DATA     vertexCount x vertexSize bytes crudos

Ojo: el `offset` del elemento de vertice aqui son 2 bytes y no un `size_t` de
8, que es lo que escribe OGRE en x64. Se comprobo con la declaracion real
(posicion 0, normal 12, uv 24, tangente 32 sobre un stride de 44) y con el
tamano declarado de cada chunk, que cuadra al byte. Si un fichero no cuadra, el
parser lo dice en `warnings`/levanta `OgreMeshError` en vez de inventar.

Unidades: Kenshi trabaja en decimas de metro (1 u = 0.1 m; ver
`docs/referencia-kenshi.md` §2). Es una convencion del proyecto, no un dato del
fichero; por eso el JSON da el AABB en unidades y en metros.

Uso:
    python scripts/ogre_mesh.py <malla.mesh | directorio> [--out DIR]
                               [--limit N] [--scale 0.1] [--no-obj]

La salida por defecto es `re/kenshi/reference/mesh/`, que esta en `.gitignore`:
las mallas son de Kenshi y se observan para medir, nunca se usan en el juego.
"""
from __future__ import annotations

import json
import struct
import sys
from pathlib import Path

# --- chunks ---------------------------------------------------------------- #
M_HEADER = 0x1000
M_MESH = 0x3000
M_SUBMESH = 0x4000
M_SUBMESH_OPERATION = 0x4010
M_SUBMESH_BONE_ASSIGNMENT = 0x4100
M_SUBMESH_TEXTURE_ALIAS = 0x4200
M_MESH_GEOMETRY = 0x5000
M_GEOMETRY_VERTEX_DECLARATION = 0x5100
M_GEOMETRY_VERTEX_ELEMENT = 0x5110
M_GEOMETRY_VERTEX_BUFFER = 0x5200
M_GEOMETRY_VERTEX_BUFFER_DATA = 0x5210
M_MESH_SKELETON_LINK = 0x6000
M_MESH_BOUNDS = 0x9000
M_SUBMESH_NAME_TABLE = 0xA000
M_SUBMESH_NAME_TABLE_ELEMENT = 0xA100

# --- VertexElementType ------------------------------------------------------ #
VET_FLOAT1, VET_FLOAT2, VET_FLOAT3, VET_FLOAT4 = 0, 1, 2, 3
VET_COLOUR, VET_SHORT1, VET_SHORT2, VET_SHORT3, VET_SHORT4 = 4, 5, 6, 7, 8
VET_UBYTE4, VET_COLOUR_ARGB, VET_COLOUR_ABGR = 9, 10, 11

# bytes y componentes de cada tipo
_TYPE_LAYOUT = {
    VET_FLOAT1: (4, 1, "f"), VET_FLOAT2: (8, 2, "f"), VET_FLOAT3: (12, 3, "f"),
    VET_FLOAT4: (16, 4, "f"), VET_COLOUR: (4, 1, "B"),
    VET_SHORT1: (2, 1, "h"), VET_SHORT2: (4, 2, "h"), VET_SHORT3: (6, 3, "h"),
    VET_SHORT4: (8, 4, "h"), VET_UBYTE4: (4, 4, "B"),
    VET_COLOUR_ARGB: (4, 1, "B"), VET_COLOUR_ABGR: (4, 1, "B"),
}

# --- VertexElementSemantic -------------------------------------------------- #
VES_POSITION, VES_BLEND_WEIGHTS, VES_BLEND_INDICES = 1, 2, 3
VES_NORMAL, VES_DIFFUSE, VES_SPECULAR = 4, 5, 6
VES_TEXCOORD, VES_BINORMAL, VES_TANGENT = 7, 8, 9
VES_BLEND_WEIGHTS2, VES_BLEND_INDICES2 = 10, 11

SEMANTIC_NAMES = {
    VES_POSITION: "position", VES_BLEND_WEIGHTS: "blend_weights",
    VES_BLEND_INDICES: "blend_indices", VES_NORMAL: "normal",
    VES_DIFFUSE: "diffuse", VES_SPECULAR: "specular",
    VES_TEXCOORD: "texcoord", VES_BINORMAL: "binormal", VES_TANGENT: "tangent",
    VES_BLEND_WEIGHTS2: "blend_weights2", VES_BLEND_INDICES2: "blend_indices2",
}

# --- operaciones de submesh ------------------------------------------------- #
OT_TRIANGLE_LIST, OT_TRIANGLE_STRIP, OT_TRIANGLE_FAN = 4, 5, 6

# 1 unidad de Kenshi = 0.1 m (convencion del proyecto, docs/referencia-kenshi.md)
KENSHI_UNITS_PER_M = 10.0
UNITS_PER_M = KENSHI_UNITS_PER_M  # nombre corto usado en el resto del modulo

DEFAULT_OUT = Path("re") / "kenshi" / "reference" / "mesh"


class OgreMeshError(Exception):
    """Cabecera o chunk que no cuadra con el formato esperado."""


# --------------------------------------------------------------------------- #
# lectura de bajo nivel
# --------------------------------------------------------------------------- #
def _need(buf: bytes, pos: int, n: int, where: str) -> None:
    if pos < 0 or pos + n > len(buf):
        raise OgreMeshError(f"{where}: se piden {n} bytes en {pos} y el fichero "
                            f"mide {len(buf)}")


def _u16(buf: bytes, pos: int) -> int:
    _need(buf, pos, 2, "u16")
    return struct.unpack_from("<H", buf, pos)[0]


def _u32(buf: bytes, pos: int) -> int:
    _need(buf, pos, 4, "u32")
    return struct.unpack_from("<I", buf, pos)[0]


def _read_string(buf: bytes, pos: int, limit: int, where: str) -> tuple[str, int]:
    end = buf.find(b"\n", pos, min(pos + limit, len(buf)))
    if end < 0:
        raise OgreMeshError(f"{where}: cadena sin terminador en {pos}")
    return buf[pos:end].decode("latin-1", "replace"), end + 1


def _read_chunk(buf: bytes, pos: int, end: int, where: str) -> tuple[int, int, int]:
    """Devuelve (id, fin_datos, inicio_datos) y valida los limites."""
    _need(buf, pos, 6, where)
    cid, clen = struct.unpack_from("<HI", buf, pos)
    if clen < 6 or pos + clen > end:
        raise OgreMeshError(f"{where}: chunk 0x{cid:04x} con longitud {clen} "
                            f"en {pos} (limite {end})")
    return cid, pos + clen, pos + 6


# --------------------------------------------------------------------------- #
# estructuras de salida
# --------------------------------------------------------------------------- #
class SubMesh:
    def __init__(self, material: str):
        self.material = material
        self.vertices: list[tuple[float, float, float]] = []
        self.normals: list[tuple[float, float, float]] = []
        self.uvs: list[tuple[float, float]] = []
        self.indices: list[int] = []
        self.operation = OT_TRIANGLE_LIST
        self.bones: list[int] = []       # huesos referenciados por asignaciones
        self.vertex_count = 0
        self.name = ""

    def triangles(self) -> list[tuple[int, int, int]]:
        idx = self.indices
        if self.operation == OT_TRIANGLE_STRIP:
            return [(idx[i], idx[i + 1], idx[i + 2]) for i in range(len(idx) - 2)]
        if self.operation == OT_TRIANGLE_FAN:
            return [(idx[0], idx[i], idx[i + 1]) for i in range(1, len(idx) - 1)]
        return [(idx[i], idx[i + 1], idx[i + 2])
                for i in range(0, len(idx) - 2, 3)]

    def triangle_count(self) -> int:
        return len(self.triangles()) if self.operation in (
            OT_TRIANGLE_LIST, OT_TRIANGLE_STRIP, OT_TRIANGLE_FAN) else 0


class MeshData:
    def __init__(self, name: str):
        self.name = name
        self.version = ""
        self.skeletally_animated = False
        self.submeshes: list[SubMesh] = []
        self.bounds: tuple | None = None   # (min3, max3, radio) del fichero
        self.skeleton = ""                 # .skeleton vinculado (0x6000)
        self.warnings: list[str] = []

    # -- medidas ------------------------------------------------------------ #
    def vertex_count(self) -> int:
        return sum(len(s.vertices) for s in self.submeshes)

    def triangle_count(self) -> int:
        return sum(s.triangle_count() for s in self.submeshes)

    def aabb(self) -> tuple[tuple, tuple]:
        lo = [float("inf")] * 3
        hi = [float("-inf")] * 3
        for sm in self.submeshes:
            for v in sm.vertices:
                for k in range(3):
                    if v[k] < lo[k]:
                        lo[k] = v[k]
                    if v[k] > hi[k]:
                        hi[k] = v[k]
        if lo[0] == float("inf"):
            return (0.0, 0.0, 0.0), (0.0, 0.0, 0.0)
        return tuple(lo), tuple(hi)

    def materials(self) -> list[str]:
        seen: list[str] = []
        for sm in self.submeshes:
            if sm.material not in seen:
                seen.append(sm.material)
        return seen

    def profile(self, slices: int = 24) -> dict | None:
        """Seccion transversal a lo largo del eje mas largo (para medir guarda).

        Reparte los vertices en `slices` franjas del eje mayor y mide el ancho de
        los otros dos ejes en cada franja. La franja mas ancha es la guarda; la
        mediana es la hoja o el mango segun donde caiga. Es una HEURISTICA de
        medida, no una segmentacion: no distingue mango, tsuba y hoja.
        """
        lo, hi = self.aabb()
        size = [hi[k] - lo[k] for k in range(3)]
        if max(size) <= 0.0:
            return None
        axis = max(range(3), key=lambda k: size[k])
        minor = [k for k in range(3) if k != axis]
        cells = [[float("inf"), float("-inf"), float("inf"), float("-inf")]
                 for _ in range(slices)]
        for sm in self.submeshes:
            for v in sm.vertices:
                i = int((v[axis] - lo[axis]) / size[axis] * slices)
                i = min(max(i, 0), slices - 1)
                c = cells[i]
                c[0] = min(c[0], v[minor[0]])
                c[1] = max(c[1], v[minor[0]])
                c[2] = min(c[2], v[minor[1]])
                c[3] = max(c[3], v[minor[1]])
        widths: list[list[float] | None] = []
        for c in cells:
            if c[0] == float("inf"):
                widths.append(None)
            else:
                widths.append([round((c[1] - c[0]) / UNITS_PER_M, 4),
                               round((c[3] - c[2]) / UNITS_PER_M, 4)])
        filled = [w for w in widths if w is not None]
        if not filled:
            return None
        maxima = [max(w[0], w[1]) for w in filled]
        median = sorted(maxima)[len(maxima) // 2]
        return {
            "axis": "xyz"[axis],
            "slices": slices,
            "max_width_m": round(max(maxima), 4),
            "median_width_m": round(median, 4),
            "widths_m": widths,
        }

    def stats(self) -> dict:
        lo, hi = self.aabb()
        size = tuple(hi[k] - lo[k] for k in range(3))
        data = {
            "file": self.name,
            "version": self.version,
            "skeletally_animated": self.skeletally_animated,
            "vertices": self.vertex_count(),
            "triangles": self.triangle_count(),
            "aabb": {
                "min": [round(v, 6) for v in lo],
                "max": [round(v, 6) for v in hi],
                "size": [round(v, 6) for v in size],
                "size_m": [round(v / UNITS_PER_M, 6) for v in size],
            },
            "materials": self.materials(),
            "profile": self.profile(),
            "submeshes": [
                {
                    "name": sm.name,
                    "material": sm.material,
                    "vertices": len(sm.vertices),
                    "triangles": sm.triangle_count(),
                    "indices": len(sm.indices),
                    "operation": sm.operation,
                    "bones": sorted(set(sm.bones)),
                }
                for sm in self.submeshes
            ],
        }
        if self.bounds is not None:
            bmin, bmax, radius = self.bounds
            data["bounds_file"] = {
                "min": [round(v, 6) for v in bmin],
                "max": [round(v, 6) for v in bmax],
                "radius": round(radius, 6),
            }
        if self.skeleton:
            data["skeleton"] = self.skeleton
        if self.warnings:
            data["warnings"] = self.warnings
        return data


# --------------------------------------------------------------------------- #
# parser
# --------------------------------------------------------------------------- #
def _parse_vertex_declaration(buf: bytes, pos: int, end: int,
                              warnings: list[str]) -> tuple[list[dict], int]:
    cid, cend, _ = _read_chunk(buf, pos, end, "declaracion de vertices")
    if cid != M_GEOMETRY_VERTEX_DECLARATION:
        raise OgreMeshError(f"se esperaba 0x5100 y hay 0x{cid:04x}")
    elements: list[dict] = []
    q = pos + 6
    while q < cend:
        eid, eend, dstart = _read_chunk(buf, q, cend, "elemento de vertice")
        if eid != M_GEOMETRY_VERTEX_ELEMENT:
            raise OgreMeshError(f"se esperaba 0x5110 y hay 0x{eid:04x}")
        payload = eend - dstart
        # 10 bytes (Kenshi). Se acepta tambien el layout x64 de OGRE (20) por si
        # acaso: uint16 source + size_t offset + 2 enums de 4 + uint16 indice.
        if payload == 10:
            source, vtype, semantic, offset, index = struct.unpack_from("<5H", buf, dstart)
        elif payload == 20:
            source, offset, vtype, semantic, index = struct.unpack_from(
                "<HQIIH", buf, dstart)
        else:
            raise OgreMeshError(f"elemento de vertice de {payload} bytes "
                                f"(se esperaban 10)")
        if vtype not in _TYPE_LAYOUT:
            raise OgreMeshError(f"tipo de vertice {vtype} desconocido")
        elements.append({
            "source": source, "type": vtype, "semantic": semantic,
            "offset": offset, "index": index,
            "name": SEMANTIC_NAMES.get(semantic, f"sem_{semantic}"),
        })
        q = eend
    if not elements:
        warnings.append("declaracion de vertices vacia")
    return elements, cend


def _parse_vertex_buffers(buf: bytes, pos: int, end: int, vertex_count: int,
                          elements: list[dict],
                          warnings: list[str]) -> tuple[dict[int, bytes], int]:
    """Devuelve {bind: datos crudos} y la posicion donde sigue el submesh."""
    buffers: dict[int, bytes] = {}
    q = pos
    while q < end:
        # los chunks que van tras los buffers no son 0x5200: se para
        if q + 6 > end or _u16(buf, q) != M_GEOMETRY_VERTEX_BUFFER:
            break
        cid, cend, dstart = _read_chunk(buf, q, end, "vertex buffer")
        bind = _u16(buf, dstart)
        r = dstart + 2
        if r + 2 > cend:
            raise OgreMeshError("vertex buffer sin datos")
        # Kenshi escribe el stride; OGRE clasico no. Se distingue por el chunk.
        if _u16(buf, r) == M_GEOMETRY_VERTEX_BUFFER_DATA:
            stride = 0
        else:
            stride = _u16(buf, r)
            r += 2
        did, dend, ddstart = _read_chunk(buf, r, cend, "datos de vertex buffer")
        if did != M_GEOMETRY_VERTEX_BUFFER_DATA:
            raise OgreMeshError(f"se esperaba 0x5210 y hay 0x{did:04x}")
        raw = buf[ddstart:dend]
        if stride == 0:
            # sin stride explicito: se deduce de la declaracion
            stride = max((e["offset"] + _TYPE_LAYOUT[e["type"]][0]
                          for e in elements if e["source"] == bind), default=0)
        if stride and vertex_count and len(raw) != stride * vertex_count:
            warnings.append(
                f"buffer {bind}: {len(raw)} bytes para {vertex_count} vertices "
                f"de {stride} (esperados {stride * vertex_count})")
        buffers[bind] = raw
        q = cend
    return buffers, q


def _decode_vertices(vertex_count: int, elements: list[dict],
                     buffers: dict[int, bytes]) -> tuple[list, list, list]:
    vertices: list[tuple[float, float, float]] = []
    normals: list[tuple[float, float, float]] = []
    uvs: list[tuple[float, float]] = []

    def read_el(raw: bytes, base: int, el: dict):
        size, comps, fmt = _TYPE_LAYOUT[el["type"]]
        off = base + el["offset"]
        if off + size > len(raw):
            return None
        return struct.unpack_from("<" + fmt * comps, raw, off)

    for i in range(vertex_count):
        v = (0.0, 0.0, 0.0)
        n = (0.0, 0.0, 0.0)
        uv = (0.0, 0.0)
        for el in elements:
            raw = buffers.get(el["source"])
            if raw is None:
                continue
            stride = el.get("stride") or 0
            base = i * stride if stride else i * _guess_stride(elements, el["source"])
            val = read_el(raw, base, el)
            if val is None:
                continue
            if el["semantic"] == VES_POSITION:
                if len(val) >= 3:
                    v = (float(val[0]), float(val[1]), float(val[2]))
            elif el["semantic"] == VES_NORMAL:
                if len(val) >= 3:
                    n = (float(val[0]), float(val[1]), float(val[2]))
            elif el["semantic"] == VES_TEXCOORD and el["index"] == 0:
                if len(val) >= 2:
                    uv = (float(val[0]), float(val[1]))
        vertices.append(v)
        normals.append(n)
        uvs.append(uv)
    return vertices, normals, uvs


def _guess_stride(elements: list[dict], source: int) -> int:
    return max((e["offset"] + _TYPE_LAYOUT[e["type"]][0]
                for e in elements if e["source"] == source), default=0)


def _parse_geometry(buf: bytes, pos: int, end: int, warnings: list[str]) -> dict:
    cid, cend, dstart = _read_chunk(buf, pos, end, "geometria")
    if cid != M_MESH_GEOMETRY:
        raise OgreMeshError(f"se esperaba 0x5000 y hay 0x{cid:04x}")
    vertex_count = _u32(buf, dstart)
    q = dstart + 4
    elements, q = _parse_vertex_declaration(buf, q, cend, warnings)
    buffers, q = _parse_vertex_buffers(buf, q, cend, vertex_count, elements, warnings)
    for el in elements:
        el["stride"] = _guess_stride(elements, el["source"])
    if q != cend:
        warnings.append(f"geometria: quedan {cend - q} bytes sin leer")
    vertices, normals, uvs = _decode_vertices(vertex_count, elements, buffers)
    return {"vertices": vertices, "normals": normals, "uvs": uvs,
            "elements": elements, "count": vertex_count, "end": cend}


# chunks que marcan el final de un submesh (empieza otro, o son de la malla)
_END_OF_SUBMESH = {M_SUBMESH, M_MESH_BOUNDS, M_SUBMESH_NAME_TABLE,
                   0x6000,    # M_MESH_SKELETON_LINK
                   0xB000,    # edge lists
                   0xC000}    # LOD levels


def _parse_submesh(buf: bytes, pos: int, end: int, mesh: MeshData,
                   shared_geom: dict | None) -> int:
    """Lee un submesh y devuelve donde acaba DE VERDAD.

    No se fia de la longitud declarada en la cabecera: los `.mesh` de Kenshi en
    v1.8 la escriben corta (p.ej. `katana05_bare` declara 57114 donde hay
    57216). Se recorre por estructura: los campos, y despues chunks hasta que
    aparezca uno que ya no es del submesh.
    """
    cid, cend, dstart = _read_chunk(buf, pos, end, "submesh")
    if cid != M_SUBMESH:
        raise OgreMeshError(f"se esperaba 0x4000 y hay 0x{cid:04x}")
    material, q = _read_string(buf, dstart, 256, "nombre del material")
    sm = SubMesh(material)
    shared = buf[q]
    q += 1
    index_count = _u32(buf, q)
    q += 4
    indexes32 = buf[q]
    q += 1
    if indexes32 not in (0, 1):
        raise OgreMeshError(f"bandera indexes32 invalida ({indexes32})")
    width = 4 if indexes32 else 2
    if q + index_count * width > end:
        raise OgreMeshError(f"submesh '{material}': {index_count} indices no caben")
    fmt = "<%d%s" % (index_count, "I" if indexes32 else "H")
    sm.indices = list(struct.unpack_from(fmt, buf, q)) if index_count else []
    q += index_count * width

    geom = shared_geom if shared else None
    # chunks que siguen: geometria propia y metadatos
    while q + 6 <= end:
        scid = _u16(buf, q)
        if scid in _END_OF_SUBMESH:
            break
        _, send, sdstart = _read_chunk(buf, q, end, f"submesh '{material}'")
        if scid == M_MESH_GEOMETRY:
            geom = _parse_geometry(buf, q, end, mesh.warnings)
        elif scid == M_SUBMESH_OPERATION:
            sm.operation = _u16(buf, sdstart)
        elif scid == M_SUBMESH_BONE_ASSIGNMENT:
            # uint32 vertexIndex + uint16 boneIndex + float32 weight = 10 bytes
            vertex_index = _u32(buf, sdstart)
            bone_index = _u16(buf, sdstart + 4)
            weight = struct.unpack_from("<f", buf, sdstart + 6)[0]
            sm.bones.append(bone_index)
            if vertex_index >= 0xFFFFFFFF:
                mesh.warnings.append(f"asignacion de hueso {bone_index} sin vertice")
            elif not -0.001 <= weight <= 1.001:
                mesh.warnings.append(f"peso {weight:.3f} fuera de 0..1 (hueso {bone_index})")
        q = send

    if geom is None:
        if shared:
            mesh.warnings.append(f"submesh '{material}' comparte geometria y no hay")
        else:
            mesh.warnings.append(f"submesh '{material}' sin geometria")
    else:
        sm.vertices = geom["vertices"]
        sm.normals = geom["normals"]
        sm.uvs = geom["uvs"]
        sm.vertex_count = geom["count"]

    bad = [i for i in sm.indices if i >= len(sm.vertices)]
    if bad:
        raise OgreMeshError(f"submesh '{material}': indice {bad[0]} fuera de "
                            f"{len(sm.vertices)} vertices")
    mesh.submeshes.append(sm)
    return q


def _parse_name_table(buf: bytes, pos: int, end: int, mesh: MeshData) -> None:
    cid, cend, _ = _read_chunk(buf, pos, end, "tabla de nombres")
    if cid != M_SUBMESH_NAME_TABLE:
        return
    q = pos + 6
    while q < cend:
        eid, eend, dstart = _read_chunk(buf, q, cend, "nombre de submesh")
        if eid != M_SUBMESH_NAME_TABLE_ELEMENT:
            break
        index = _u16(buf, dstart)
        name, _ = _read_string(buf, dstart + 2, 256, "nombre de submesh")
        if index < len(mesh.submeshes):
            mesh.submeshes[index].name = name
        q = eend


def parse_mesh(source) -> MeshData:
    """Parsea un `.mesh` (ruta o bytes) y devuelve las medidas."""
    if isinstance(source, (str, Path)):
        path = Path(source)
        buf = path.read_bytes()
        name = path.name
    else:
        buf = bytes(source)
        name = "<memoria>"
    mesh = MeshData(name)

    # cabecera: id 0x1000 + "[MeshSerializer_vX.Y]\n"
    _need(buf, 0, 4, "cabecera")
    if _u16(buf, 0) != M_HEADER:
        raise OgreMeshError(f"no es una malla OGRE (id 0x{_u16(buf, 0):04x})")
    version, pos = _read_string(buf, 2, 64, "version")
    if not version.startswith("[MeshSerializer_v"):
        raise OgreMeshError(f"cabecera desconocida: {version!r}")
    mesh.version = version[len("[MeshSerializer_v"):-1]
    try:
        major, minor = (float(x) for x in mesh.version.split(".")[:2])
    except ValueError:
        raise OgreMeshError(f"version no numerica: {mesh.version!r}")

    cid, cend, dstart = _read_chunk(buf, pos, len(buf), "chunk MESH")
    if cid != M_MESH:
        raise OgreMeshError(f"se esperaba 0x3000 y hay 0x{cid:04x}")
    mesh.skeletally_animated = bool(buf[dstart])
    q = dstart + 1

    shared_geom: dict | None = None
    # Recorrido ESTRUCTURAL: la longitud declarada del chunk 0x3000 tambien
    # viene corta en los ficheros v1.8, asi que manda el final del fichero y lo
    # que diga cada chunk. `cend` solo se usa para avisar.
    while q + 6 <= len(buf):
        scid, send, sdstart = _read_chunk(buf, q, len(buf), "malla")
        if scid == M_SUBMESH:
            q = _parse_submesh(buf, q, len(buf), mesh, shared_geom)
            continue
        elif scid == M_MESH_SKELETON_LINK:
            # puede ser el nombre del .skeleton (string) o, en otras versiones,
            # el envoltorio de submeshes
            if _u16(buf, sdstart) == M_SUBMESH:
                r = sdstart
                while r < send:
                    cid2, end2, _ = _read_chunk(buf, r, send, "submeshes")
                    if cid2 == M_SUBMESH:
                        r = _parse_submesh(buf, r, send, mesh, shared_geom)
                    else:
                        r = end2
            else:
                try:
                    skeleton, _ = _read_string(buf, sdstart, 256, "skeleton")
                    mesh.skeleton = skeleton
                except OgreMeshError:
                    mesh.warnings.append("chunk 0x6000 ilegible")
        elif scid == M_MESH_GEOMETRY and shared_geom is None:
            shared_geom = _parse_geometry(buf, q, len(buf), mesh.warnings)
        elif scid == M_MESH_BOUNDS:
            if sdstart + 28 <= send:
                vals = struct.unpack_from("<7f", buf, sdstart)
                mesh.bounds = (vals[0:3], vals[3:6], vals[6])
            else:
                mesh.warnings.append("chunk de bounds corto")
        elif scid == M_SUBMESH_NAME_TABLE:
            _parse_name_table(buf, q, len(buf), mesh)
        q = send
        if scid in (M_MESH_BOUNDS, M_SUBMESH_NAME_TABLE) and q >= len(buf):
            break

    if cend != q and not mesh.warnings:
        mesh.warnings.append(
            f"longitud declarada del chunk MESH {cend} != real {q} "
            f"(los v1.8 la escriben corta)")
    if not mesh.submeshes:
        mesh.warnings.append("la malla no tiene submeshes")
    if minor > 200:
        mesh.warnings.append(f"version {mesh.version} no probada")
    return mesh


# --------------------------------------------------------------------------- #
# exportacion
# --------------------------------------------------------------------------- #
def write_obj(mesh: MeshData, path: Path, scale: float = 1.0) -> int:
    """Escribe un OBJ (una `o`/`g` por submesh) y devuelve las lineas escritas."""
    lines: list[str] = [
        f"# {mesh.name} - volcado de referencia de Kenshi (MeshSerializer "
        f"v{mesh.version})",
        f"# SOLO para observar y medir: no es contenido del juego.",
        f"# escala aplicada: {scale} (1 u de Kenshi = 0.1 m)",
    ]
    vbase = 1
    for sm in mesh.submeshes:
        lines.append(f"o {mesh.name}_{sm.name or 'submesh'}")
        lines.append(f"g {mesh.name}_{sm.name or 'submesh'}")
        lines.append(f"usemtl {sm.material or 'default'}")
        for v in sm.vertices:
            lines.append("v %.6f %.6f %.6f" % (v[0] * scale, v[1] * scale,
                                               v[2] * scale))
        for n in sm.normals:
            lines.append("vn %.6f %.6f %.6f" % n)
        for uv in sm.uvs:
            lines.append("vt %.6f %.6f" % uv)
        have_n = any(n != (0.0, 0.0, 0.0) for n in sm.normals)
        have_t = any(uv != (0.0, 0.0) for uv in sm.uvs)
        for a, b, c in sm.triangles():
            fa, fb, fc = a + vbase, b + vbase, c + vbase
            if have_n and have_t:
                lines.append(f"f {fa}/{fa}/{fa} {fb}/{fb}/{fb} {fc}/{fc}/{fc}")
            elif have_n:
                lines.append(f"f {fa}//{fa} {fb}//{fb} {fc}//{fc}")
            else:
                lines.append(f"f {fa} {fb} {fc}")
        vbase += len(sm.vertices)
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return len(lines)


def _safe_stem(name: str) -> str:
    stem = Path(name).stem or "mesh"
    safe = "".join(c if (c.isalnum() or c in "._-") else "_" for c in stem)
    return safe or "mesh"


def export_mesh(mesh: MeshData, out_dir: Path, scale: float = 0.1,
                write_obj_file: bool = True) -> dict:
    out_dir.mkdir(parents=True, exist_ok=True)
    stem = _safe_stem(mesh.name)
    stats = mesh.stats()
    if write_obj_file:
        obj_path = out_dir / f"{stem}.obj"
        write_obj(mesh, obj_path, scale)
        stats["obj"] = obj_path.name
    (out_dir / f"{stem}.json").write_text(
        json.dumps(stats, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return stats


# --------------------------------------------------------------------------- #
# CLI
# --------------------------------------------------------------------------- #
def _collect(src: Path, limit: int) -> list[Path]:
    if src.is_file():
        return [src]
    if not src.is_dir():
        raise SystemExit(f"no existe: {src}")
    files = sorted(src.rglob("*.mesh"))
    return files[:limit] if limit else files


def main(argv: list[str]) -> int:
    args = list(argv[1:])
    out = DEFAULT_OUT
    limit = 0
    scale = 0.1
    write_obj_file = True
    src: str | None = None
    i = 0
    while i < len(args):
        a = args[i]
        if a == "--out":
            i += 1
            out = Path(args[i])
        elif a == "--limit":
            i += 1
            limit = int(args[i])
        elif a == "--scale":
            i += 1
            scale = float(args[i])
        elif a == "--no-obj":
            write_obj_file = False
        elif a in ("-h", "--help"):
            print(__doc__)
            return 0
        elif a.startswith("-"):
            raise SystemExit(f"opcion desconocida: {a}")
        else:
            src = a
        i += 1
    if src is None:
        print(__doc__)
        return 2

    files = _collect(Path(src), limit)
    ok = 0
    for f in files:
        try:
            mesh = parse_mesh(f)
        except (OgreMeshError, struct.error) as exc:
            print(f"[!] {f.name}: {exc}")
            continue
        stats = export_mesh(mesh, out, scale, write_obj_file)
        lo = stats["aabb"]["min"]
        hi = stats["aabb"]["max"]
        size_m = stats["aabb"]["size_m"]
        print(f"{f.name:32s} v{stats['version']:6s} "
              f"v={stats['vertices']:5d} t={stats['triangles']:5d} "
              f"aabb=({lo[0]:.2f},{lo[1]:.2f},{lo[2]:.2f}).."
              f"({hi[0]:.2f},{hi[1]:.2f},{hi[2]:.2f}) "
              f"tam_m=({size_m[0]:.2f},{size_m[1]:.2f},{size_m[2]:.2f}) "
              f"mat={','.join(stats['materials']) or '-'}")
        ok += 1
    print(f"mallas: {len(files)}   volcadas: {ok}   salida: {out}")
    return 0 if ok == len(files) and files else 1


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
