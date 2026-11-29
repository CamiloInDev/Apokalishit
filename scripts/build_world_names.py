"""Genera `game/data/world_names.json`: un toponimo colombiano por pueblo.

Lee `game/data/towns.json` (348 pueblos) y `game/data/town_regions.json`
(regiones del carril BC; 73 pueblos quedan `ausente`) y reparte los nombres
curados de `scripts/world_names_pools.py`. La region sale de `town_regions.json`
y, si el pueblo esta `ausente`, de su faccion (`scripts/world_names_rules.py`);
esos se marcan `derived_region`.

Regla de la casa: el `id` medido es la llave, el nombre medido nunca se pinta.

    python scripts/build_world_names.py
    python scripts/build_world_names.py --check   # no escribe, avisa deltas
"""

import argparse
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import world_names_pools as POOLS
import world_names_rules as RULES

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TOWNS = os.path.join(ROOT, 'game', 'data', 'towns.json')
REGIONS = os.path.join(ROOT, 'game', 'data', 'town_regions.json')
OUT = os.path.join(ROOT, 'game', 'data', 'world_names.json')

POOLS_BY_REGION = {
    'caribe': POOLS.CARIBE,
    'andina': POOLS.ANDINA,
    'magdalena': POOLS.MAGDALENA,
    'pacifico': POOLS.PACIFICO,
    'llanos': POOLS.LLANOS,
    'amazonia': POOLS.AMAZONIA,
}

SIZE_CLASS = (
    (15, 'caserío'),
    (30, 'pueblo chico'),
    (60, 'pueblo'),
    (120, 'villa'),
    (250, 'villa grande'),
    (10 ** 9, 'ciudad'),
)

TAIL = {
    'procesion_del_clavo': 'con santuario de Los Velados',
    'cortocircuito': 'con taller de Los Tóxicos',
    'arco_quemado': 'con tribuna de La Banda del Sur',
    'los_faros': 'con posta de luz de Los Faros',
    'los_salineros': 'en la ruta de Los Salineros',
    'consejo_de_aguas': 'con junta de El Consejo de Aguas',
    'los_terrazos': 'con terrazas de Los Terrazos',
    'la_contaduria': 'con aduana de La Contaduría',
    'los_fundidores': 'con horno de Los Fundidores',
    'consejos_de_marea': 'con estero de Los Consejos de Marea',
    'casa_de_la_niebla': 'con botica de La Casa de la Niebla',
    'guardia_del_llano': 'con hato de La Guardia del Llano',
    'sin_faccion': 'tierra de nadie: no hay facción que cobre el paso',
}


def size_word(population):
    top = (population or {}).get('max') or 0
    for limit, word in SIZE_CLASS:
        if top < limit:
            return word
    return 'ciudad'


def town_order(town):
    """Orden estable: primero los pueblos grandes, luego el id."""
    top = (town.get('population') or {}).get('max') or 0
    return (-top, town['id'])


def override_root(town_id):
    if '_override' not in town_id:
        return None
    return town_id.split('_override')[0]


def assign(towns):
    """Reparte nombres por region: primero la faccion, luego el tamano."""
    by_region = {}
    for town in sorted(towns, key=town_order):
        region = town['_region']
        by_region.setdefault(region, []).append(town)

    out = {}
    left = []
    for region in RULES.REGION_IDS:
        pool = list(POOLS_BY_REGION[region])
        used = set()
        for town in by_region.get(region, []):
            theme = town['_theme']
            pick = None
            for i, (name, gloss, hint) in enumerate(pool):
                if i not in used and hint == theme:
                    pick = i
                    break
            if pick is None:
                for i, (name, gloss, hint) in enumerate(pool):
                    if i not in used and hint is None:
                        pick = i
                        break
            if pick is None:
                raise SystemExit('sin nombres libres en %s para %s' % (region, town['id']))
            used.add(pick)
            out[town['id']] = pool[pick]
        left.append((region, [entry for i, entry in enumerate(pool) if i not in used]))
    return out, left


def note_for(town, name, gloss, region, derived):
    size = size_word(town.get('population'))
    parts = ['«%s» — %s; %s de %s, %s.' % (
        name, gloss, size, RULES.REGION_NAMES[region], TAIL[town['_theme']])]
    if derived:
        parts.append('Región derivada de la facción: el pueblo no tiene posición en ningún mundo.')
    root = override_root(town['id'])
    if root:
        parts.append('Variante de mundo (override): el mismo paraje con otro estado.')
    if town.get('removed'):
        parts.append('Pueblo retirado en el dato medido; el nombre queda reservado.')
    return ' '.join(parts)


def build():
    towns = json.load(open(TOWNS, encoding='utf-8'))['towns']
    regions = {t['town_id']: t.get('region')
               for t in json.load(open(REGIONS, encoding='utf-8'))['towns']}

    prepared = []
    for town in towns:
        region, derived = RULES.region_for_town(town, regions.get(town['id']))
        theme = RULES.theme_region(town.get('faction'))[0]
        prepared.append(dict(town, _region=region, _derived=derived, _theme=theme))

    picked, spare = assign(prepared)

    names = []
    for town in prepared:
        name, gloss, hint = picked[town['id']]
        region = town['_region']
        names.append({
            'source_id': town['id'],
            'name': name,
            'region': region,
            'derived_region': town['_derived'],
            'theme_faction': town['_theme'],
            'size': size_word(town.get('population')),
            'note': note_for(town, name, gloss, region, town['_derived']),
        })
    names.sort(key=lambda n: n['source_id'])

    reserve = []
    for region, entries in spare:
        for name, gloss, hint in entries:
            if hint is None:
                continue  # sobrante generico del pool: no se publica
            reserve.append({
                'name': name,
                'region': region,
                'theme_faction': hint,
                'note': '«%s» — %s; en reserva para un asentamiento de %s.' % (
                    name, gloss, RULES.REGION_NAMES[region]),
            })
    reserve.sort(key=lambda r: (r['region'], r['name']))

    counts = {r: sum(1 for n in names if n['region'] == r) for r in RULES.REGION_IDS}
    data = {
        'meta': {
            'version': 1,
            'id': 'colombia_post_pausa_names',
            'generated_by': 'scripts/build_world_names.py (carril BB, M3)',
            'source': ('game/data/towns.json + game/data/town_regions.json (carril BC) '
                       '+ game/data/world_positions.json'),
            'pool': 'scripts/world_names_pools.py',
            'rules': 'scripts/world_names_rules.py',
            'keys': 'source_id = id medido de towns.json; el nombre medido no se pinta',
            'regions': [{'id': r, 'name': RULES.REGION_NAMES[r]} for r in RULES.REGION_IDS],
            'counts': dict(counts, names=len(names),
                           derived_region=sum(1 for n in names if n['derived_region']),
                           region_from_position=sum(1 for n in names if not n['derived_region']),
                           reserve=len(reserve)),
            'notes': [
                'Los nombres son ficción propia: accidente geográfico + uso, sin marcas, equipos, religiones ni topónimos reales.',
                'La región de un pueblo con posición sale de town_regions.json (carril BC, docs/m3-regiones.md).',
                'Un pueblo `ausente` allí (73) deriva la región de su facción y se marca derived_region.',
                'Cambiar un nombre es editar scripts/world_names_pools.py y regenerar; las regiones se cambian en town_regions.json.',
                'Los topónimos de `reserve` no tienen pueblo medido: esperan asentamientos nuevos (postas de Los Faros, hornos de Los Fundidores).',
            ],
        },
        'names': names,
        'reserve': reserve,
    }
    return data


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--check', action='store_true',
                    help='no escribe: dice si el JSON en disco coincide')
    args = ap.parse_args()

    data = build()
    text = json.dumps(data, ensure_ascii=False, indent=1) + '\n'

    if args.check:
        old = open(OUT, encoding='utf-8').read() if os.path.exists(OUT) else ''
        if old == text:
            print('world_names.json al dia (%d nombres)' % len(data['names']))
            return 0
        print('world_names.json desactualizado: corre sin --check')
        return 1

    with open(OUT, 'w', encoding='utf-8', newline='\n') as fh:
        fh.write(text)
    counts = data['meta']['counts']
    print('escrito %s' % os.path.relpath(OUT, ROOT))
    print('nombres: %d  regiones: %s' % (counts['names'], {r: counts[r] for r in RULES.REGION_IDS}))
    print('derived_region: %d  con posicion: %d'
          % (counts['derived_region'], counts['region_from_position']))
    return 0


if __name__ == '__main__':
    sys.exit(main())
