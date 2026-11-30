"""The «Packs Lo Vásquez» page and the links that lead to it, as editor data.

    python3 armar.py <home slide 0 layers json> <guide carousel block json> <out dir>

Writes `packs_lo_vasquez_2026_11.page.json` (the page row and its three
Canvas blocks) and `packs_lo_vasquez_2026_11.links.json` (what changes in the
home carousel and in the guide, with what each place held before) for
`apply_packs_lo_vasquez_2026_11.sh`.

Everything is a layer the editor reopens: texts, shapes, images, buttons.
Every price is `{precio}` read from the catalog (`priceProductIds`): the
packs are the services M017, M018 and M019, and «Por separado» adds up what
each pack holds, two brakes and two derailleurs counted (`priceQuantities`).
Desktop layers are hidden on phone and tablet, phone layers on desktop (the
home carousel's pattern); a tablet draws the phone composition.
"""
import copy
import json
import sys
from urllib.parse import quote

home_layers_path, guide_block_path, out = sys.argv[1], sys.argv[2], sys.argv[3]

SUPA = 'https://xzdvtzdqjeyqxnkqprtf.supabase.co/storage/v1/object/public/vinabike-assets/'
IMG = SUPA + 'website-images/packs-lo-vasquez-2026-11-'
PAGE_PATH = '/pagina/packs-lo-vasquez'
GUIDE_PATH = '/guias/en-bici-a-lo-vasquez'
WHATSAPP = 'https://wa.me/56998357797?text='

# The catalog: the packs, and what each holds.
M017 = '385df36a-5295-4e91-91da-3a7b73195169'  # Pack Puesta a punto
M018 = '0abd6ce9-3d65-4834-97b1-b51d2a7a928f'  # Pack Noche segura
M019 = 'eda737ca-84a0-43a9-9dc1-2e2a1e4099f4'  # Pack Completo
NNV137 = '64b4c7d0-6dc4-4c1a-971c-60265c120907'  # Presión de neumáticos
M003 = '20632eec-cef3-4b88-9437-c9c8b227bb0d'  # Regulación de frenos, por freno
M004 = '74a9cddd-c3f1-4789-a352-4667cde652ba'  # Regulación de cambios, por cambio
NNV84 = 'a354d6ad-7b2a-4bde-abc3-fc3b8cccec56'  # Lubricación
NNV156 = 'eb6c37f9-970b-45ec-afb4-4b5acbc3db74'  # Revisión de aprietes
AE0322 = 'ea31dd6e-6b27-4f79-959f-5b0f371728f8'  # Luz delantera 1000 lm
AE0253 = '42b72e74-f9c5-4efa-b1e9-000cfc196020'  # Luz trasera de seguridad
# 23209, the cheapest tube the site sells (10TEN 26 x 1.95/2.20): 23211 costs
# less but has no photo, so the store does not show it and its price cannot
# be said there.
TUBE_26 = 'a1833eee-c61e-49bb-9b97-4439d2c6f0db'
TUBE_29 = '967a79d7-0e08-4cec-b4f5-920510fc080e'  # 4717784040202, the photo
PUMP = '4c278aaa-30bb-4b3f-a4a3-52c0ccf5e19d'  # 180GP46L
PHOTO = {
    AE0253: SUPA + '5443b130-cc28-45af-a420-cd500b288890/AE0253/Luz_De_Seguridad_Trasera_optimized.jpg',
    TUBE_29: SUPA + '5443b130-cc28-45af-a420-cd500b288890/4717784040202/Captura_de_pantalla_2025-03-24_132219_optimized.jpg',
    PUMP: SUPA + 'inventory/products/optimized/1772741149523_Captura_de_pantalla_2026-03-05_a_la_s_5.05.14_p.m._optimized.jpg',
}
TUNE_UP = [NNV137, M003, M004, NNV84, NNV156]
TWO = {M003: 2, M004: 2}
PACKS = [
    dict(n=1, kind='Sólo servicio', name='Puesta a punto', pack=M017,
         parts=TUNE_UP,
         wa='Hola Viñabike, quiero reservar el pack Lo Vásquez Puesta a punto.'),
    dict(n=2, kind='Para ir de noche', name='Noche segura', pack=M018,
         parts=TUNE_UP + [AE0322, AE0253],
         plus='La puesta a punto y además',
         goods=[('luz', None, 'Luz delantera de 1000 lúmenes', 'Recargable por USB',
                 'Luz delantera recargable de 1000 lúmenes'),
                ('trasera', AE0253, 'Luz trasera de seguridad', 'Para que te vean de lejos',
                 'Luz trasera de seguridad')],
         wa='Hola Viñabike, quiero reservar el pack Lo Vásquez Noche segura.'),
    dict(n=3, kind='Con repuesto', name='Completo', pack=M019, since=True,
         parts=TUNE_UP + [AE0322, AE0253, TUBE_26, PUMP],
         plus='Todo el pack Noche segura y además',
         goods=[('camara', TUBE_29, 'Cámara de repuesto', 'De la medida de tu bici',
                 'Cámara de repuesto Maxxis'),
                ('bombin', PUMP, 'Bombín de mano', 'Giyo GP-46L', 'Bombín de mano Giyo GP-46L')],
         wa='Hola Viñabike, quiero reservar el pack Lo Vásquez Completo.'),
]
SERVICES = ['Presión de neumáticos', 'Regulación de frenos', 'Regulación de cambios',
            'Lubricación de cadena', 'Revisión de aprietes']

INK, MUTED, LINE, WINE, GREEN = '#16191D', '#5D6570', '#E2E5E9', '#8A2C38', '#0A6B47'
GOLD, GOLD_INK, LINK = '#FFD27F', '#2A1024', '#123F68'
DESK = {'visible': True,
        'responsive': {'mobile': {'visible': False}, 'tablet': {'visible': False}, 'version': 2}}
PHONE = {'visible': False,
         'responsive': {'mobile': {'visible': True}, 'tablet': {'visible': True}, 'version': 2}}


def box(id, kind, x, y, w, h, where, locked=False):
    return {'id': id, 'type': kind, 'x': float(x), 'y': float(y), 'w': float(w), 'h': float(h),
            'rotation': 0, 'anim': 'none', 'locked': locked, **copy.deepcopy(where)}


def text(id, words, x, y, w, h, where, *, size, role='body', weight='w500', color=INK,
         align='left', line=1.3, spacing=0.0, upper=False, skew=None, heading=False, price=None):
    layer = box(id, 'text', x, y, w, h, where)
    layer.update({'text': words, 'fontRole': role, 'fontSize': float(size), 'fontWeight': weight,
                  'color': color, 'align': align, 'lineHeight': line,
                  'letterSpacing': float(spacing), 'uppercase': upper})
    if skew is not None:
        layer['skew'] = skew
    if heading:
        layer['heading'] = True
    if price:
        layer.update(price)
    return layer


def shape(id, x, y, w, h, where, *, fill, border=None, width=0.0, radius=0):
    layer = box(id, 'shape', x, y, w, h, where)
    layer.update({'shape': 'rectangle', 'fillColor': fill, 'radius': radius})
    if border:
        layer.update({'borderColor': border, 'borderWidth': float(width)})
    return layer


def image(id, x, y, w, h, where, *, url, fit='contain', radius=0, alt='', product=None,
          locked=False):
    layer = box(id, 'image', x, y, w, h, where, locked)
    layer.update({'imageUrl': url, 'fit': fit, 'radius': radius, 'altText': alt,
                  'focalPointX': 0.5, 'focalPointY': 0.5})
    if product:
        layer.update({'productId': product, 'imageSource': 'product'})
    return layer


def button(id, label, link, x, y, w, h, where, *, style='filled', bg='#FFFFFF', fg=INK,
           # A text-style button takes its words' color from `bg` (the store's
           # `_button`): `fg` only colors a filled one.
           size=16, upper=False, spacing=0.0, icon=None, underline=False, weight=None,
           radius=8, price=None):
    layer = box(id, 'button', x, y, w, h, where)
    layer.update({'label': label, 'link': link, 'style': style, 'inheritTheme': False,
                  'bgColor': bg, 'fgColor': fg, 'radius': radius, 'fontSize': size,
                  'uppercase': upper, 'letterSpacing': float(spacing), 'shadow': False,
                  'actions': [{'to': link, 'type': 'navigate', 'label': label, 'variant': style}]})
    if icon:
        layer['icon'] = icon
    if underline:
        layer['underline'] = True
    if weight:
        layer['fontWeight'] = weight
    if price:
        layer.update(price)
    return layer


def price(ids, quantities=None):
    found = {'priceProductIds': list(ids)}
    if quantities:
        found['priceQuantities'] = {k: v for k, v in quantities.items() if k in ids}
    return found


def canvas(elements, *, desk_h, phone_h, bg, img_d=None, img_m=None, desk_w=1120):
    root = {
        'canvasResponsiveVersion': 2,
        'designWidth': float(desk_w),
        'blockHeight': float(desk_h),
        'backgroundColor': bg,
        'fullBleed': True,
        'scaleText': True,
        'showGrid': False,
        'constrainElementsToSafeArea': False,
        'spacingAfter': 0,
        'responsive': {
            'mobile': {'designWidth': 390.0, 'blockHeight': float(phone_h)},
            'tablet': {'designWidth': 390.0, 'blockHeight': float(phone_h)},
            'version': 2,
        },
        'elements': elements,
    }
    if img_d:
        root.update({'backgroundImageUrl': img_d, 'backgroundFit': 'cover',
                     'focalPointX': 0.5, 'focalPointY': 1.0, 'backgroundImageAltText': ''})
    if img_m:
        root['responsive']['mobile']['backgroundImageUrl'] = img_m
    return root


def sign(prefix, x, y, where, phone):
    """The green road sign of the approved slide: «Noche del 7 al 8 de diciembre»."""
    if phone:
        return [shape(prefix + 'cartel_fondo', x, y, 213.9, 28, where, fill=GREEN,
                      border='#DBFFFFFF', width=1.5, radius=5),
                text(prefix + 'cartel', 'Noche del 7 al 8 de diciembre', x + 10, y + 7, 199.9, 13,
                     where, size=13, role='heading', color='#FFFFFF', line=1, spacing=1.3,
                     upper=True)]
    return [shape(prefix + 'cartel_fondo', x, y, 249.8, 32, where, fill=GREEN,
                  border='#DBFFFFFF', width=1.5, radius=5),
            text(prefix + 'cartel', 'Noche del 7 al 8 de diciembre', x + 13, y + 8, 229.8, 15,
                 where, size=15, role='heading', color='#FFFFFF', line=1, spacing=1.5,
                 upper=True)]


# 1 · The opening: the night over the route, the sign and the title.
hero = (sign('packs_d_', 40, 72, DESK, False) + [
    text('packs_d_titulo', 'Packs Lo Vásquez', 40, 120, 720, 90, DESK, size=84,
         role='heading', weight='w600', color='#FFFFFF', line=1.07, spacing=0.4, upper=True,
         skew=-8, heading=True),
    text('packs_d_bajada', 'Deja tu bici lista antes del 7.', 40, 228, 440, 29.4, DESK, size=21,
         color='#E0FFFFFF', line=1.4),
] + sign('packs_m_', 20, 40, PHONE, True) + [
    text('packs_m_titulo', 'Packs\nLo Vásquez', 20, 82, 270, 107, PHONE, size=50,
         role='heading', weight='w600', color='#FFFFFF', line=1.07, spacing=0.2, upper=True,
         skew=-8, heading=True),
    text('packs_m_bajada', 'Deja tu bici lista antes del 7.', 20, 201, 320, 23.8, PHONE, size=17,
         color='#E0FFFFFF', line=1.4),
])


def included_services(prefix, x, y, w, where):
    rows = []
    for i, words in enumerate(SERVICES):
        top = y + i * 30
        rows += [image(f'{prefix}incluye_{i + 1}', x, top + 2, 18, 18, where, url=IMG + 'incluye.webp'),
                 text(f'{prefix}servicio_{i + 1}', words, x + 28, top, w - 28, 22, where,
                      size=16.5, line=1.3)]
    return rows


def included_goods(prefix, pack, x, y, w, where):
    rows = [text(prefix + 'ademas', pack['plus'], x, y, w, 14, where, size=12, weight='w600',
                 color=MUTED, line=1.15, spacing=1.4, upper=True)]
    for i, (key, product, name, note, alt) in enumerate(pack['goods']):
        top = y + 26 + i * 74
        if product is None:
            # The catalog photo of AE0322 carries a marketplace's banners: the
            # lamp alone, cut from it.
            photo = image(f'{prefix}{key}_foto', x + 2, top + 2, 56, 56, where,
                          url=IMG + 'luz-delantera-ae0322.webp', fit='cover', radius=6, alt=alt)
        else:
            photo = image(f'{prefix}{key}_foto', x + 2, top + 2, 56, 56, where,
                          url=PHOTO[product], fit='contain', radius=6, alt=alt, product=product)
        rows += [shape(f'{prefix}{key}_marco', x, top, 60, 60, where, fill='#FFFFFF', border=LINE,
                       width=1, radius=8),
                 photo,
                 text(f'{prefix}{key}', name, x + 74, top + 9, w - 74, 22, where, size=16.5,
                      line=1.3),
                 text(f'{prefix}{key}_nota', note, x + 74, top + 33, w - 74, 19, where, size=14,
                      weight='w400', color=MUTED, line=1.3)]
    return rows


def reserve(prefix, pack, x, y, w, where):
    return button(prefix + 'reservar', 'Reservar por WhatsApp', WHATSAPP + quote(pack['wa']),
                  x, y, w, 52, where, bg=GOLD, fg=GOLD_INK, size=16, upper=True, spacing=0.8,
                  icon='whatsapp')


# 2 · The three packs. Desktop: three columns of 320 split by hairlines.
packs = []
for i, pack in enumerate(PACKS):
    x = 40 + i * 360
    p = f"packs_d_{pack['n']}_"
    packs += [
        text(p + 'tipo', f"Pack {pack['n']} · {pack['kind']}", x, 64, 320, 14, DESK, size=12,
             weight='w600', color=WINE, line=1.15, spacing=1.7, upper=True),
        text(p + 'nombre', pack['name'], x, 90, 320, 36.4, DESK, size=34, role='heading',
             weight='w600', line=1.07, spacing=0.2, upper=True, skew=-8, heading=True),
    ]
    if pack.get('since'):
        packs.append(text(p + 'desde', 'Desde', x, 140, 320, 14, DESK, size=12, weight='w600',
                          color=MUTED, line=1.15, spacing=1.7, upper=True))
    packs += [
        text(p + 'precio', '{precio}', x, 156, 320, 44, DESK, size=44, role='heading',
             weight='w600', line=1.0, price=price([pack['pack']])),
        text(p + 'separado', ('Por separado desde {precio}' if pack.get('since')
                              else 'Por separado {precio}'), x, 206, 320, 19.6, DESK, size=14,
             color=MUTED, line=1.4, price=price(pack['parts'], TWO)),
        shape(p + 'linea', x, 244, 320, 1, DESK, fill=LINE),
    ]
    packs += (included_services(p, x, 268, 320, DESK) if pack['n'] == 1
              else included_goods(p, pack, x, 268, 320, DESK))
    packs.append(reserve(p, pack, x, 460, 320, DESK))
    if i < 2:
        packs.append(shape(f'packs_d_division_{i + 1}', x + 339.5, 64, 1, 448, DESK, fill=LINE))

# Phone: one under the other, the price at the right of the name.
tops = [8]
for pack in PACKS:
    p = f"packs_m_{pack['n']}_"
    y0 = tops[-1]
    since = 14 if pack.get('since') else 0
    packs += [
        text(p + 'tipo', f"Pack {pack['n']} · {pack['kind']}", 20, y0 + 28, 350, 14, PHONE,
             size=12, weight='w600', color=WINE, line=1.15, spacing=1.7, upper=True),
        text(p + 'nombre', pack['name'], 20, y0 + 54, 220, 33.2, PHONE, size=31, role='heading',
             weight='w600', line=1.07, spacing=0.1, upper=True, skew=-8, heading=True),
    ]
    if since:
        packs.append(text(p + 'desde', 'Desde', 250, y0 + 54, 120, 13, PHONE, size=11,
                          weight='w600', color=MUTED, line=1.15, spacing=1.5, upper=True,
                          align='right'))
    packs += [
        text(p + 'precio', '{precio}', 240, y0 + 54 + since, 130, 33.2, PHONE, size=31,
             role='heading', weight='w600', line=1.07, align='right', price=price([pack['pack']])),
        text(p + 'separado', ('Por separado desde {precio}' if since else 'Por separado {precio}'),
             150, y0 + 92 + since, 220, 18, PHONE, size=13.5, color=MUTED, line=1.3,
             align='right', price=price(pack['parts'], TWO)),
    ]
    if pack['n'] == 1:
        packs += included_services(p, 20, y0 + 128 + since, 350, PHONE)
        bottom = y0 + 128 + since + 4 * 30 + 22
    else:
        packs += included_goods(p, pack, 20, y0 + 124 + since, 350, PHONE)
        bottom = y0 + 124 + since + 26 + 74 + 60
    packs.append(reserve(p, pack, 20, bottom + 24, 350, PHONE))
    end = bottom + 24 + 52 + 30
    if pack['n'] < 3:
        packs.append(shape(p + 'linea', 20, end, 350, 1, PHONE, fill=LINE))
    tops.append(end + 1)
phone_packs_h = tops[-1] + 8

# 3 · Where and when: the shop, its hours and the way to ask.
ASK = WHATSAPP + quote('Hola Viñabike, quiero saber de los packs Lo Vásquez.')
ADDRESS = 'Alvarez 32, local 17, Viña del Mar.'
HOURS = 'Lunes a viernes de 10:30 a 19:00 y sábados de 10:30 a 15:30.'
where = [
    text('donde_d_titulo', 'Dónde y cuándo', 40, 48, 480, 30, DESK, size=26, role='heading',
         weight='w600', line=1.15, heading=True),
    text('donde_d_direccion', ADDRESS, 40, 92, 520, 24, DESK, size=17, line=1.4),
    text('donde_d_horario', HOURS, 40, 120, 560, 24, DESK, size=17, weight='w400',
         color='#2C333B', line=1.4),
    button('donde_d_whatsapp', 'WhatsApp +56 9 9835 7797', ASK, 640, 88, 226, 32, DESK,
           style='text', bg=LINK, fg=LINK, size=17, icon='whatsapp', underline=True,
           weight='w500', radius=4),
    button('donde_d_guia', 'Ver la ruta y qué llevar', GUIDE_PATH, 640, 128, 192, 32, DESK,
           style='text', bg=LINK, fg=LINK, size=17, icon='arrow', underline=True,
           weight='w500', radius=4),
    text('donde_m_titulo', 'Dónde y cuándo', 20, 32, 350, 30, PHONE, size=24, role='heading',
         weight='w600', line=1.15, heading=True),
    text('donde_m_direccion', ADDRESS, 20, 72, 350, 24, PHONE, size=17, line=1.4),
    text('donde_m_horario', HOURS, 20, 100, 350, 48, PHONE, size=17, weight='w400',
         color='#2C333B', line=1.4),
    button('donde_m_whatsapp', 'WhatsApp +56 9 9835 7797', ASK, 20, 164, 226, 32, PHONE,
           style='text', bg=LINK, fg=LINK, size=17, icon='whatsapp', underline=True,
           weight='w500', radius=4),
    button('donde_m_guia', 'Ver la ruta y qué llevar', GUIDE_PATH, 20, 204, 192, 32, PHONE,
           style='text', bg=LINK, fg=LINK, size=17, icon='arrow', underline=True,
           weight='w500', radius=4),
]

blocks = [
    {'id': 'e02bf135-9af7-4255-b205-3a5860fef2ba', 'block_type': 'canvas', 'order_index': 0,
     'is_visible': True,
     'block_data': canvas(hero, desk_h=440, phone_h=380, bg='#2A1024',
                          img_d=IMG + 'apertura-escritorio.webp',
                          img_m=IMG + 'apertura-telefono.webp')},
    {'id': '4ba14502-cd82-45d6-b259-996e2df22f0c', 'block_type': 'canvas', 'order_index': 1,
     'is_visible': True,
     'block_data': canvas(packs, desk_h=576, phone_h=phone_packs_h, bg='#FFFFFF')},
    {'id': '10287776-878f-4570-b91a-adcccc2c79c5', 'block_type': 'canvas', 'order_index': 2,
     'is_visible': True,
     'block_data': canvas(where, desk_h=200, phone_h=268, bg='#F3F4F6')},
]
page = {
    'id': '8359e2ae-f3c2-487f-90e8-ccdc77062384',
    'slug': 'packs-lo-vasquez',
    'title': 'Packs Lo Vásquez',
    'meta_title': 'Packs Lo Vásquez: tu bici lista para la peregrinación',
    'meta_description': ('Puesta a punto, luces para ir de noche y repuesto: tres packs para '
                         'dejar tu bici lista antes de la noche del 7 al 8 de diciembre, en el '
                         'taller de Viña del Mar.'),
    'meta_keywords': ('packs lo vásquez, puesta a punto bicicleta, luces bicicleta, '
                      'peregrinación lo vásquez en bici'),
    'og_image_url': IMG + 'tarjeta.jpg',
    'template': 'default',
}
json.dump({'page': page, 'blocks': blocks}, open(f'{out}/packs_lo_vasquez_2026_11.page.json', 'w',
          encoding='utf8'), ensure_ascii=False, indent=1)

# The links. The home: the slide's second link, on desktop, and the same on a
# phone, under the slide's words.
home = {layer['id']: layer for layer in json.load(open(home_layers_path, encoding='utf8'))['elements']}
before_link = home['lovasquez_d_enlace']
LABEL = 'Packs Lo Vásquez desde {precio}'
after_link = copy.deepcopy(before_link)
# A text-style button centers its words in its box: each box is as wide as
# its words measured in the site's fonts (desktop 271.5, phone 255.5), so the
# link starts where the slide's words do.
after_link.update({'label': LABEL, 'link': PAGE_PATH, 'priceProductIds': [M017], 'w': 273.0,
                   'actions': [{'to': PAGE_PATH, 'type': 'navigate', 'label': LABEL,
                                'variant': 'text'}]})
phone_link = copy.deepcopy(after_link)
phone_link.update({'id': 'lovasquez_m_enlace', 'x': 20.0, 'y': 292.0, 'w': 257.0, 'h': 28.0,
                   'fontSize': 16, **copy.deepcopy(PHONE)})

# The guide: its third slide (brakes at $4.000, a price drawn in the picture)
# becomes the packs, words over a picture without words; and its «En el
# taller» section names the page.
guide = json.load(open(guide_block_path, encoding='utf8'))
before_slide = guide['block_data']['slides'][2]
assert before_slide['campaignKey'] == 'guia-lo-vasquez-2026-11-frenos'
G = {'visible': True}
after_slide = copy.deepcopy(before_slide)
after_slide.update({
    'title': 'Packs Lo Vásquez',
    'campaignKey': 'packs-lo-vasquez-2026-11-guia',
    'elements': [
        image('guia_lv_packs_fondo', 0, 0, 390, 507, G, url=IMG + 'guia-diapositiva.webp',
              fit='cover', alt='', locked=True),
        *sign('guia_lv_packs_', 20, 92, G, True),
        text('guia_lv_packs_titulo', 'Packs\nLo Vásquez', 20, 133.2, 270, 107, G, size=50,
             role='heading', weight='w600', color='#FFFFFF', line=1.07, spacing=0.2, upper=True,
             skew=-8, heading=True),
        text('guia_lv_packs_bajada', 'Puesta a punto, luces y repuesto.', 20, 252.1, 340, 23.8,
             G, size=17, color='#E0FFFFFF', line=1.4),
        text('guia_lv_packs_precio', 'Desde {precio}', 20, 288, 340, 34, G, size=30,
             role='heading', weight='w600', color='#FFFFFF', line=1.1, spacing=0.3, upper=True,
             price=price([M017])),
        button('guia_lv_packs_boton', 'Ver los packs', PAGE_PATH, 16, 432, 358, 52, G,
               bg='#FFFFFF', fg='#131517', size=18),
    ],
})
for layer in after_slide['elements']:
    layer.pop('responsive', None)
VIEW_ALL = 'Ver los packs Lo Vásquez'
links = {
    'home': {'before': before_link, 'after': after_link, 'phone': phone_link,
             'phone_after': 'lovasquez_m_bajada'},
    # What the slide held is read from the guide's reviewed block, not copied:
    # one owner for it.
    # It goes first: «haz que la de los packs sea la primera» (2026-11-29).
    'guide_slide': {'index': 2, 'position': 0,
                    'before_from': 'guia_lo_vasquez_carrusel_2026_11.block.json',
                    'after': after_slide},
    'guide_products': {
        'before': {'showViewAll': False, 'viewAllText': '', 'viewAllLink': '',
                   'actionVariant': 'outline', 'actions': []},
        'after': {'showViewAll': True, 'viewAllText': VIEW_ALL, 'viewAllLink': PAGE_PATH,
                  'actionVariant': 'outline',
                  'actions': [{'to': PAGE_PATH, 'type': 'navigate', 'label': VIEW_ALL,
                               'variant': 'outline'}]},
    },
}
json.dump(links, open(f'{out}/packs_lo_vasquez_2026_11.links.json', 'w', encoding='utf8'),
          ensure_ascii=False, indent=1)
print('teléfono, alto de los packs:', phone_packs_h)
