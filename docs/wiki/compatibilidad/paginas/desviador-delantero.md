---
titulo: Desviador delantero
resumen: abrazadera, montaje, sentido de giro y tiro, platos y velocidades
fuentes: [sheldon-brown, fabricantes]
k: [K10, K13]
claves_bici: [drivetrainConfig, drivetrainSpeeds]
claves_producto: [front_derailleur_mount_type, front_derailleur_tube_mm, front_derailleur_swing, front_derailleur_cable_pull, fit_note, front_chainring_count, drivetrain_speeds, shift_actuation_family, top_chainring_max_teeth]
revisado: 2027-01-01
---

# Desviador delantero

## Lo esencial

Un desviador calza cuando coinciden:

1. **Montaje** por abrazadera, soporte *braze-on*, *direct mount* o
   E-type. En E-type confirma si necesita la placa del motor [Taller][Fab].
2. **Movimiento y entrada de la piola.** Revisa por separado el giro
   (*top swing*, *down swing*, *side swing*) y si la piola llega por arriba,
   por abajo o por delante. El doble tiro admite arriba y abajo [Fab][Taller].
   El Shimano FD-U4000-E es E-type sin placa del motor y recibe la piola desde adelante [Fab].
3. **Platos**: cantidad (2 o 3), plato grande máximo y diferencia entre platos
   que admite [Fab].
4. **Velocidades y mando.** Comprueba las posiciones del mando delantero,
   el tiro y los piñones para los que está hecho el conjunto [Fab].
5. **Línea de cadena.** La del volante debe estar entre las que admite
   el desviador en ese montaje [SB][Fab].

## Abrazaderas

Mide el diámetro exterior del tubo del asiento donde aprieta la abrazadera.
Lo común es 28,6, 31,8 o 34,9 mm. Una abrazadera de 34,9 puede servir para
31,8 o 28,6 con el casquillo indicado [Taller]. El SRAM X9 de abrazadera
alta también tiene una versión de 38,2 mm [Fab].

## Trampas frecuentes

- Pedir «el desviador de 31,8» sin indicar giro ni entrada de piola [Taller].
- Dar por hecho que un desviador de triple sirve para dos platos. Verifica
  la jaula y las combinaciones que admite el fabricante [Fab].

## En Vinabike

- **Bici.** `drivetrainConfig` indica platos y piñones. `drivetrainSpeeds`
  son las marchas totales. Falta el diámetro exterior del tubo en el punto
  donde aprieta el desviador.
- **Desviador.** `front_derailleur_mount_type` indica el montaje. Con
  abrazadera, `front_derailleur_tube_mm` admite varios diámetros.
  `front_derailleur_swing` describe el movimiento y
  `front_derailleur_cable_pull` la entrada de piola. La lista de tiro no
  incluye la entrada frontal. Detállala en `fit_note`, igual que la placa
  en E-type.
- **Transmisión.** `front_chainring_count` y `drivetrain_speeds` son listas
  de platos y piñones admitidos. Confirma la pareja exacta. Compara
  `shift_actuation_family` con el mando y `top_chainring_max_teeth` con el
  plato grande. Ese máximo se elige de una lista de números.
- **Motor anterior**, apagado en taller. `_assessFrontDerailleurFamilyCompatibility`.
- **Al reponer** (2026-12-29): se cuenta por abrazadera (28,6, 31,8 o 34,9) y por dónde llega
  la piola. El de tiro doble se cuenta con los de tiro por arriba. El que trae reducciones, por
  31,8, que es la que más se pide. Ver [con qué se agrupa lo que se repone](modelo-vinabike.md#con-qué-se-agrupa-lo-que-se-repone-2026-12-29).

## Fuentes

- Sheldon Brown, crib sheet «Bottom Brackets, Threaded» (línea de cadena).
- Shimano, especificaciones 2026–2027 v031, p. 186, y SRAM FD-X9-HC-A1.
