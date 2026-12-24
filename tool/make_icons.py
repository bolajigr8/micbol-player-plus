"""Draws the app icon (S8, D-32): a play triangle + three waveform bars (player + cutter) on Sunrise orange.

    python tool/make_icons.py

Writes:
  android/app/src/main/res/mipmap-*/ic_launcher.png         Android 7.0–7.1 (and stores) — rounded square
  android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml adaptive icon (Android 8+) + themed icon (13+)
  android/app/src/main/res/drawable/ic_launcher_foreground.xml / ic_launcher_monochrome.xml (vectors)
  android/app/src/main/res/values/ic_launcher_background.xml
  docs/design/icon-512.png                                    Play Store icon (512 × 512)
  android/app/src/main/res/drawable(-night)-xxhdpi/splash_name.png  "MICBOL Player" under the start-up icon
      (Roboto Bold from the Flutter install — Apache 2.0 licence)
Our own simple shapes — no other product's logo (CLAUDE.md rule 11).
"""
import os

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RES = os.path.join(ROOT, 'android', 'app', 'src', 'main', 'res')

ACCENT = '#F28C28'  # lib/constants/app_colors.dart accent
INK = '#1A1205'  # onAccent

# Shapes on the 108 × 108 adaptive-icon canvas (safe circle: radius 33 around 54,54).
TRIANGLE = [(30.5, 38.0), (30.5, 70.0), (54.5, 54.0)]
BARS = [(61.5, 44.0, 64.0), (68.5, 38.0, 70.0), (75.5, 47.0, 61.0)]  # x centre, top, bottom
BAR_W = 4.6


def vector(color: str) -> str:
    tri = 'M{:.1f},{:.1f} L{:.1f},{:.1f} L{:.1f},{:.1f} Z'.format(*TRIANGLE[0], *TRIANGLE[1], *TRIANGLE[2])
    r = BAR_W / 2
    bars = ''.join(
        f'M{x - r:.2f},{top + r:.2f} A{r:.2f},{r:.2f} 0 0,1 {x + r:.2f},{top + r:.2f} '
        f'L{x + r:.2f},{bottom - r:.2f} A{r:.2f},{r:.2f} 0 0,1 {x - r:.2f},{bottom - r:.2f} Z '
        for x, top, bottom in BARS
    )
    return f'''<?xml version="1.0" encoding="utf-8"?>
<!-- Made by tool/make_icons.py — edit the script, not this file. -->
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
    <path
        android:fillColor="{color}"
        android:strokeColor="{color}"
        android:strokeWidth="4"
        android:strokeLineJoin="round"
        android:pathData="{tri}" />
    <path
        android:fillColor="{color}"
        android:pathData="{bars.strip()}" />
</vector>
'''


def png(size: int, rounded: bool = True) -> Image.Image:
    """The icon as a picture; drawn 4× bigger and shrunk for smooth edges."""
    s = size * 4
    img = Image.new('RGBA', (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    if rounded:
        d.rounded_rectangle([0, 0, s - 1, s - 1], radius=int(s * 0.22), fill=ACCENT)
    else:
        d.rectangle([0, 0, s, s], fill=ACCENT)
    # Legacy icons show the whole canvas: scale the 108 canvas so the shapes fill like the adaptive one (≈ 72/108).
    k = s / 72.0
    off = -18.0  # the 72-unit visible part of the 108 canvas starts at 18
    pt = lambda x, y: ((x + off) * k, (y + off) * k)  # noqa: E731
    corners = [pt(*p) for p in TRIANGLE]
    d.polygon(corners, fill=INK)
    # A 4-unit outline with round joins = the same slightly rounded corners as the vector (strokeWidth 4).
    d.line(corners + corners[:2], fill=INK, width=int(4 * k), joint='curve')
    for x, top, bottom in BARS:
        x0, y0 = pt(x - BAR_W / 2, top)
        x1, y1 = pt(x + BAR_W / 2, bottom)
        d.rounded_rectangle([x0, y0, x1, y1], radius=(BAR_W / 2) * k, fill=INK)
    return img.resize((size, size), Image.LANCZOS)


def write(path: str, text: str) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w', encoding='utf-8', newline='\n') as f:
        f.write(text)


NAME = 'MICBOL Player'
ROBOTO = os.path.join(os.path.expanduser('~'), 'flutter', 'flutter', 'bin', 'cache', 'artifacts', 'material_fonts',
                      'roboto-bold.ttf')


def name_picture(color: str) -> Image.Image:
    """The app name for the start-up screen: 200 × 80 dp drawn at xxhdpi (×3) = 600 × 240 px, text centred."""
    from PIL import ImageFont
    img = Image.new('RGBA', (600, 240), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    font = ImageFont.truetype(ROBOTO, 64)
    box = d.textbbox((0, 0), NAME, font=font)
    w, h = box[2] - box[0], box[3] - box[1]
    d.text(((600 - w) / 2 - box[0], (240 - h) / 2 - box[1]), NAME, font=font, fill=color)
    return img


def main() -> None:
    for folder, size in {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192}.items():
        png(size).save(os.path.join(RES, f'mipmap-{folder}', 'ic_launcher.png'), optimize=True)
    write(os.path.join(RES, 'drawable', 'ic_launcher_foreground.xml'), vector(INK))
    write(os.path.join(RES, 'drawable', 'ic_launcher_monochrome.xml'), vector('#FFFFFFFF'))
    write(
        os.path.join(RES, 'values', 'ic_launcher_background.xml'),
        f'''<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="ic_launcher_background">{ACCENT}</color>
</resources>
''',
    )
    write(
        os.path.join(RES, 'mipmap-anydpi-v26', 'ic_launcher.xml'),
        '''<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background" />
    <foreground android:drawable="@drawable/ic_launcher_foreground" />
    <monochrome android:drawable="@drawable/ic_launcher_monochrome" />
</adaptive-icon>
''',
    )
    for folder, color in {'drawable-xxhdpi': '#1A1205', 'drawable-night-xxhdpi': '#F6F6F8'}.items():
        os.makedirs(os.path.join(RES, folder), exist_ok=True)
        name_picture(color).save(os.path.join(RES, folder, 'splash_name.png'), optimize=True)
    store = os.path.join(ROOT, 'docs', 'design', 'icon-512.png')
    png(512, rounded=False).save(store, optimize=True)  # Play rounds the corners itself
    print('icons written')


if __name__ == '__main__':
    main()
