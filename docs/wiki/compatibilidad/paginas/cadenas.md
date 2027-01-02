---
titulo: Cadenas y uniones
resumen: anchos por velocidad, qué cadena sirve en qué transmisión, uniones rápidas y desgaste
fuentes: [sheldon-brown, park-tool, bike-matrix, fabricantes]
k: [K01, K02, K03, K04, K05, K06, K37, K54]
claves_bici: [drivetrainSpeeds, drivetrainConfig, chainWidthFamily, drivetrainPlatform]
claves_producto: [chain_speeds, chain_profile_family, chain_width_family, chain_outer_width_mm, link_count, fits_models, chain_directional, chain_ebike_rated, quick_link_included, chain_connector_type, chain_link_reusable, chain_connector_directional]
revisado: 2027-01-01
---

# Cadenas y uniones

## Lo esencial

- En las transmisiones corrientes el paso es **½″** (12,7 mm entre
  pasadores). El ancho interior debe admitir los dientes del plato y del
  piñón. El exterior debe dejar pasar la cadena entre piñones [PT][SB].
- Con un solo piñón revisa si usa **1/8″ o 3/32″**. Algunas BMX de estilo
  libre usan **3/16″** [PT].
- Con pata de cambio cuenta los **piñones de atrás** y confirma qué cadena
  pide el modelo de transmisión [K01][Fab].

## Ancho exterior por velocidades

| Piñones atrás | Ancho exterior aprox. |
|---|---|
| 6, 7, 8 | 7 mm (7,1–7,3) |
| 9 | 6,5–7 mm |
| 10 | 6 mm |
| 11 | 5,5 mm |
| 12 | 5,3 mm |

Son medidas de referencia. No deduzcas la velocidad de una cadena por su
ancho [PT][K03][K37].

## Qué se puede mezclar

- De 4 a 8 piñones se usa la misma cadena de 3/32″ [SB][Taller]. Una un paso
  más angosta también sirve (una de 9 en un 8), aunque cambie menos suave; una
  más ancha roza los piñones vecinos [SB].
- El SRAM XG-795 tiene siete piñones y pide **Powerchain de 11** [Fab].
- Que una cadena declare «compatible con Shimano, SRAM y Campagnolo» depende del
  modelo y del mercado: la KMC X8 en Europa y en EE. UU. declaran cosas distintas
  ([K02]).
- **Doce velocidades.** Confirma el sistema antes de mezclar Shimano HG+,
  SRAM Eagle, Flattop de ruta o T-Type. SRAM no aprueba una cadena T-Type
  en un grupo Eagle anterior a Transmission [PT][BM][K05][K54].
- Los Shimano LINKGLIDE CS-LG400-9 y CS-LG300-9 tienen nueve piñones y
  admiten cadena **LINKGLIDE o HG de 11** [K04][Fab].
- La **KMC HV408** (½″ × 3/32″, la caja dice «6 speed») va en 6, 7 y 8 piñones:
  el taller la pone hace años en todas, sin problemas [Taller]. No se objeta.

## Uniones

- La unión rápida es **otra pieza con su compatibilidad**: va por velocidad y a
  veces por marca y modelo ([K06]).
- Para cerrar una cadena Shimano, verifica si ese modelo pide pasador especial
  de un uso o unión rápida y elige su referencia [SB][K06].
- Respeta el uso que indica el fabricante. Por ejemplo, SRAM PowerLock de 10
  es de un solo uso. Para una PowerLink reutilizable confirma la cadena que
  admite esa versión [SB][K06].
- En una cadena **direccional** respeta el sentido y la cara de montaje que
  indica su manual. Revisa por separado el sentido de la unión [Fab][Taller].

## Largo y desgaste

- Con piñón grande de 42 dientes o más (1×), el método de largo agrega eslabones
  [PT].
- Desgaste: cambiar con el medidor en 0,5 % (11-12 velocidades) o 0,75 % (hasta
  10); una cadena gastada se come el cassette y los platos [PT][Taller].

## Trampas frecuentes

- Cerrar una Shimano de 11 con un pasador de 10 o una unión de otra velocidad.
- Pedir cadena «de 24» para una bici 3×8. Tiene ocho piñones atrás [K01].
- Tratar 11/128" como universal de 9 a 11 ([K03]).

## En Vinabike

- KMC HV408, medición del 2026-12-14. De 100 trabajos en un año, 2 volvieron
  dentro de 90 días por algo de cambios o cadena.

- **Bici.** En `drivetrainConfig` el segundo número indica los piñones
  (7 en una 3×7). `drivetrainSpeeds` indica marchas totales (21).
  `chainWidthFamily` guarda el ancho nominal y `drivetrainPlatform` el sistema.
- **Cadena.** `chain_speeds` y `chain_profile_family` admiten varias opciones.
  Los perfiles incluyen Shimano HG+, LINKGLIDE/CUES, SRAM Eagle, Flattop
  y T-Type. `chain_width_family` es el ancho nominal. `chain_outer_width_mm`
  y `link_count` son números elegidos de listas. Revisa `fits_models`,
  `chain_directional`, `chain_ebike_rated` y `quick_link_included`. Este último
  indica si trae unión, sin especificar el modelo.
- **Unión.** `chain_speeds` admite varias opciones. Revisa también
  `chain_width_family`, `chain_connector_type`, `fits_models`,
  `chain_link_reusable` y `chain_connector_directional`.
- **Al ordenar repuestos**, `fit_chain_internal` agrupa de 4 a 8 piñones.
  Se da prioridad a la cadena que declara justo los piñones de la bici.
  Desde 12 se pide además el sistema si el conteo no descarta la cadena.
  La regla no coteja los perfiles ni resuelve por sí sola casos como
  LINKGLIDE o XG-795: ahí manda el modelo.
- **Motor anterior**, apagado en taller. `_assessChainFamilyCompatibility`
  y `_assessChainLinkFamilyCompatibility`.

## Fuentes

- Park Tool, «Chain Compatibility» y «Chain Length Sizing».
- Sheldon Brown, «Chains» y «6-speed … 11-speed?».
- Bike Matrix, «Anything is compatible if you use a hammer… not!».
- [SRAM XG-795 y Shimano](../fuentes/fabricantes.md), especificaciones 2026–2027 v031, p. 200,
  y catálogo de bicicletas eléctricas 2026, p. 105.
