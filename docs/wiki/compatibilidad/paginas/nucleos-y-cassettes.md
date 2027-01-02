---
titulo: Núcleos, cassettes y ruedas libres
resumen: qué cassette entra en qué núcleo, separadores, rueda libre roscada y herramientas
fuentes: [sheldon-brown, park-tool, fabricantes]
k: [K04, K08, K09, K11, K54]
claves_bici: [freehubType, drivetrainConfig]
claves_producto: [hub_drive_receiver_kind, cassette_spline_standard, sprocket_count, smallest_cog_teeth, largest_cog_teeth, cogs_text, shift_technology, lockring_included, fit_note, target_rear_drive_interface, spacer_thickness_mm, freewheel_thread_standard, cog_thread_standard]
revisado: 2027-01-01
---

# Núcleos, cassettes y ruedas libres

## Lo esencial

- **Cassette o rueda libre.** Gira los piñones hacia atrás: si la ranura para la
  herramienta gira con ellos es un cassette sobre un núcleo; si no
  gira, es una rueda libre roscada en la maza [PT][K08].
- Un cassette calza en un núcleo cuando coinciden el **estriado** (la forma de
  las ranuras), el **largo del núcleo** y el **piñón más chico** que el núcleo
  admite. Revisa también el código y los separadores aprobados [Fab].
- Piñón fijo, rueda libre de una velocidad y cassette son ramas distintas
  ([K08]).

## Los núcleos que se ven en el taller

| Núcleo | Qué recibe | Notas |
|---|---|---|
| Shimano HG S | CS-HG41-7, CS-HG200-7 y CS-HG20-7 | corto de 7 [Fab] |
| Shimano HG M | 8 a 10 y MTB 11 | en 7 sólo CS-HG210-7 y CS-HG400-7. Ver excepciones de ruta abajo [Fab] |
| Shimano HG L | ruta 11 y 12 | 1,85 mm más largo que M. Otros montajes según modelo y separador [Fab] |
| Shimano HG L2 | sólo ruta 12 de Shimano | no recibe ruta 11 [Fab] |
| Shimano Microspline | MTB 12 Shimano (piñón de 10 dientes) | no recibe HG |
| SRAM XD | MTB 11 y 12 SRAM de piñón chico 10 (GX, X01, XX1), no NX ni SX | sin anillo de cierre visible |
| SRAM XDR | ruta/gravel SRAM; XD con separador de 1,85 mm | XD alargado |
| Campagnolo | 9 a 12 Campagnolo | estriado propio |
| Campagnolo N3W | 13 v y 12 v desde 2022 | admite cassettes anteriores con adaptador [Fab] |

[SB][PT][Fab][Taller]

## Doce velocidades de MTB: cuatro casos

| Cassette | Núcleo | Con qué trabaja |
|---|---|---|
| Shimano CS-M6100-12 (10–51) | Microspline | Shimano MTB 12 [Fab] |
| SRAM NX y SX (PG-1230, PG-1210; parten en 11) | **HG de 8 a 10** | Eagle anterior a T-Type, respetando el piñón máximo |
| SRAM GX, X01, XX1 (XG-1275 y superiores; parten en 10) | XD | Eagle anterior a T-Type, respetando el piñón máximo |
| SRAM T-Type | XD, salvo el **XS-1270, que va en HG de 8 a 10** | pata de cambio y cadena T-Type |

El XS-1270 parte en 10 y también se monta en HG L de ruta con un
separador de 1,85 mm [K54]. El piñón chico por sí solo no identifica
el núcleo. En cassettes de otras marcas como ZTTO y Sunshine
confirma la versión antes de ofrecerlo [Fab][K54][Taller].

## Separadores (Shimano)

| Montaje | Separador |
|---|---|
| Ruta 11 CS-HG800, CS-HG700 y CS-RS400 | directos en M, con separador de 1,85 mm en L [Fab] |
| Otros de ruta 11 de la tabla C-731 | en L, no en M ni L2 [Fab] |
| MTB 11 y 8 a 10 HG | en L se agregan 1,85 mm respecto de M [Fab] |
| Algunos de ruta 10, como CS-6700 y CS-5700 | 1 mm en M, 1 mm más 1,85 mm en L [Fab] |

- **Siete piñones.** En un núcleo de 8 a 10 (M) el cassette de 7 lleva un
  separador de **4,5 mm** detrás [SB]. El CS-HG210-7 y el CS-HG400-7 son los que
  Shimano da para M en su tabla C-731: ésos mandan según su propia ficha [Fab].
- **LINKGLIDE.** Cruza la maza y el cassette en C-649. En los montajes
  admitidos en HG L van 1,85 mm. Con algunos de 11 la pata de cambio
  puede tocar los rayos y Shimano excluye ese montaje [Fab].

## Rueda libre roscada

- La rosca común es ISO de **1,375″ × 24 TPI**. La inglesa antigua de 1,370″
  y la italiana de 35 mm también tienen 24 TPI. Comprueba el hilo de ambas
  piezas antes de apretar [SB].
- En bicis de ciudad y MTB son comunes los piñones de rosca de 5, 6 y 7.
  Para pasar a cassette hay que cambiar la maza o la rueda [SB][Taller].
- Revisa el encaje y el espacio para la herramienta. Shimano/Sun Race usan 12 estrías (~23 mm),
  Suntour 2 o 4 dientes, BMX/una velocidad 4 dientes. Park advierte no usar la
  herramienta de Falcon en una Shimano aunque se parezcan [PT].

## Herramienta del anillo de cierre

- Shimano, SRAM, Sun Race, Chris King, DT: 12 estrías, ~23,4 mm (Park FR-5.2).
  El piñón chico de un cassette XD usa la misma herramienta. Confirma que
  entre a fondo y que el eje no estorbe [PT][Taller].
- Campagnolo: 12 estrías, ~22,8 mm (otra herramienta) [PT].

## Cómo se separan los dientes

| Velocidades | Paso entre piñones (mm) | Grosor de piñón (mm) |
|---|---|---|
| 7 (Shimano HG) | 5,0 | 1,85 |
| 8 (Shimano/SRAM) | 4,8 | 1,8 |
| 9 (Shimano/SRAM) | 4,34 | 1,78 |
| 9 (Campagnolo) | 4,55 | 1,75 |
| 10 (Shimano) | 3,95 | 1,6 |

[SB] — Por eso un mando indexado de 9 no cambia bien un cassette de 10: el
paso es distinto ([cambios-y-mandos.md](cambios-y-mandos.md)).

## Trampas frecuentes

- Si sólo dice «HG», el montaje queda **sin confirmar**. Pide el código del
  cassette e identifica el cuerpo de la maza [Fab][Taller].
- El núcleo no decide la cadena. Los CS-LG400-9 y CS-LG300-9 de nueve
  admiten LINKGLIDE o HG de 11 ([cadenas.md](cadenas.md)) [Fab][K04].

## En Vinabike

- **Bici.** `freehubType` identifica el receptor trasero. En `drivetrainConfig`
  el segundo número indica cuántos piñones hay atrás.
- **Maza y rueda.** `hub_drive_receiver_kind` distingue núcleo, rueda libre,
  piñón fijo y otros montajes. Para cassette, `cassette_spline_standard`
  distingue S, M, L y L2 tanto en la maza o rueda como en el cassette.
- **Cassette y rueda libre.** `sprocket_count`, `smallest_cog_teeth` y
  `largest_cog_teeth` son números de listas. `cogs_text` guarda la secuencia
  con guiones, por ejemplo `11-13-15-17-20-23-26-34`. El cassette tiene además
  `shift_technology`, `lockring_included` y `fit_note`. En el separador
  figuran `target_rear_drive_interface` y `spacer_thickness_mm` (espesor
  elegido de una lista).
- **Rosca.** La rueda libre usa `freewheel_thread_standard` y el piñón fijo
  `cog_thread_standard`. La opción ISO de la rueda libre dice «1.37» por
  abreviación. La maza no tiene un campo para el hilo exacto de la rueda libre.
- **Qué comprueba el enlace.** S y M llegan como `shimano_hg`, L como
  `shimano_hg_road_11` y L2 no tiene traducción en ese enlace. La ficha
  permite elegir un núcleo por cassette. Otros montajes y separadores se
  verifican en la tabla del fabricante. Con rueda libre de 2 a 14 piñones el
  enlace de `freehubType` comprueba sólo el tipo de receptor, sin cotejar el hilo.
- **Motor anterior**, apagado en taller. `_assessCassetteFamilyCompatibility`,
  `_assessFreewheelFamilyCompatibility` y `_assessFixedCogFamilyCompatibility`.
- **Al reponer** (2026-12-29): cada núcleo cuenta su cassette (HG, Micro Spline, XD, ruta de
  12 v) y, de 8 a 10 v, el de 40 dientes o más va aparte. Una corona suelta para agrandar no
  es un cassette. Ver [con qué se agrupa lo que se repone](modelo-vinabike.md#con-qué-se-agrupa-lo-que-se-repone-2026-12-29).

## Fuentes

- Sheldon Brown, «Shimano Cassettes & Freehubs» (k7) y «6-speed, 7-speed, …
  11-speed?» (speeds), crib sheet «Spacing».
- Park Tool, «Determining Cassette / Freewheel Type» y «Cassette Removal and
  Installation».
- Shimano C-731, C-649 y especificaciones 2026–2027 v031, pp. 58, 200 y 202–203.
- SRAM XS-1270 y tablas de núcleos Eagle [K54].
- Sheldon Brown, tabla de roscas de rueda libre.
