"""Builds assets/geo/street_names/<ilçe>.json, the full street list of İstanbul:

  python scripts/build_street_names.py FOLDER

FOLDER holds districts.jsonl, neighborhoods.jsonl and streets.jsonl from
data/jsonl/province-34/ of github.com/onurusluca/turkey-geo-api (MIT). This
list stays apart from all others, so that it can be renewed or removed on its
own. Never use it to build or correct another list.

Format: {neighbourhood: [street, ...]}. Neighbourhoods as in
istanbul_neighborhoods.json, so run build_street_points.py first.
"""
import collections
import json
import os
import re
import sys

from build_main_roads import fold, slug_of
from build_street_points import ascii_words, write

OUT = 'assets/geo/street_names'
KINDS = {'Sokak': 'SOKAK', 'Cadde': 'CADDESİ', 'Bulvar': 'BULVARI', 'Meydan': 'MEYDANI', 'Küme Evler': ''}
# "ÇİMEN ÇIKMAZI (Sokak)" is complete; "BALIKLI YOL (Sokak)" is "BALIKLI YOL SOKAK".
COMPLETE = {'CIKMAZI', 'CIKMAZ', 'YOKUSU', 'YOLU', 'MEYDANI', 'GECIDI', 'BULVARI', 'CADDESI', 'CADDE', 'SOKAGI', 'SOKAK'}
# The same neighbourhood under the name OpenStreetMap has.
SAME = {
    ('BEYOĞLU', 'MÜEYYETZADE'): 'MÜEYYEDZADE',
    ('SARIYER', 'SARIYER MERKEZ'): 'MERKEZ',
    ('ŞİLE', 'KIZILCA'): 'KIZILCAKÖY',
    ('BEYLİKDÜZÜ', 'BEYLİKDÜZÜOSB'): 'BEYLİKDÜZÜ ORGANİZE SANAYİ BÖLGESİ',
}


def display(raw):
    """"ÇINAR (Cadde)" as "ÇINAR CADDESİ"; None for what is no name."""
    found = re.fullmatch(r'(.*?) *\(([^()]*)\)', ' '.join(raw.split()))
    core = re.sub(r'(_\d*|\s*\(\*\).*)$', '', found[1]).strip(' -')
    words = ascii_words(core)
    if not words:
        return None
    if len(words) > 1 and words[-1] in COMPLETE:
        return core
    kind = KINDS[found[2]]
    if kind == 'CADDESİ' and re.fullmatch(r'[\d./]+', core):
        kind = 'CADDE'
    return f'{core} {kind}'.strip()


def key(name):
    return re.sub('MAHALLE$', '', fold(name))


def main(folder):
    def read(name):
        with open(os.path.join(folder, f'{name}.jsonl'), encoding='utf-8') as f:
            return [json.loads(line) for line in f]

    with open('assets/geo/istanbul_neighborhoods.json', encoding='utf-8') as f:
        listed = json.load(f)['districts']
    district_of = {d['id']: d['name'] for d in read('districts')}
    place_of, unknown = {}, collections.Counter()
    for n in read('neighborhoods'):
        district = district_of[n['district_id']]
        wanted = key(SAME.get((district, n['name']), n['name']))
        place_of[n['id']] = district, next((x for x in listed[district] if key(x) == wanted), None), n['name']
    data = {d: collections.defaultdict(set) for d in listed}
    for street in read('streets'):
        district, neighborhood, name = place_of[street['neighborhood_id']]
        shown = display(street['full_official_name'])
        if neighborhood is None or shown is None:
            unknown[f'{district}/{name}' if shown else street['full_official_name']] += 1
        else:
            data[district][neighborhood].add(shown)
    os.makedirs(OUT, exist_ok=True)
    for district, there in data.items():
        write(f'{OUT}/{slug_of(district)}.json',
              {n: sorted(there[n], key=lambda s: (fold(s), s)) for n in sorted(there, key=fold)})
    print(sum(len(s) for d in data.values() for s in d.values()), 'streets in', sum(map(len, data.values())),
          'neighbourhoods; without a list:', [f'{d}/{n}' for d in listed for n in listed[d] if n not in data[d]])
    print('left out:', sum(unknown.values()), unknown.most_common(20))


if __name__ == '__main__':
    main(sys.argv[1])
