---
titulo: Pata de cambio, mandos y tiro de piola
resumen: cómo elegir el mando y la pata de cambio por tiro de piola, capacidad, piñón máximo y montaje
fuentes: [sheldon-brown, park-tool, bike-matrix, fabricantes]
k: [K05, K10, K13, K49]
claves_bici: [drivetrainSpeeds, drivetrainConfig, drivetrainPlatform, drivetrainPlatformFamily, shiftActuationFamily, largestCogTeeth, rearLargestCogTeeth]
claves_producto: [shifter_position, shifter_indexed_positions, shifter_front_positions, shifter_actuation_mode, handlebar_clamp_mm, shift_actuation_family, drivetrain_speeds, front_chainring_count, rear_derailleur_max_teeth, rear_derailleur_total_capacity_teeth, derailleur_cage_length, derailleur_clutch, rear_derailleur_mount_type, fits_models, kit_contents]
revisado: 2027-01-01
---

# Pata de cambio, mandos y tiro de piola

## Lo esencial

Un cambio indexado funciona cuando **tres cosas** calzan entre sí [SB]:

1. **Cuánta piola tira el mando por clic.**
2. **Cuánto se mueve la pata de cambio por milímetro de piola** (relación de
   accionamiento).
3. **Paso entre piñones** del cassette ([nucleos-y-cassettes.md](nucleos-y-cassettes.md)).

En un mando **indexado**, verifica las posiciones y la familia de tiro.
En uno de **fricción**, prueba que tenga recorrido para cubrir todos los
piñones, que el esfuerzo sea manejable y que mantenga la marcha [SB][Taller][Fab].

## Familias de tiro

| Familia | Ejemplo | Qué revisar |
|---|---|---|
| Shimano SIS clásica | MTB de 6 a 9 | confirma la serie antes de cruzar con ruta o con CUES [SB][Fab] |
| Shimano Dyna-Sys | MTB 10 | mando y pata de cambio Dyna-Sys de 10 [SB] |
| Shimano ruta 11 | 5800, 6800, 9000, R7000 | Tiagra 4700 de 10 comparte familia de tiro, pero conserva las 10 posiciones [Fab][Taller] |
| Shimano MTB 11 / 12 | distintas generaciones | confirma el conjunto en la tabla de la serie [Fab] |
| SRAM 1:1 | X4 RD-X4-A1 | busca mando 1:1 de la cantidad de piñones correcta [Fab] |
| SRAM Exact Actuation | GX 2×10 RD-GX-T21-A1 | no se deduce de la etiqueta 1:1 [Fab] |
| SRAM X-Actuation | Eagle mecánico anterior a Transmission | no sirve el mando para T-Type mecánico [Fab] |
| SRAM T-Type mecánico | Eagle 70 y 90 Transmission | requiere mando T-Type de piola [Fab] |
| Electrónicos | Di2, AXS | comprueba sistema, generación y firmware [Fab] |

En Campagnolo de 11 el paso puede variar dentro del mismo cassette.
Contar once piñones no garantiza el cruce entre marcas [SB]. Las poleas
adaptadoras como Jtek ShiftMate cambian la relación para combinaciones
específicas [SB].

## Capacidad y piñón máximo

- **Capacidad total** = (plato grande − plato chico) + (piñón grande − piñón
  chico). Debe ser menor o igual a la capacidad de la pata de cambio [Taller][Fab].
  El TZ50 tiene capacidad de 34 y sube sólo hasta un piñón de 28. El TX35 llega a 34 [Fab].
- **Piñón máximo** es el más grande que admite esa pata de cambio. Revisa
  el límite del modelo para la cantidad de platos que lleva la bici [BM][Fab].
- **Largo de jaula** (corta, media, larga). Confirma la capacidad en dientes
  de esa versión antes de elegir [K10].
- El tornillo **B** ajusta la distancia polea–piñón; no corrige un piñón fuera de
  capacidad [PT].

## Montaje

- **Postiza.** Verifica si la pata de cambio se aperna a la postiza del
  cuadro o trae su propia uña ([patillas-y-montajes.md](patillas-y-montajes.md)) [Taller].
- **Direct mount** de Shimano y **UDH** de SRAM son interfaces distintas; SRAM
  Transmission (T-Type) se monta **sólo** en cuadros UDH, sin postiza ([K05],
  [K13]).

## Trampas frecuentes

- Combinar un mando Dyna-Sys de 10 con una pata de cambio SIS clásica de 9.
  El tiro por clic no corresponde [SB].
- Contar los clics del mando y creer que basta: el paso del cassette también
  cuenta.
- Mando combinado (freno + cambio): la ficha distingue la pieza, la salida y a
  qué lado va ([K49]).

## En Vinabike

- **Bici.** `drivetrainConfig` separa platos y piñones. `drivetrainSpeeds` son
  las marchas totales. Revisa `drivetrainPlatform`, `drivetrainPlatformFamily`
  y `shiftActuationFamily`. `largestCogTeeth` o `rearLargestCogTeeth` indica
  el piñón mayor instalado.
- **Mando.** `shifter_position` indica el lado. `shifter_indexed_positions`
  es un número de la lista de piñones y `shifter_front_positions` indica
  los platos. El mando suelto incluye `shifter_actuation_mode`. Tanto éste
  como el combinado guardan `handlebar_clamp_mm` y `shift_actuation_family`.
- **Pata de cambio.** `drivetrain_speeds` y `front_chainring_count` son
  listas de piñones y platos admitidos. `rear_derailleur_max_teeth` es un
  número de lista para el piñón mayor. La capacidad total va aparte en
  `rear_derailleur_total_capacity_teeth`. Revisa `derailleur_cage_length`,
  `derailleur_clutch` y `rear_derailleur_mount_type`.
- **Límites.** `shift_actuation_family` no tiene opción específica para
  SRAM 1:1. Sin familia exacta revisa `fits_models` y la ficha del fabricante.
  La etiqueta de fricción tampoco garantiza el recorrido.
- **Motor anterior**, apagado en taller. `_assessShifterFamilyCompatibility`,
  `_assessRearDerailleurFamilyCompatibility` y `_assessDrivetrainKitCompatibility`.
  En el kit de transmisión, `kit_contents` describe lo incluido. Confirma
  el sistema y los piñones en `shift_actuation_family` y `drivetrain_speeds`.
- **Al reponer** (2026-12-29): en 6 y 7 v se separa el de uña («con pata»)
  del que se aperna a la postiza. Los que suben hasta 28 dientes van con
  los que llegan a 34. Ojo, 34 de **capacidad total** no es un piñón de 34. Ver
  [con qué se agrupa lo que se repone](modelo-vinabike.md#con-qué-se-agrupa-lo-que-se-repone-2026-12-29).

## Fuentes

- Sheldon Brown, «Mixing Brands of Shifters, Rear Derailers and Cassettes»,
  tablas de separación de piñones y de poleas adaptadoras.
- Park Tool, «How A Rear Derailleur Works», «Rear Derailleur Adjustment».
- Bike Matrix, «Anything is compatible if you use a hammer… not!».
- SRAM X4, GX 2×10 y mandos Eagle 70 y 90.
- Rivendell, pruebas de mandos de fricción.
