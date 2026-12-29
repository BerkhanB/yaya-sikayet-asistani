"""Builds assets/geo/istanbul_main_roads.json: which ana arter runs through which
neighbourhood of İstanbul. Run by hand when İBB publishes a new list, and after
build_street_points.py:

  python scripts/build_main_roads.py ROADS.csv BORDERS.json

ROADS.csv     "UKOME Yol Parçası Bazında Ana Arterler", data.ibb.gov.tr
              (İBB Açık Veri Lisansı, CC BY 4.0)
BORDERS.json  districts and neighbourhoods of İstanbul from OpenStreetMap (ODbL),
              Overpass query:
  [out:json];area["ISO3166-2"="TR-34"]->.a;(relation["boundary"="administrative"]
  ["admin_level"~"^(6|8)$"](area.a););out geom;
"""
import collections
import csv
import json
import math
import re
import sys

import numpy as np

STEP = 15.0  # metres between two checked points of a road
NEAR = 20.0  # a road on a border belongs to both sides
MIN_LENGTH = 90.0  # metres in a neighbourhood; less is only a road's end
LAT0 = 41.05
KX = 111320.0 * math.cos(math.radians(LAT0))
KY = 110950.0

TYPES = {
    'CAD': 'CADDESİ', 'CADDE': 'CADDESİ', 'CADDESİ': 'CADDESİ', 'CD': 'CADDESİ',
    'BUL': 'BULVARI', 'BULV': 'BULVARI', 'BULVAR': 'BULVARI', 'BULVARI': 'BULVARI', 'BLV': 'BULVARI',
    'SK': 'SOKAK', 'SOK': 'SOKAK', 'SOKAK': 'SOKAK', 'SOKAĞI': 'SOKAK',
    'YOLU': 'YOLU', 'MEYDANI': 'MEYDANI',
}
NO_HAT = str.maketrans('ÂÎÛ', 'AİU')
FOLD = str.maketrans('ÇĞİIÖŞÜÂÎÛ', 'CGIIOSUAIU')


def upper(s):
    """As official lists write it, so without the hat of "Kâğıthane"."""
    return s.replace('i', 'İ').replace('ı', 'I').upper().translate(NO_HAT)


def fold(s):
    return re.sub(r'[^A-Z0-9]+', '', upper(s).translate(FOLD))


def road_name(raw):
    """Official spelling, or None for junctions, ramps and motorways."""
    words = upper(raw).replace('.', '. ').split()
    if not words:
        return None
    kind = TYPES.get(words[-1].rstrip('.'))
    if kind is None or len(words) < 2:
        return None
    # Whole words only: Bağlarbaşı Caddesi is a real street.
    if re.search(r'\b(KAVŞA\w*|BAĞL|BAĞLANTI\w*|KÖPRÜ\w*|TÜNEL\w*|YANYOL)\b', upper(raw)):
        return None
    return re.sub(r'\s+', ' ', ' '.join(words[:-1]).replace('. ', '.').strip()) + ' ' + kind


def neighborhood_name(raw):
    """As lists write it: "ERENKÖY", not "Erenköy Mahallesi"."""
    # "Yeni Mahalle" is a name of its own.
    return re.sub(r'\s+(MAHALL?ESİ|MAH|KÖYÜ)\b.*$|(?<!YENİ)\s+MAHALLE$', '', upper(raw.strip()))


def slug_of(district):
    return re.sub(r'[^a-z0-9]', '', fold(district).lower())


def to_metres(lon, lat):
    return np.stack([np.asarray(lon) * KX, np.asarray(lat) * KY], axis=-1)


def rings(relation):
    """Border lines joined into closed rings."""
    parts = [[(p['lon'], p['lat']) for p in m['geometry']]
             for m in relation['members']
             if m['type'] == 'way' and m.get('role') in ('outer', 'inner', '') and m.get('geometry')]
    done = []
    while parts:
        ring = parts.pop()
        while ring[0] != ring[-1]:
            for i, part in enumerate(parts):
                if part[0] == ring[-1] or part[-1] == ring[-1]:
                    part = parts.pop(i)
                    ring += part[1:] if part[0] == ring[-1] else part[-2::-1]
                    break
            else:
                break
        if ring[0] == ring[-1] and len(ring) > 3:
            a = np.array(ring)
            done.append(to_metres(a[:, 0], a[:, 1]))
    return done


def inside(points, borders):
    hit = np.zeros(len(points), bool)
    for ring in borders:
        x1, y1 = ring[:-1].T
        x2, y2 = ring[1:].T
        for start in range(0, len(points), 4000):
            x, y = points[start:start + 4000].T
            crosses = (y1[None] > y[:, None]) != (y2[None] > y[:, None])
            with np.errstate(divide='ignore', invalid='ignore'):
                at = (x2 - x1)[None] * (y[:, None] - y1[None]) / (y2 - y1)[None] + x1[None]
            hit[start:start + 4000] ^= (crosses & (x[:, None] < at)).sum(1) % 2 == 1
    return hit


def near_or_inside(points, borders):
    hit = np.zeros(len(points), bool)
    for dx, dy in ((0, 0), (NEAR, 0), (-NEAR, 0), (0, NEAR), (0, -NEAR)):
        hit |= inside(points + (dx, dy), borders)
    return hit


def main(roads_csv, borders_json):
    csv.field_size_limit(10**9)
    points, owner, names, seen = [], [], [], {}
    with open(roads_csv, encoding='utf-8-sig', newline='') as f:
        for row in csv.DictReader(f):
            # Roads of the national road office, or given back to a district.
            state = f"{row['ukome_summary']} {row['ukome_outcome']}"
            if re.search(r'KARAYOLLARI SORUMLU|KARAYOLLARI \(|İLÇE \(|2010 PROTOKOL', upper(state)):
                continue
            name = road_name(row['road_name'])
            if name is None:
                continue
            for line in re.findall(r'\(([^()]+)\)', row['shape']):
                c = to_metres(*np.array([p.split()[:2] for p in line.split(',')], float).T)
                lengths = np.hypot(*np.diff(c, axis=0).T)
                total = lengths.sum()
                at = np.arange(STEP / 2, total, STEP)
                if not len(at):
                    continue
                along = np.concatenate([[0], lengths.cumsum()])
                points.append(np.stack([np.interp(at, along, c[:, i]) for i in (0, 1)], -1))
                number = seen.setdefault(name, len(seen))
                if number == len(names):
                    names.append(name)
                owner.append(np.full(len(at), number))
    points, owner = np.concatenate(points), np.concatenate(owner)

    relations = json.load(open(borders_json, encoding='utf-8'))['elements']
    areas = [(r['tags']['admin_level'], r['tags']['name'], rings(r)) for r in relations]
    districts = [(n, b) for level, n, b in areas if level == '6' and b]
    official = json.load(open('assets/geo/istanbul_neighborhoods.json', encoding='utf-8'))['districts']
    by_key = {fold(d): d for d in official}
    result, unmatched, kept_other = collections.defaultdict(dict), [], 0

    for level, name, borders in areas:
        if level != '8' or not borders:
            continue
        big = max(borders, key=len)
        low, high = big.min(0), big.max(0)
        grid = np.stack(np.meshgrid(*[np.linspace(low[i], high[i], 14)[1:-1] for i in (0, 1)]), -1).reshape(-1, 2)
        grid = grid[inside(grid, borders)]
        if not len(grid):
            grid = big
        votes = [(inside(grid, b).sum(), d) for d, b in districts]
        district = by_key[fold(max(votes)[1])]
        match = [n for n in official[district] if fold(n) == fold(neighborhood_name(name))]
        if not match:
            unmatched.append(f'{district}/{name}')
            continue
        near = np.all((points > low - NEAR) & (points < high + NEAR), axis=1)
        index = np.flatnonzero(near)
        index = index[near_or_inside(points[index], borders)]
        counts = np.bincount(owner[index], minlength=len(names))
        streets = json.load(open(f'assets/geo/istanbul_street_points/{slug_of(district)}.json', encoding='utf-8'))
        listed = {fold(s): s for s in streets[match[0]]['streets']}
        roads = set()
        for number in np.flatnonzero(counts):
            road = names[number]
            total = (owner == number).sum() * STEP
            if counts[number] * STEP < min(MIN_LENGTH, total * 0.5):
                continue
            kept_other += fold(road) not in listed
            roads.add(listed.get(fold(road), road))
        if roads:
            result[district][match[0]] = sorted(roads, key=fold)

    data = {
        'source': 'UKOME ana arter listesi: İBB Açık Veri Portalı (CC BY 4.0). '
                  'Mahalle sınırları: © OpenStreetMap katkıda bulunanlar (ODbL).',
        'districts': {d: dict(sorted(result[d].items(), key=lambda e: fold(e[0]))) for d in sorted(result, key=fold)},
    }
    with open('assets/geo/istanbul_main_roads.json', 'w', encoding='utf-8', newline='\n') as f:
        json.dump(data, f, ensure_ascii=False, separators=(',', ':'))
        f.write('\n')
    entries = sum(len(r) for d in result.values() for r in d.values())
    print(f'{len(names)} roads, {len(result)} districts, {sum(map(len, result.values()))} neighbourhoods, '
          f'{entries} entries, {kept_other} not in the street list')
    print('neighbourhoods without a match:', len(unmatched), unmatched[:20])


if __name__ == '__main__':
    main(*sys.argv[1:3])
