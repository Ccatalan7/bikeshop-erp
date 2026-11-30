"""Backgrounds of the packs page and the guide's packs slide: the night sky,
the glow and the real route profile of the approved Lo Vásquez slide, with
no words (the words are editor layers).

    python3 fondos.py <canvas project dir> <out dir>
"""
import re
import sys

src, out = sys.argv[1], sys.argv[2]
pub = open(src + '/Publicaciones-Claude-Design.dc.html', encoding='utf8').read()
start = pub.index('<section class="vb m dk l2"')
phone = pub[start:pub.index('</section>', start)]


def path(cls):
    return re.search(r'<path class="%s"[^>]*d="([^"]*)"' % cls, phone).group(1)


def hills(height):
    return (
        f'<svg class="hills" style="height:{height}px" viewBox="0 500 390 180" preserveAspectRatio="none" aria-hidden="true">'
        '<defs><linearGradient id="rim" gradientUnits="userSpaceOnUse" x1="0" y1="0" x2="390" y2="0">'
        '<stop offset="0" stop-color="#fff" stop-opacity=".28"/><stop offset=".5" stop-color="#fff" stop-opacity=".5"/>'
        '<stop offset=".78" stop-color="#ffe2b0"/><stop offset="1" stop-color="#ffe2b0" stop-opacity=".7"/></linearGradient>'
        f'<clipPath id="clip"><path d="{path("hill")}"/></clipPath></defs>'
        f'<path class="hill" d="{path("hill")}"/>'
        f'<g class="ht" clip-path="url(#clip)"><path class="mi" d="{path("mi")}"/><path class="ma" d="{path("ma")}"/></g>'
        f'<path class="rim" stroke="url(#rim)" d="{path("rim")}"/></svg>')


SKY = '../../instagram-lo-vasquez/herramientas/blobs/7a22674b5fc05e8555333a772320d326.jpg'
GRAIN = '../../instagram-lo-vasquez/herramientas/blobs/f1b2786140fee3fcd9cfb6f36787821b.png'


def page(name, w, h, sky_h, sky_pos, glow, hills_h):
    html = f'''<!doctype html><meta charset="utf-8"><style>
html,body{{margin:0;background:#150a1b}}
.f{{position:relative;width:{w}px;height:{h}px;overflow:hidden;isolation:isolate;background:linear-gradient(180deg,#150a1b 0%,#2a1024 40%,#5c1e2f 72%,#a8492b 100%)}}
.sky{{position:absolute;left:0;top:0;width:100%;height:{sky_h}px;object-fit:cover;object-position:{sky_pos};mix-blend-mode:screen;opacity:.85;-webkit-mask-image:linear-gradient(180deg,#000 55%,transparent 100%);mask-image:linear-gradient(180deg,#000 55%,transparent 100%)}}
.glow{{position:absolute;{glow};background:radial-gradient(ellipse 50% 50% at 50% 50%,rgb(255 213 138 / .95) 0%,rgb(240 161 74 / .78) 28%,rgb(200 84 42 / .46) 56%,rgb(122 36 48 / 0) 80%)}}
.hills{{position:absolute;left:0;bottom:0;width:100%}}
.hill{{fill:#140a17}}.ht path{{fill:none}}.ht .mi{{stroke:#fff;stroke-opacity:.05;stroke-width:1}}.ht .ma{{stroke:#f0a14a;stroke-opacity:.26;stroke-width:1.3}}
.rim{{fill:none;stroke-width:2;stroke-linejoin:round}}
.gr{{position:absolute;inset:0;background:url({GRAIN}) 0 0/256px 256px;mix-blend-mode:overlay;opacity:.22}}
</style><div class="f"><img class="sky" src="{SKY}" alt=""><i class="glow"></i>{hills(hills_h)}<i class="gr"></i></div>'''
    open(f'{out}/{name}.html', 'w', encoding='utf8').write(html)


# The page's opening, desktop (1920 x 440, wide enough for a big screen;
# the hills low, under the words) and phone (390 x 380); the guide's slide
# (390 x 507), its glow low, behind the hills, so white words read on sky.
page('hero-d', 1920, 440, 360, '60% 30%', 'left:40%;right:-10%;bottom:-210px;height:440px', 140)
page('hero-m', 390, 380, 300, '60% 0', 'left:-20%;right:-20%;bottom:-130px;height:330px', 120)
page('guia-packs', 390, 507, 400, '60% 0', 'left:-25%;right:-25%;bottom:-120px;height:340px', 150)

# The green check of what a pack includes, on a clear ground.
open(f'{out}/check.html', 'w', encoding='utf8').write('''<!doctype html><meta charset="utf-8"><style>
html,body{margin:0;background:transparent}svg{display:block;width:36px;height:36px}
</style><svg viewBox="0 0 24 24" fill="none" stroke="#0A6B47" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"><path d="M5 12.5l4.5 4.5L19 7.5"/></svg>''')

# The AE0322 photo framed as the approved thumbnail: only the lamp, its lens
# and its mount (the catalog photo carries a marketplace's banners).
open(f'{out}/luz-ae0322.html', 'w', encoding='utf8').write('''<!doctype html><meta charset="utf-8"><style>
html,body{margin:0;background:#fff}.t{width:240px;height:240px;overflow:hidden;background:#fff}
.t img{display:block;width:100%;height:100%;object-fit:contain;transform:scale(1.8);transform-origin:32% 72%}
</style><div class="t"><img src="../blobs/luz-delantera-ae0322.jpg" alt=""></div>''')
print('ok')
