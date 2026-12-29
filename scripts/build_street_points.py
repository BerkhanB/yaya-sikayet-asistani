"""Builds the neighbourhood and street lists of İstanbul from open data only:

  assets/geo/istanbul_neighborhoods.json        OpenStreetMap (ODbL)
  assets/geo/istanbul_street_points/<ilçe>.json OpenStreetMap (ODbL)
  assets/geo/municipal_streets/<ilçe>.json      the municipality's own list (CC BY 4.0)

The two licences stay in separate files; the app joins them while it runs. No
other list may be used here, not even to correct a name. Run by hand:

  python scripts/build_street_points.py WAYS.json BORDERS.json KADIKOY.xls KUCUKCEKMECE.xls

BORDERS.json: see build_main_roads.py, which is run after this script.
WAYS.json, Overpass query:
  [out:json];area["ISO3166-2"="TR-34"]->.a;(way["highway"]["name"](area.a);
  way["place"="square"]["name"](area.a););out tags geom qt;
KADIKOY.xls       acikveri.kadikoy.bel.tr, "kadikoy-yol.xls"
KUCUKCEKMECE.xls  data.kucukcekmece.bel.tr, "yollar_istatistik.xls"; only its
                  street and neighbourhood columns are read

Format of the points: {neighbourhood: {"at": [lat, lon], "streets": {name:
[lat, lon]}}}, in 1/100000 degree; streets count from the neighbourhood's "at".
"""
import collections
import json
import multiprocessing
import os
import re
import sys
import unicodedata

import numpy as np

from build_main_roads import (KX, KY, fold, inside, near_or_inside, neighborhood_name, rings,
                              slug_of, to_metres, upper)

OUT = 'assets/geo/istanbul_street_points'
MUNICIPAL = 'assets/geo/municipal_streets'
STEP = 25.0  # metres between two points of a street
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
SHOWN = {
    'CADDE': 'CADDESİ', 'SOKAK': 'SOKAK', 'BULVAR': 'BULVARI', 'MEYDAN': 'MEYDANI',
    'CIKMAZ': 'ÇIKMAZI', 'YOL': 'YOLU', 'GECIT': 'GEÇİDİ', 'YOKUS': 'YOKUŞU',
}
# Kinds of street without a short form.
OTHER_TYPES = {
    'ARALIGI': 'ARALIĞI', 'ASFALTI': 'ASFALTI', 'MERDIVENI': 'MERDİVENİ', 'MERDIVENLERI': 'MERDİVENLERİ',
    'YANYOL': 'YANYOL', 'YANYOLU': 'YANYOLU',
}
OTHER_LETTERS = str.maketrans({'ḡ': 'ğ', 'ǧ': 'ğ', 'Ǧ': 'Ğ', 'ș': 'ş', 'Ș': 'Ş', '\u0307': None})
# Named on the map, but not an address.
NO_ADDRESS = re.compile(
    r'\b(KAVSA\w*|OTOYOL\w*|KARAYOL\w*|METROBUS|ISIMSIZ|SITE ICI|IC YOL\w*|(UST|ALT) ?GEC\w*|'
    r'(BAGLANTI|GIRIS|CIKIS|YURUYUS|BISIKLET|SERVIS|KACIS)\w* YOL\w*)\b')
NO_STREET = {'proposed', 'construction', 'platform', 'motorway', 'motorway_link', 'bus_stop', 'elevator'}
SHORT = json.load(open('assets/geo/address_names.json', encoding='utf-8'))['abbreviations']


def ascii_words(name):
    return re.findall(r'[A-Z0-9]+', upper(name).translate(FOLD))


def canonical(name):
    """(name without spaces, type); "16/1" and "161" stay two streets."""
    tokens = ascii_words(name)
    at = max((i for i, t in enumerate(tokens) if t in TYPES), default=0)
    core = ' '.join(TYPES.get(t, SHORT.get(t, t)) for i, t in enumerate(tokens) if not at or i != at)
    return re.sub(r'(\d) (?=\d)', r'\1/', core).replace(' ', ''), TYPES[tokens[at]] if at else None


def display(raw):
    """The name as an address writes it, or None when it is not a street."""
    # "Sokaḡı", "Yahșibey": the letters of another keyboard.
    text = upper(unicodedata.normalize('NFC', raw).translate(OTHER_LETTERS))
    words = text.split()
    kind = ascii_words(words[-1]) if words else []
    if len(words) < 2 or len(kind) != 1 or re.search(r"[^A-ZÇĞİÖŞÜÂÎÛ0-9 ./'’()-]", text):
        return None
    if NO_ADDRESS.search(' '.join(ascii_words(text))):
        return None
    if kind[0] in TYPES:
        shown = SHOWN[TYPES[kind[0]]]
        # "7. CADDE", but "MODA CADDESİ".
        if shown == 'CADDESİ' and re.fullmatch(r'[\d./]+', words[-2]):
            shown = 'CADDE'
        return ' '.join(words[:-1]) + ' ' + shown
    return ' '.join([*words[:-1], OTHER_TYPES[kind[0]]]) if kind[0] in OTHER_TYPES else None


def middle(points):
    """The point of the street next to its middle, so the pin is on the road."""
    return points[np.hypot(*(points - points.mean(0)).T).argmin()]


def load(ways_json, borders_json):
    """Everything the districts share; each process reads it once."""
    global points, owner, names, districts, small
    number_of, points, owner = {}, [], []
    for way in json.load(open(ways_json, encoding='utf-8'))['elements']:
        # "A Caddesi;B Caddesi": one road, two names.
        both = [display(n) for n in way['tags']['name'].split(';')]
        if None in both or way['tags'].get('highway') in NO_STREET:
            continue
        line = np.array([(p['lon'], p['lat']) for p in way['geometry'] if p], float)
        c = to_metres(line[:, 0], line[:, 1])
        along = np.concatenate([[0], np.hypot(*np.diff(c, axis=0).T).cumsum()])
        at = np.linspace(0, along[-1], max(2, int(along[-1] // STEP) + 1))
        for name in both:
            points.append(np.stack([np.interp(at, along, c[:, i]) for i in (0, 1)], -1))
            owner.append(np.full(len(at), number_of.setdefault(name, len(number_of))))
    points, owner = np.concatenate(points), np.concatenate(owner)
    names = list(number_of)
    areas = [(r['tags']['admin_level'], r['tags']['name'], rings(r))
             for r in json.load(open(borders_json, encoding='utf-8'))['elements']]
    districts = {upper(n): b for level, n, b in areas if level == '6' and b}
    small = [(neighborhood_name(n), b) for level, n, b in areas if level == '8' and b]


def lies_in(borders, district):
    """Most of the area is in the district; neighbours only share an edge."""
    ring = max(borders, key=len)
    low, high = ring.min(0), ring.max(0)
    grid = np.stack(np.meshgrid(*[np.linspace(low[i], high[i], 12)[1:-1] for i in (0, 1)]), -1).reshape(-1, 2)
    grid = grid[inside(grid, borders)]
    return len(grid) > 0 and inside(grid, district).mean() > 0.5


def streets_in(shape):
    """{street: its points in the area}; one spelling for each street. A street on
    the border, or one that only reaches it, belongs to both sides."""
    big = np.concatenate(shape)
    index = np.flatnonzero(np.all((points > big.min(0) - 30) & (points < big.max(0) + 30), axis=1))
    index = index[near_or_inside(points[index], shape)]
    spellings = collections.defaultdict(list)
    for number in np.unique(owner[index]):
        spellings[canonical(names[number])].append((names[number], points[index[owner[index] == number]]))
    found = {}
    for same in spellings.values():
        name, _ = max(same, key=lambda s: (len(s[1]), s[0]))
        found[name] = np.concatenate([p for _, p in same])
    return found, points[index]


def units(point):
    return np.round(np.array([point[1] / KY, point[0] / KX]) * 1e5).astype(int)


def write(path, data):
    with open(path, 'w', encoding='utf-8', newline='\n') as f:
        json.dump(data, f, ensure_ascii=False, separators=(',', ':'))
        f.write('\n')


def build(district):
    data, count = {}, 0
    borders = districts[district]
    for neighborhood, shape in sorted(small, key=lambda e: fold(e[0])):
        if not lies_in(shape, borders):
            continue
        streets, all_points = streets_in(shape)
        at = units(middle(all_points) if len(all_points) else max(shape, key=len).mean(0))
        data[neighborhood] = {
            'at': at.tolist(),
            'streets': {s: (units(middle(p)) - at).tolist()
                        for s, p in sorted(streets.items(), key=lambda e: fold(e[0]))},
        }
        count += len(streets)
    write(f'{OUT}/{slug_of(district)}.json', data)
    return district, list(data), count


def table(path, sheet=None):
    import xlrd
    book = xlrd.open_workbook(path)
    rows = book.sheet_by_name(sheet) if sheet else book.sheet_by_index(0)
    return [rows.row_values(i) for i in range(1, rows.nrows)]


def build_municipal(district, source, rows, official):
    key = {fold(n): n for n in official[district]}
    found, unknown = collections.defaultdict(dict), collections.Counter()
    for places, street in rows:
        name = display(street)
        if name is None:
            unknown[street.strip()] += 1
            continue
        for place in places.split(','):
            neighborhood = key.get(fold(neighborhood_name(place.strip())))
            if neighborhood:
                found[neighborhood].setdefault(canonical(name), name)
            else:
                unknown[f'[{place.strip()}]'] += 1
    streets = {n: sorted(found[n].values(), key=fold) for n in sorted(found, key=fold)}
    write(f'{MUNICIPAL}/{slug_of(district)}.json', {'source': source, 'neighborhoods': streets})
    print(district, sum(map(len, streets.values())), 'streets in', len(streets), 'of', len(key),
          'neighbourhoods; left out:', sum(unknown.values()), unknown.most_common(25))


def main(ways_json, borders_json, kadikoy_xls, kucukcekmece_xls):
    os.makedirs(OUT, exist_ok=True)
    os.makedirs(MUNICIPAL, exist_ok=True)
    names_of = {upper(r['tags']['name']) for r in json.load(open(borders_json, encoding='utf-8'))['elements']
                if r['tags']['admin_level'] == '6'}
    with multiprocessing.Pool(min(6, os.cpu_count()), load, (ways_json, borders_json)) as pool:
        built = list(pool.imap_unordered(build, sorted(names_of), chunksize=1))
    official = {d: n for d, n, _ in sorted(built, key=lambda e: fold(e[0]))}
    write('assets/geo/istanbul_neighborhoods.json', {
        'city': 'İSTANBUL',
        'source': '© OpenStreetMap katkıda bulunanlar (ODbL)',
        'districts': official,
    })
    print(len(official), 'districts,', sum(map(len, official.values())), 'neighbourhoods,',
          sum(c for _, _, c in built), 'streets')
    note = 'Atıf 4.0 Uluslararası (CC BY 4.0) kapsamında lisanslanan kamu sektörü bilgilerini içerir.'
    build_municipal('KADIKÖY', f'Kadıköy Belediyesi Açık Veri Portalı. {note}',
                    # Written "Çeti̇N" and "Bostanci": only an i with its own dot is an İ.
                    [(str(r[3]), str(r[0]).replace('i\u0307', 'İ').replace('i', 'ı'))
                     for r in table(kadikoy_xls)], official)
    build_municipal('KÜÇÜKÇEKMECE', f'Küçükçekmece Belediyesi Açık Veri Platformu. {note}',
                    # A broken letter leaves a mark behind: "BARIŞ\x9e SOKAK".
                    [(str(r[2]), re.sub(r'[\x80-\x9f]', '', str(r[1])))
                     for r in table(kucukcekmece_xls, 'ÖZET')], official)


if __name__ == '__main__':
    main(*sys.argv[1:5])
