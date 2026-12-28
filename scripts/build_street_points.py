"""Builds assets/geo/istanbul_street_points/<ilçe>.json: where each street of the
official list lies on the map, although the map often spells it differently
("ETHEMEFENDİ" / "Ethem Efendi"). Run by hand to renew the data:

  python scripts/build_street_points.py WAYS.json BORDERS.json

Both come from OpenStreetMap (ODbL). BORDERS.json: see build_main_roads.py.
WAYS.json, Overpass query:
  [out:json];area["ISO3166-2"="TR-34"]->.a;(way["highway"]["name"](area.a);
  way["place"="square"]["name"](area.a););out tags geom qt;

Format: {neighbourhood: {"at": [lat, lon], "streets": {name: [lat, lon]}}}, in
1/100000 degree; streets count from the neighbourhood's "at".
"""
import collections
import json
import multiprocessing
import os
import re
import sys

import numpy as np

from build_main_roads import KX, KY, fold, inside, near_or_inside, rings, to_metres, upper

OUT = 'assets/geo/istanbul_street_points'
STEP = 25.0  # metres between two points of a street
SAME_PLACE = 700.0  # metres; further apart are two streets with one name
FOLD = str.maketrans('ÇĞİIÖŞÜÂÎÛ', 'CGIIOSUAIU')
# As GeoUtils._streetTypeAliases in the app.
TYPES = {
    'CADDESI': 'CADDE', 'CADDE': 'CADDE', 'CAD': 'CADDE', 'CD': 'CADDE',
    'SOKAGI': 'SOKAK', 'SOKAK': 'SOKAK', 'SK': 'SOKAK', 'SOK': 'SOKAK',
    'BULVARI': 'BULVAR', 'BULVAR': 'BULVAR', 'BLV': 'BULVAR', 'BUL': 'BULVAR',
    'MEYDANI': 'MEYDAN', 'MEYDAN': 'MEYDAN', 'MEY': 'MEYDAN',
    'CIKMAZI': 'CIKMAZ', 'CIKMAZ': 'CIKMAZ', 'CKM': 'CIKMAZ', 'CIKM': 'CIKMAZ',
    'YOL': 'YOL', 'YOLU': 'YOL', 'GEC': 'GECIT', 'GECIT': 'GECIT', 'GECIDI': 'GECIT',
    'YOKUSU': 'YOKUS', 'YOKUS': 'YOKUS', 'YKS': 'YOKUS',
}
SHORT = json.load(open('assets/geo/address_names.json', encoding='utf-8'))['abbreviations']


def canonical(name):
    """(name without spaces, type); "16/1" and "161" stay two streets."""
    tokens = re.findall(r'[A-Z0-9]+', upper(name).translate(FOLD))
    at = max((i for i, t in enumerate(tokens) if t in TYPES), default=0)
    core = ' '.join(TYPES.get(t, SHORT.get(t, t)) for i, t in enumerate(tokens) if not at or i != at)
    return re.sub(r'(\d) (?=\d)', r'\1/', core).replace(' ', ''), TYPES[tokens[at]] if at else None


def one_letter_apart(a, b):
    if a == b or abs(len(a) - len(b)) > 1:
        return False
    if len(a) > len(b):
        a, b = b, a
    i = next((i for i, (x, y) in enumerate(zip(a, b)) if x != y), len(a))
    return a[i:] == b[i + 1:] or a[i + 1:] == b[i + 1:]


def middle(points):
    """The point of the street next to its middle, so the pin is on the road."""
    return points[np.hypot(*(points - points.mean(0)).T).argmin()]


def load(ways_json, borders_json):
    """Everything the districts share; each process reads it once."""
    global points, owner, number_of, names, districts, small
    number_of, points, owner = {}, [], []
    for way in json.load(open(ways_json, encoding='utf-8'))['elements']:
        line = np.array([(p['lon'], p['lat']) for p in way['geometry'] if p], float)
        c = to_metres(line[:, 0], line[:, 1])
        along = np.concatenate([[0], np.hypot(*np.diff(c, axis=0).T).cumsum()])
        at = np.linspace(0, along[-1], max(2, int(along[-1] // STEP) + 1))
        points.append(np.stack([np.interp(at, along, c[:, i]) for i in (0, 1)], -1))
        owner.append(np.full(len(at), number_of.setdefault(canonical(way['tags']['name']), len(number_of))))
    points, owner = np.concatenate(points), np.concatenate(owner)
    names = list(number_of)
    areas = [(r['tags']['admin_level'], r['tags']['name'], rings(r))
             for r in json.load(open(borders_json, encoding='utf-8'))['elements']]
    districts = {fold(n): b for level, n, b in areas if level == '6' and b}
    small = [(re.sub(r'(?i)\s+(mahall?esi|mahalle|köyü)$', '', n), b) for level, n, b in areas if level == '8' and b]


def within(borders, test):
    big = np.concatenate(borders)
    low, high = big.min(0) - 30, big.max(0) + 30
    index = np.flatnonzero(np.all((points > low) & (points < high), axis=1))
    return index[test(points[index], borders)]


def lies_in(borders, district):
    """Most of the area is in the district; neighbours only share an edge."""
    ring = max(borders, key=len)
    low, high = ring.min(0), ring.max(0)
    grid = np.stack(np.meshgrid(*[np.linspace(low[i], high[i], 12)[1:-1] for i in (0, 1)]), -1).reshape(-1, 2)
    grid = grid[inside(grid, borders)]
    return len(grid) > 0 and inside(grid, district).mean() > 0.5


def build(district):
    total = collections.Counter()
    borders = districts[fold(district)]
    slug = re.sub(r'[^a-z0-9]', '', fold(district).lower())
    streets = json.load(open(f'assets/geo/istanbul_streets/{slug}.json', encoding='utf-8'))
    found, missing = {}, collections.defaultdict(list)
    for neighborhood, listed in streets.items():
        shape = next((b for n, b in small if fold(n) == fold(neighborhood) and lies_in(b, borders)), None)
        here = {}
        if shape:
            index = within(shape, near_or_inside)
            for number in np.unique(owner[index]):
                here[names[number]] = points[index[owner[index] == number]]
            center = middle(points[index]) if len(index) else shape[0].mean(0)
            found[neighborhood] = (center, {})
        wanted = {s: canonical(s) for s in listed}
        taken = set(wanted.values())
        free = {n: p for n, p in here.items() if n not in taken}
        for street, key in wanted.items():
            total['streets'] += 1
            match = here.get(key)
            if match is None:
                # Nothing else in the neighbourhood may claim that name.
                near = [n for n in free if n[0] == key[0]] or [
                    n for n in free
                    if n[1] == key[1] and len(key[0]) > 6
                    and not re.search(r'\d', key[0] + n[0]) and one_letter_apart(n[0], key[0])
                ]
                match = free[near[0]] if len(near) == 1 else None
                total['other spelling'] += match is not None
            if match is None:
                missing[key].append((neighborhood, street))
            else:
                found[neighborhood][1][street] = middle(match)
                total['found'] += 1

    # A street just outside the drawn border of its neighbourhood.
    placed = {canonical(s) for _, there in found.values() for s in there}
    in_district = None
    for key, places in missing.items():
        if key in placed or key not in number_of or len(places) > 1 or places[0][0] not in found:
            continue
        if in_district is None:
            in_district = within(borders, inside)
        there = points[in_district[owner[in_district] == number_of[key]]]
        if len(there) and np.hypot(*(there.max(0) - there.min(0))) < SAME_PLACE:
            found[places[0][0]][1][places[0][1]] = middle(there)
            total['found'] += 1
            total['outside the border'] += 1

    def units(point):
        return np.round(np.array([point[1] / KY, point[0] / KX]) * 1e5).astype(int)

    data = {}
    for neighborhood, (center, there) in sorted(found.items(), key=lambda e: fold(e[0])):
        at = units(center)
        data[neighborhood] = {
            'at': at.tolist(),
            'streets': {s: (units(p) - at).tolist() for s, p in sorted(there.items(), key=lambda e: fold(e[0]))},
        }
    total['neighbourhoods'] += len(data)
    with open(f'{OUT}/{slug}.json', 'w', encoding='utf-8', newline='\n') as f:
        json.dump(data, f, ensure_ascii=False, separators=(',', ':'))
        f.write('\n')
    return total


def main(ways_json, borders_json):
    official = json.load(open('assets/geo/istanbul_neighborhoods.json', encoding='utf-8'))['districts']
    os.makedirs(OUT, exist_ok=True)
    with multiprocessing.Pool(min(6, os.cpu_count()), load, (ways_json, borders_json)) as pool:
        print(dict(sum(pool.imap_unordered(build, official, chunksize=1), collections.Counter())))


if __name__ == '__main__':
    main(*sys.argv[1:3])
