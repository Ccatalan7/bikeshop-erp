#!/usr/bin/env python3
"""Arma guia_medidas_2026_12.page.json: la guía «Medidas de neumáticos de
bicicleta» como la guarda el editor. Los lugares de los rótulos salen de
neumatico.mjs. Se corre desde la raíz del repositorio."""
import json

BUCKET = ('https://xzdvtzdqjeyqxnkqprtf.supabase.co/storage/v1/object/public/'
          'vinabike-assets/')
# Donde el selector de imágenes guarda las del taller.
IMAGENES = BUCKET + ('website/media/5443b130-cc28-45af-a420-cd500b288890/'
                     'guia-medidas-2026-12-')
CAMARAS = 'f8f5bf86-0ec9-47e7-9c8c-d05a28ba36a4'

page = {
    'id': 'c3f0a0de-6d0e-4e0b-9a53-1f6f6d0c2e71',
    'slug': 'medidas-de-neumaticos-de-bicicleta',
    'title': 'Medidas de neumáticos de bicicleta',
    'template': 'blog',
    'meta_title': 'Medidas de neumáticos de bicicleta y qué cámara les sirve',
    'meta_description': (
        'Cómo leer 29 x 2.25 o 57-622 en el costado, qué aro es cada medida y '
        'qué cámara le sirve a tu neumático, con las que hay hoy en Viña del '
        'Mar.'),
    # Como las otras guías, una pieza del catálogo: el dibujo no tiene fondo.
    'og_image_url': BUCKET + ('5443b130-cc28-45af-a420-cd500b288890/'
                              '6938112693879/18149.jpg'),
}

figura = {
    'image': IMAGENES + 'neumatico.webp',
    'image_alt': ('Costado de un neumático de montaña con sus dos medidas: '
                  '29 x 2.25 y 57-622'),
    'aspect': 'panorama',
    'placement': 'full',
    'focalPointX': 0.5,
    'focalPointY': 0.5,
    'names_at': 'top',
    'marks': [
        {'label': 'Aro', 'x': 34, 'y': 43.5,
         'text': 'El 29. En ruta y ciudad dice 700 o 28.'},
        {'label': 'Ancho', 'x': 45.5, 'y': 38.5,
         'text': '2.25 pulgadas. En ruta va en milímetros, como 700 x 35C.'},
        {'label': 'Ancho en mm', 'x': 57, 'y': 39,
         'text': '57, el mismo ancho. Cambia uno o dos según la marca.'},
        {'label': 'Aro en mm', 'x': 65, 'y': 42.5,
         'text': '622. Tiene que ser igual al de tu rueda.'},
    ],
    'caption': ('Las letras van en relieve, del color de la goma. Con luz de '
                'lado se leen mejor.'),
}

buscador = {
    'title': 'Busca tu cámara',
    'subtitle': ('Marca lo que dice tu neumático. Una cámara cubre varios '
                 'anchos: la 29 x 1.75-2.35 sirve para los 29 que están entre '
                 'esos dos.'),
    'productSource': 'category',
    'categoryId': CAMARAS,
    'bySize': True,
    'sizeShown': '29 x 2.25',
    'productIds': [],
    'layout': 'grid',
    'itemsPerRow': 3,
    'maxProducts': 6,
    'showPrice': True,
    'showSku': False,
    'showBrand': False,
    'showViewAll': True,
    'viewAllText': 'Todas las cámaras',
    'viewAllLink': '/productos/categoria/camaras',
    'actionVariant': 'text',
    'actions': [{'type': 'navigate', 'label': 'Todas las cámaras',
                 'to': '/productos/categoria/camaras', 'variant': 'text'}],
}

medidas = {
    'title': 'Qué aro es cada medida',
    'text': ('Con punto y con fracción no son lo mismo: el 26 x 1.75 y el '
             '26 x 1 3/8 van en aros distintos, y uno no entra en el otro.'),
    'first_column': 'data',
    'columns': [
        {'label': 'En el costado', 'image': '', 'image_alt': ''},
        {'label': 'En milímetros', 'image': '', 'image_alt': ''},
        {'label': 'Se ve en', 'image': '', 'image_alt': ''},
    ],
    'rows': '\n'.join([
        '29 x 2.25 | 57-622 | Montaña',
        '700 x 35C | 37-622 | Ciudad y gravel',
        '28 x 1 5/8 x 1 3/8 | 37-622 | Paseo',
        '28 x 1 1/2 | 40-635 | Paseo antigua',
        '27.5 x 2.10 | 54-584 | Montaña',
        '26 x 2.10 | 54-559 | Montaña y paseo',
        '26 x 1 3/8 | 37-590 | Paseo antigua',
        '24 x 1.75 | 47-507 | Montaña juvenil',
        '24 x 1 3/8 | 37-540 | Paseo antigua, silla de ruedas',
        '20 x 1.75 | 47-406 | Niño, BMX, plegable',
        '20 x 1 3/8 | 37-451 | Plegable',
        '16 x 1.75 | 47-305 | Niño',
        '16 x 1 3/8 | 37-349 | Plegable',
        '12 1/2 x 2 1/4 | 57-203 | Niño',
    ]),
    # Con fracción hay aros antiguos fuera de la tabla (26 x 1 3/8 es 590,
    # y en una Schwinn, 597): por eso manda el número del neumático.
    'caption': ('Equivalencias de Michelin, Schwalbe y Sheldon Brown. El '
                'ancho cambia un poco entre marcas; si el último número del '
                'tuyo es otro, vale el tuyo.'),
}

valvulas = {
    'title': 'La válvula',
    'text': ('La cámara nueva lleva la misma válvula que la vieja: el hoyo del '
             'aro está hecho para una de las dos.'),
    'first_column': 'names',
    'columns': [
        {'label': '', 'image': '', 'image_alt': ''},
        {'label': 'De auto', 'image': IMAGENES + 'valvula-auto.webp',
         'image_alt': 'Válvula de auto: gruesa y forrada en goma'},
        {'label': 'Francesa', 'image': IMAGENES + 'valvula-francesa.webp',
         'image_alt': 'Válvula francesa: delgada, con una tuerca en la punta'},
    ],
    'rows': '\n'.join([
        'También se llama | Schrader o americana | Presta',
        'Grosor | 8 mm | 6 mm',
        'Hoyo del aro | 8,5 mm | 6,5 mm',
        'Para inflarla | Con bombín o en una bomba de bencina | '
        'Con bombín para francesa. Primero se suelta la tuerca de la punta',
        'En un aro para la otra | No entra | Entra, con un adaptador',
    ]),
    'caption': '',
}

bombines = {
    'title': 'Bombines para las dos',
    'subtitle': '',
    'productSource': 'manual',
    'productIds': [
        'cf5f9783-c3c8-44eb-adb5-0179bd9605b5',
        '4c278aaa-30bb-4b3f-a4a3-52c0ccf5e19d',
        '2cab8899-0146-4d99-833f-1f0402f8b764',
    ],
    'layout': 'list',
    'itemsPerRow': 3,
    'maxProducts': 4,
    'showPrice': True,
    'showSku': False,
    'showBrand': False,
    'showViewAll': False,
    'viewAllText': '',
    'viewAllLink': '',
    'actionVariant': 'outline',
    'actions': [],
}

taller = {
    'title': 'En el taller',
    'subtitle': '',
    'productSource': 'manual',
    'productIds': [
        'f8089a2e-da2a-430c-8949-137fdd1930a7',
        'c4770a74-5efe-4810-844b-23b330cc786b',
        '64b4c7d0-6dc4-4c1a-971c-60265c120907',
    ],
    'layout': 'grid',
    'itemsPerRow': 3,
    'maxProducts': 4,
    'showPrice': True,
    'showSku': False,
    'showBrand': False,
    'showViewAll': False,
    'viewAllText': '',
    'viewAllLink': '',
    'actionVariant': 'outline',
    'actions': [],
}

preguntas = {
    'tone': 'band',
    'eyebrow': '',
    'title': 'Preguntas frecuentes',
    'subtitle': '',
    'showContact': True,
    'items': [
        {'question': '¿Y si mi ancho no está en el rango de la cámara?',
         'answer': ('Por uno o dos milímetros sirve igual. Una mucho más '
                    'angosta queda estirada y se pincha antes; una más ancha '
                    'se dobla adentro.')},
        {'question': '¿29, 28 y 700 son lo mismo?',
         'answer': ('Usan el mismo aro, el 622, y cambia el ancho del '
                    'neumático. La excepción es el 28 x 1 1/2 de las bicis de '
                    'paseo antiguas: es aro 635.')},
        {'question': '¿Qué largo de válvula pido?',
         'answer': ('El que alcance a salir del aro para poner el bombín: 48 '
                    'mm en casi todos, y 60 mm en los aros altos de ruta.')},
        {'question': 'No se lee la medida',
         'answer': ('Mira la llanta: muchas dicen algo como 622x19, y el 622 '
                    'es el aro. Si tampoco sale, manda una foto del costado '
                    'por WhatsApp o trae la rueda al taller.')},
    ],
}

ids = [
    '5b0d4e52-3d3e-4f39-8a53-0b8f3b6a1d01',
    '5b0d4e52-3d3e-4f39-8a53-0b8f3b6a1d02',
    '5b0d4e52-3d3e-4f39-8a53-0b8f3b6a1d03',
    '5b0d4e52-3d3e-4f39-8a53-0b8f3b6a1d04',
    '5b0d4e52-3d3e-4f39-8a53-0b8f3b6a1d05',
    '5b0d4e52-3d3e-4f39-8a53-0b8f3b6a1d06',
    '5b0d4e52-3d3e-4f39-8a53-0b8f3b6a1d07',
]
tipos = [('figure', figura), ('products', buscador), ('table', medidas),
         ('table', valvulas), ('products', bombines), ('products', taller),
         ('faq', preguntas)]

blocks = [
    {'id': i, 'block_type': tipo, 'order_index': n, 'is_visible': True,
     'block_data': {**datos, 'schemaVersion': 1}}
    for n, (i, (tipo, datos)) in enumerate(zip(ids, tipos))
]
with open('scripts/website/campaigns/guia_medidas_2026_12.page.json', 'w',
          encoding='utf-8') as f:
    json.dump({'page': page, 'blocks': blocks}, f, ensure_ascii=False, indent=1)
    f.write('\n')
print(len(blocks), 'bloques;', len(page['meta_title']), 'y',
      len(page['meta_description']), 'letras para Google')
