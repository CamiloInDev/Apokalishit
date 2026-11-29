"""Reglas de region para los toponimos propios (`game/data/world_names.json`).

Modulo stdlib, sin dependencias del juego. Lo usan el generador
(`scripts/build_world_names.py`) y el validador (`scripts/validate_world_names.py`).

Dos reglas, en este orden:

1. Si el pueblo tiene region en `game/data/town_regions.json` (carril BC: cajas
   medidas sobre el plano de +-150.000 u), esa es la region. Es la misma
   particion que usan las zonas y el mapa: no se duplica geometria aqui.
2. Si `town_regions.json` lo deja `ausente` (73 pueblos sin posicion en ningun
   mundo), la region se deriva de la **faccion medida** -> faccion de tema ->
   region de casa (`FACTION_THEME` + `THEME_REGION` + `BAND_REGION`). Esos
   pueblos se marcan `derived_region: true`.

La `derived_region` del JSON habla solo de la region: un pueblo con posicion
heredada por `override_town` (103 en `town_regions.json`) sigue teniendo region
de coordenada, no de faccion.
"""

REGION_IDS = ('caribe', 'andina', 'magdalena', 'pacifico', 'llanos', 'amazonia')

REGION_NAMES = {
    'caribe': 'Costa de la Sal',
    'andina': 'Los Altos',
    'magdalena': 'El Río Grande',
    'pacifico': 'La Marisma',
    'llanos': 'La Sabana',
    'amazonia': 'El Bajo Monte',
}

ABSENT = 'ausente'

# Faccion medida (factions.json) -> faccion de tema (world_theme.json).
# Se apoya en docs/m3-colombia.md 4.8; las bandas y la fauna quedan sin faccion.
FACTION_THEME = {
    'united_cities': 'la_contaduria',
    'slave_traders': 'la_contaduria',
    'bounty_hunters': 'la_contaduria',
    'manhunters': 'la_contaduria',
    'thrall_masters': 'la_contaduria',
    'patriotic_militia': 'la_contaduria',
    'cannibal_hunters': 'la_contaduria',
    'the_holy_nation': 'procesion_del_clavo',
    'kral_s_chosen': 'procesion_del_clavo',
    'holy_nation_outlaws': 'procesion_del_clavo',
    'preacher_cult': 'procesion_del_clavo',
    'empire_peasants': 'los_terrazos',
    'rebel_farmers': 'los_terrazos',
    'flotsam_ninjas': 'cortocircuito',
    'scavengers': 'los_fundidores',
    'swamp_ninjas': 'cortocircuito',
    'dead_cat': 'arco_quemado',
    'mongrel': 'arco_quemado',
    'adventurers_guild': 'los_salineros',
    'traders_guild': 'los_salineros',
    'free_traders': 'los_salineros',
    'nomads': 'los_salineros',
    'mercenary_guild': 'los_salineros',
    'shek_kingdom': 'guardia_del_llano',
    'anti_slavers': 'consejo_de_aguas',
    'rebel_swordsmen': 'consejo_de_aguas',
    'swampers': 'consejos_de_marea',
    'fisher': 'consejos_de_marea',
    'southern_hive': 'casa_de_la_niebla',
    'western_hive': 'casa_de_la_niebla',
}

# Facciones de tema (world_theme.json). La ultima clave no es una faccion del
# tema: agrupa ruina, banda, fauna y tierra de nadie.
THEME_FACTIONS = (
    'procesion_del_clavo', 'cortocircuito', 'arco_quemado', 'los_faros',
    'los_salineros', 'consejo_de_aguas', 'los_terrazos', 'la_contaduria',
    'los_fundidores', 'consejos_de_marea', 'casa_de_la_niebla',
    'guardia_del_llano', 'sin_faccion',
)

# Region de casa de cada faccion de tema (pueblos sin posicion).
THEME_REGION = {
    'procesion_del_clavo': 'andina',
    'cortocircuito': 'andina',
    'arco_quemado': 'caribe',
    'los_faros': 'andina',
    'los_salineros': 'caribe',
    'consejo_de_aguas': 'magdalena',
    'los_terrazos': 'andina',
    'la_contaduria': 'andina',
    'los_fundidores': 'magdalena',
    'consejos_de_marea': 'pacifico',
    'casa_de_la_niebla': 'amazonia',
    'guardia_del_llano': 'llanos',
    'sin_faccion': 'llanos',
}

# Facciones medidas sin equivalente en el tema: banda, fauna, ruina o nadie.
MEASURED_WITHOUT_THEME = (
    'None', 'second_empire', 'second_empire_exile', 'ancient_ruins',
    'skeletons', 'skeleton_legion', 'skeleton_bandits', 'old_machines',
    'cannibals', 'fogmen', 'reavers', 'berserkers', 'dust_bandits',
    'band_of_bones', 'skin_bandits', 'black_dog', 'blood_bandits',
    'red_sabres', 'sand_ninjas', 'blackshifters', 'grayflayers', 'stone_rats',
    'gutters', 'hounds', 'black_dragon_ninjas', 'white_eyebrow_clan',
    'yabuta_outlaws', 'the_gorrillo_bandits', 'fishmen', 'crab_raiders',
    'crabs', 'swamp_creatures', 'wildlife', 'spiders', 'raptors', 'gorillos',
    'skimmers', 'no_faction', 'nameless', 'vagrants', 'floodland_ruins',
)

# Region de respaldo para los pueblos sin posicion y sin faccion de tema:
# se leen como banda, ruina o tierra de nadie segun el contexto medido.
BAND_REGION = {
    'cannibals': 'amazonia',
    'fogmen': 'amazonia',
    'southern_hive': 'amazonia',
    'western_hive': 'amazonia',
    'the_gorrillo_bandits': 'amazonia',
    'wildlife': 'amazonia',
    'spiders': 'amazonia',
    'raptors': 'amazonia',
    'gorillos': 'amazonia',
    'skimmers': 'amazonia',
    'swamp_creatures': 'pacifico',
    'yabuta_outlaws': 'pacifico',
    'reavers': 'llanos',
    'berserkers': 'llanos',
    'dust_bandits': 'llanos',
    'band_of_bones': 'llanos',
    'skin_bandits': 'llanos',
    'black_dog': 'llanos',
    'blood_bandits': 'llanos',
    'red_sabres': 'llanos',
    'blackshifters': 'llanos',
    'grayflayers': 'llanos',
    'stone_rats': 'llanos',
    'no_faction': 'llanos',
    'fishmen': 'caribe',
    'crab_raiders': 'caribe',
    'crabs': 'caribe',
    'sand_ninjas': 'caribe',
    'gutters': 'caribe',
    'hounds': 'caribe',
    'nameless': 'caribe',
    'vagrants': 'caribe',
    'black_dragon_ninjas': 'magdalena',
    'white_eyebrow_clan': 'magdalena',
    'floodland_ruins': 'magdalena',
    'skeletons': 'andina',
    'skeleton_legion': 'andina',
    'skeleton_bandits': 'andina',
    'old_machines': 'andina',
    'second_empire': 'andina',
    'second_empire_exile': 'andina',
    'ancient_ruins': 'andina',
}


def theme_region(measured_faction):
    """(faccion de tema, region de casa) de una faccion medida."""
    theme = FACTION_THEME.get(measured_faction)
    if theme:
        return theme, THEME_REGION[theme]
    return 'sin_faccion', BAND_REGION.get(measured_faction, THEME_REGION['sin_faccion'])


def region_for_town(town, measured_region):
    """(region, derived_region) de un pueblo de towns.json.

    `measured_region` es la fila de `town_regions.json` ('ausente' si no hay).
    """
    if measured_region and measured_region != ABSENT:
        return measured_region, False
    return theme_region(town.get('faction'))[1], True
