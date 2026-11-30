"""The card a shared link of the page shows (1200 x 630): the wide opening
(`hero-d.html` from fondos.py) with its sign, title and line, no prices.

    python3 tarjeta.py <dir with hero-d.html>   then   node tarjeta.cjs <dir>
"""
import re
import sys

work = sys.argv[1]
src = open(f'{work}/hero-d.html', encoding='utf8').read()
style = re.search(r'<style>(.*?)</style>', src, re.S).group(1)
body = re.search(r'<div class="f">(.*)</div>\s*$', src, re.S).group(1)
style = style.replace('width:1920px;height:440px', 'width:1200px;height:630px')
FONTS = 'file:///Users/Claudio/Dev/bikeshop-erp/web/fonts/'
style += f'''
@font-face{{font-family:Oswald;src:url({FONTS}Oswald-wght.latin.woff2) format("woff2");font-weight:200 700}}
@font-face{{font-family:Barlow;src:url({FONTS}Barlow-Medium.latin.woff2) format("woff2");font-weight:500}}
.copy{{position:absolute;z-index:3;left:72px;top:84px;color:#fff}}
.sign{{display:inline-flex;align-items:center;height:40px;padding:0 16px;border-radius:6px;background:#0a6b47;box-shadow:inset 0 0 0 2px rgb(255 255 255 / .86);font:500 19px/1 Oswald;letter-spacing:.1em;text-transform:uppercase}}
h1{{margin:26px 0 0;font:600 118px/1.04 Oswald;letter-spacing:.004em;text-transform:uppercase;transform:skewX(-8deg);transform-origin:0 100%}}
.sub{{margin:22px 0 0;font:500 32px/1.3 Barlow;color:rgb(255 255 255 / .92)}}'''
# The hills of the wide opening, higher on the card: 190 px of 630.
body = body.replace('style="height:140px"', 'style="height:190px"')
open(f'{work}/tarjeta.html', 'w', encoding='utf8').write(
    f'<!doctype html><meta charset="utf-8"><style>{style}</style><div class="f">{body}'
    '<div class="copy"><span class="sign">Noche del 7 al 8 de diciembre</span>'
    '<h1>Packs<br>Lo Vásquez</h1><p class="sub">Deja tu bici lista antes del 7.</p></div></div>')
