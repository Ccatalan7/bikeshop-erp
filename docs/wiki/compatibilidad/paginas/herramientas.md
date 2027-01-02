---
titulo: Herramientas por interfaz de servicio
resumen: qué herramienta pide cada anillo, taza, rueda libre y sistema; se elige por la interfaz, no por la marca
fuentes: [park-tool, fabricantes]
k: [K30, K33]
claves_bici: []
claves_producto: [tool_kind, tool_use, tool_interface, chain_tool_speeds, remover_tool_standard, head_drive]
revisado: 2027-01-01
---

# Herramientas por interfaz de servicio

## Lo esencial

- La herramienta se elige por la **interfaz de servicio** (cuántas muescas o
  estrías, qué diámetro), no por la marca de la pieza ([K30], [K33]).
- Park Tool lo hace así: contar las muescas o estrías de la taza o el anillo y
  medir el diámetro con un pie de metro [PT].

## Anillos de cassette y Centerlock

| Interfaz | Herramienta típica |
|---|---|
| 12 estrías ~23,4 mm (Shimano, SRAM, Sun Race, Chris King, DT) | FR-5.2 |
| Piñón chico de cassette SRAM XD | FR-5.2 |
| 12 estrías ~22,8 mm (Campagnolo) | FR-11 |
| Anillo Centerlock sólo de estrías internas | FR-5.2 o equivalente que pase por la punta de la maza |
| Anillo Centerlock de muescas externas | BBT-9, BBT-69.4 o similar con espacio para encajar a fondo |

[PT]

Revisa el anillo y cuánto espacio deja el eje para la herramienta. Un anillo
interno puede servir con cierre rápido o pasante de 12 mm. En Shimano,
confirma el modelo de maza trasera en C-612. Para el anillo de ambos tipos de
estría en mazas E-THRU, Shimano indica usar las muescas externas [Fab].

## Ruedas libres

| Marca | Interfaz |
|---|---|
| Shimano, Sun Race, Sachs | 12 estrías ~23 mm |
| Falcon | 12 estrías ~23 mm, **otra herramienta** (no usar la de Shimano) |
| Suntour | 2 o 4 dientes |
| Atom, Regina, Schwinn | 20 estrías ~21,6 mm |
| BMX y una velocidad | 4 dientes ~40 mm |

[PT]

## Motor

- Roscado: por cantidad de muescas y diámetro exterior (por ejemplo 16 muescas,
  44 mm para BSA Hollowtech II) [PT].
- Press-fit: extractor y prensa por diámetro de caja (PF41, PF42, PF46) [PT].

## Frenos

- Para discos de 6 pernos, confirma la cabeza del perno antes de elegir la
  punta. La más común es Torx T25 [PT].
- Para purgar, usa un kit exclusivo para el líquido indicado en ese freno
  ([frenos-hidraulicos.md](frenos-hidraulicos.md)) [PT][Fab].
- Facing de montajes: Park DT-5.2 sirve para IS, post mount y flat mount [PT].

## Cadena

- Elige el cortacadena por cadena y **operación**. Sacar un pasador,
  instalarlo y remachar su punta requieren capacidades distintas [PT].
- El Park Tool CT-3.3 saca e instala pasadores de Campagnolo de 11, 12 y 13
  velocidades, pero no remacha la punta [PT].
- Para una unión rápida, revisa si la pinza permite abrir, cerrar o ambas
  operaciones y si admite esa unión [Taller].

## En Vinabike

- **Herramienta.** En `workshop_tool`, `tool_kind` identifica el tipo y
  `tool_interface` describe el encaje. Anota en `tool_use` la operación
  concreta, incluida la capacidad de remachar. `chain_tool_speeds` es una
  lista de velocidades. Las 107 fichas carecen de una tabla de operaciones.
- **Pieza.** La rueda libre declara `remover_tool_standard` y el perno
  `head_drive`. Confirma el encaje y el acceso en la pieza. La bici no tiene
  un campo propio para elegir herramienta.

## Fuentes

- Park Tool, «Determining Cassette / Freewheel Type», «Disc Brake Rotor Removal &
  Installation», «Bottom Bracket Identification» y [CT-3.3](../fuentes/park-tool.md).
- [Shimano y Wolf Tooth](../fuentes/fabricantes.md) detallan anillos Centerlock según la maza y el eje.
