---
titulo: Cámaras y válvulas
resumen: qué cámara va en qué neumático, tipos de válvula, agujero de la llanta y largo de válvula
fuentes: [sheldon-brown, park-tool]
k: [K14, K15]
claves_bici: [valveType, frontTireBsdMm, rearTireBsdMm]
claves_producto: [tube_fit_rows, tube_width_min_mm, tube_width_max_mm, valve_type, valve_standard, valve_length_mm, valve_length_mm_value, rim_valve_bore_mm, valve_base_shape, valve_core_removable, tube_has_sealant]
revisado: 2026-12-22
---

# Cámaras y válvulas

## Lo esencial

- Una cámara sirve para **un diámetro (BSD) y un rango de anchos**. Elige por el
  BSD del neumático y que su ancho caiga dentro del rango de la cámara [PT].
- Por excepción, una cámara de 630 (27") sirve en un neumático 622 (700C):
  la diferencia es chica y la goma estira [PT][SB]. No se generaliza a otros saltos.
- **El rango no es un filo.** Una cámara algo más angosta que el neumático se estira y
  sirve, a costa de quedar más delgada: más pinchazos, y si es mucho, se corta. Adelante
  se evita, porque una pérdida de golpe ahí bota [SB][PT]. Una más ancha que el neumático
  no deja asentar el talón o se dobla adentro [SB][PT]. Ninguna de las dos da un número;
  en el taller se han puesto 3 y 4 mm bajo el ancho del neumático (PG-00477, PG-00547).
- La válvula debe calzar con el **agujero de la llanta** y ser **más larga que
  el alto de la llanta** para poder inflar [PT].

## Tipos de válvula

| Válvula | Diámetro del vástago | Agujero de llanta | Notas |
|---|---|---|---|
| Presta (francesa, «fina») | ~6 mm | ~6,5 mm | ruta, MTB media y alta; tuerca de cierre |
| Schrader (americana, «de auto») | ~8 mm | ~8,5 mm | bicis de paseo, infantiles, BMX |
| Dunlop / Woods | cuerpo ancho, se infla como Presta | agujero de Schrader | bicis holandesas y asiáticas |

[PT][SB] — Una llanta de aluminio con agujero Presta se puede agrandar a 8,5 mm
(broca 11/32") para Schrader; al revés se usa un buje reductor [PT]. En llantas
de carbono no se taladra [Taller].

## Largo de válvula

- Llanta baja: 32–40 mm bastan. Perfil medio (30–45 mm de alto): 60 mm. Perfiles
  altos: 80 mm o extensor [PT][Taller].
- Válvula tubeless: además del largo, la **forma de la base** (redonda, cónica)
  debe calzar con el canal de la llanta para sellar [PT][Taller].

## Trampas frecuentes

- Vender la cámara por «27.5 × 2.1» sin confirmar que el rango de la cámara
  cubre el ancho real del neumático.
- Una Presta en un agujero de Schrader sin buje: la válvula se mueve, se corta
  la base y la cámara se pierde [Taller].
- Cámaras con sellante en tubeless: no son lo mismo (una cámara con líquido
  sigue siendo cámara).

## En Vinabike

- **Bici:** `valveType` (familia de válvula) y los BSD de neumático por rueda.
- **Producto:** `tube_fit_rows` (filas de BSD y anchos mínimo/máximo; la tienda
  las muestra como «26" · 1.95" a 2.125"»), `tube_width_min_mm`/`max_mm`,
  `valve_type`/`valve_standard`, `valve_length_mm`, `rim_valve_bore_mm`,
  `valve_base_shape`, `valve_core_removable`, `tube_has_sealant`.
- **El ancho que suele llevar cada aro** en lo que ha puesto el taller (2026-12-22): 29, de 56 y
  57 mm; 27,5, de 53 a 57; 26, de 44 a 60; 700C, de 25 a 38 (`fit_tire_widths_internal`). Sirve
  para descartar la de ruta en una de montaña; nunca para dar una por buena.
- **Cuándo hay que cambiarla** (2026-12-22): «Pinchado» en el Diagnóstico rápido, o «Estado de la
  cámara» en la hoja (`tube_condition` de esa rueda), pide la cámara (`tube:tubes`). Ofrece primero
  las de su aro que hay en la bodega, por nombre; elige una persona.
- **Motor nuevo, en silencio** (`fit_tube_internal`, 20261223060000): diámetro y ancho en una
  misma fila, válvula y largo. Hasta 5 mm sobre el rango o 3 bajo él no dice que no: queda por
  confirmar. Con los trabajos de un año (95 cámaras puestas): con sólo el aro no distingue la
  elegida de otras 57; con el ancho del neumático, de 14. El dato que falta es ése, y está
  escrito en el costado.
- **Motor anterior:** `_assessTubeFamilyCompatibility`, `_assessTubelessValveFamilyCompatibility`
  y `_assessTubelessConsumableFamilyCompatibility`.
- **Inventario del asistente** (`assistant_search_inventory_v8`, 2026-12-19).
  Para 700 × 28 o 28-622 busca una misma fila de `tube_fit_rows` con BSD 622
  y un intervalo que incluya 28 mm. Si se pide válvula, contrasta
  `valve_standard` y el largo numérico `valve_length_mm_value` cuando se
  especifica. La ficha vigente prevalece sobre un nombre contradictorio.
  Una medida que depende del rótulo se distingue de una confirmada por ficha.
  A falta de medida suficiente queda por comprobar. El ancho por sí solo
  tampoco determina la válvula [PT].
- La tienda publica como dato deducido (`inferred`) que una cámara es de butilo
  y sin líquido cuando el nombre no dice otra cosa (229 datos, 2026-10-01).

## Fuentes

- Park Tool, «Tire, Wheel and Inner Tube Fit Standards».
- Sheldon Brown, «Inner Tubes», glosario y «Tire Sizing Systems».
