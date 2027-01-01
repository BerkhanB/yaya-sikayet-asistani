"""Draws the app's icons for Android, iOS, the web and the stores:

  pip install pillow resvg-py
  python scripts/build_app_icons.py

"walk" is the app's logo; "wheelchair" can be chosen under Ayarlar > Görünüm.
Drawings are on a 100 x 100 square. Android masks icons, so everything that
matters stays within 45 units of the middle.
"""
import io
import json
import math
import os

import resvg_py
from PIL import Image, ImageDraw

JOINT, STONE, DARK, MID, WHITE = '#E9AE22', '#FFC83D', '#0B4F44', '#2E7467', '#FFFFFF'
RES = 'android/app/src/main/res'


def path(d, fill=None, stroke=None, width=0):
    return {'d': d, 'fill': fill, 'stroke': stroke, 'width': width}


def group(children, move=(0, 0), turn=0, scale=1):
    return {'children': children, 'move': move, 'turn': turn, 'scale': scale}


def circle(x, y, r, **style):
    return path(f'M{x - r} {y} A{r} {r} 0 1 0 {x + r} {y} A{r} {r} 0 1 0 {x - r} {y} Z', **style)


def stones(unit=21, gap=2.4, r=2):
    """Paving stones in a herringbone, wide enough for Android's larger canvas."""
    found = []
    for i in range(-8, 9):
        for j in range(-8, 9):
            kind = (i - j) % 4
            if kind not in (0, 3):
                continue
            w, h = (2 * unit, unit) if kind == 0 else (unit, 2 * unit)
            x, y = (i - 1) * unit, (j - .5) * unit
            if math.hypot(x + w / 2, y + h / 2) > 125:
                continue
            x, y, w, h = x + gap / 2, y + gap / 2, w - gap, h - gap
            found.append(path(
                f'M{x + r:g} {y:g} h{w - 2 * r:g} a{r} {r} 0 0 1 {r} {r} v{h - 2 * r:g} a{r} {r} 0 0 1 -{r} {r} '
                f'h-{w - 2 * r:g} a{r} {r} 0 0 1 -{r} -{r} v-{h - 2 * r:g} a{r} {r} 0 0 1 {r} -{r} Z', fill=STONE))
    return group(found, move=(50, 50), turn=45)


def shoe(x, y, turn):
    return group([
        path('M-5.6 -4.5 L4.6 -4.5 C5.6 -1.6 8.6 -0.6 12.2 0.5 C15.6 1.5 17.2 3.6 17.2 6.6 L-6.6 6.6 '
             'C-7.4 3 -6.6 -1 -5.6 -4.5 Z', fill=WHITE),
        path('M-6.9 6 H17.4 C17.6 8.6 16.4 9.8 14.4 9.8 H-4.4 C-6.4 9.8 -7.2 8.6 -6.9 6 Z', fill=DARK),
    ], move=(x, y), turn=turn, scale=1.06)


def soft(d, color):
    return path(d, fill=color, stroke=color, width=1.2)


WALK = group([
    shoe(28.6, 66.3, 47),
    soft('M42.6 22 C43.6 40 40.5 50.5 24.6 62.2 L31.6 69.8 C46 61.5 54.5 51 56.5 38 L52 26 Z', MID),
    shoe(69.4, 69.3, -14),
    soft('M44 16.5 H57 C58.6 16.5 59.5 17.4 60 18.9 C66.2 34 71.6 50 74 66.6 L64.6 69 C60.4 55.5 54.6 45 48.4 37.4 '
         'C44.6 32.6 42.6 28.6 42.4 23.4 L42.3 18.3 C42.3 17.2 43 16.5 44 16.5 Z', DARK),
], move=(1, 3), scale=.97)

WHEEL = (43, 60)
WHEELCHAIR = group([
    path('M27.5 25 H33 V48', stroke=DARK, width=4.4),
    soft('M48 35 H64 C68 35 70.4 37 71.6 40.5 L78.6 62 L69.6 64.6 L62 46 H48 Z', MID),
    shoe(74.6, 67.6, 0),
    soft('M38.6 16.5 H50.4 C51.7 16.5 52.6 17.4 52.6 18.8 V33.5 H60 C64.4 33.5 67 35.4 68.4 39.4 L70.4 45.6 '
         'C70.8 47 70.2 47.6 69 47.6 H44 C39.4 47.6 36.6 44.6 36.6 40 V18.6 C36.6 17.3 37.4 16.5 38.6 16.5 Z', DARK),
    circle(*WHEEL, 20, fill=STONE),
    circle(*WHEEL, 17.5, stroke=DARK, width=5.2),
    *(path(f'M{WHEEL[0]} {WHEEL[1]} L{WHEEL[0] + 17 * math.cos(a):.2f} {WHEEL[1] + 17 * math.sin(a):.2f}',
           stroke=DARK, width=2.4) for a in (k * math.pi / 4 for k in range(8))),
    circle(*WHEEL, 4, fill=DARK),
], move=(-.5, 2), scale=.97)

ICONS = {'walk': WALK, 'wheelchair': WHEELCHAIR}
GROUND = [path('M-60 -60 H160 V160 H-60 Z', fill=JOINT), stones()]


def svg(node):
    if 'children' in node:
        (x, y), turn, scale = node['move'], node['turn'], node['scale']
        return f'<g transform="translate({x} {y}) rotate({turn}) scale({scale})">{"".join(map(svg, node["children"]))}</g>'
    style = f'fill="{node["fill"] or "none"}"'
    if node['stroke']:
        style += (f' stroke="{node["stroke"]}" stroke-width="{node["width"]}" stroke-linecap="round" '
                  'stroke-linejoin="round"')
    return f'<path d="{node["d"]}" {style}/>'


def vector(node, pad='    '):
    """The same drawing as an Android vector."""
    if 'children' in node:
        (x, y), turn, scale = node['move'], node['turn'], node['scale']
        inner = ''.join(vector(c, pad + '    ') for c in node['children'])
        return (f'{pad}<group android:translateX="{x}" android:translateY="{y}" android:rotation="{turn}" '
                f'android:scaleX="{scale}" android:scaleY="{scale}">\n{inner}{pad}</group>\n')
    style = f' android:fillColor="{node["fill"]}"' if node['fill'] else ''
    if node['stroke']:
        style += (f' android:strokeColor="{node["stroke"]}" android:strokeWidth="{node["width"]}" '
                  'android:strokeLineCap="round" android:strokeLineJoin="round"')
    return f'{pad}<path{style} android:pathData="{node["d"]}" />\n'


def write(name, text):
    os.makedirs(os.path.dirname(name), exist_ok=True)
    with open(name, 'w', encoding='utf-8', newline='\n') as f:
        f.write(text)


def write_vector(name, nodes):
    # A launcher shows the middle 72 of 108 units: that is the 100 x 100 drawing.
    drawing = vector(group(nodes, move=(18, 18), scale=.72))
    write(f'{RES}/drawable/{name}.xml',
          '<?xml version="1.0" encoding="utf-8"?>\n<!-- From scripts/build_app_icons.py -->\n'
          '<vector xmlns:android="http://schemas.android.com/apk/res/android"\n    android:width="108dp"\n'
          '    android:height="108dp"\n    android:viewportWidth="108"\n    android:viewportHeight="108">\n'
          f'{drawing}</vector>\n')


def picture(icon, size, rounded, alpha=True):
    image = Image.open(io.BytesIO(bytes(resvg_py.svg_to_bytes(
        svg_string='<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 100 100">'
                   + ''.join(map(svg, [*GROUND, ICONS[icon]])) + '</svg>')))).convert('RGBA')
    if rounded:
        mask = Image.new('L', image.size)
        ImageDraw.Draw(mask).rounded_rectangle((0, 0, 1023, 1023), 205, fill=255)
        image.putalpha(mask)
    image = image.resize((size, size), Image.LANCZOS)
    return image if alpha else image.convert('RGB')


def save(name, image):
    os.makedirs(os.path.dirname(name), exist_ok=True)
    image.save(name, optimize=True)


def main():
    write_vector('ic_launcher_background', GROUND)
    for icon, suffix in (('walk', ''), ('wheelchair', '_wheelchair')):
        write_vector(f'ic_launcher{suffix}_foreground', [ICONS[icon]])
        write(f'{RES}/mipmap-anydpi-v26/ic_launcher{suffix}.xml',
              '<?xml version="1.0" encoding="utf-8"?>\n'
              '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
              '    <background android:drawable="@drawable/ic_launcher_background" />\n'
              f'    <foreground android:drawable="@drawable/ic_launcher{suffix}_foreground" />\n</adaptive-icon>\n')
        for density, size in (('mdpi', 48), ('hdpi', 72), ('xhdpi', 96), ('xxhdpi', 144), ('xxxhdpi', 192)):
            save(f'{RES}/mipmap-{density}/ic_launcher{suffix}.png', picture(icon, size, True))
        save(f'assets/app_icons/{icon}.png', picture(icon, 192, True))
    ios = 'ios/Runner/Assets.xcassets/AppIcon.appiconset'
    with open(f'{ios}/Contents.json', encoding='utf-8') as f:
        for entry in json.load(f)['images']:
            size = round(float(entry['size'].split('x')[0]) * int(entry['scale'][0]))
            save(f'{ios}/{entry["filename"]}', picture('walk', size, False, alpha=False))
    for size in (192, 512):
        save(f'web/icons/Icon-{size}.png', picture('walk', size, True))
        save(f'web/icons/Icon-maskable-{size}.png', picture('walk', size, False, alpha=False))
    save('web/favicon.png', picture('walk', 32, True))
    for locale in ('en-US', 'tr-TR'):
        save(f'fastlane/metadata/android/{locale}/images/icon.png', picture('walk', 512, False))


if __name__ == '__main__':
    main()
