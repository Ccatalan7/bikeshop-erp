---
titulo: Cómo se juzga una compatibilidad
resumen: el método de un mecánico experto antes de decir «calza»; vale para todas las demás páginas
fuentes: [sheldon-brown, park-tool, bike-matrix, fabricantes]
k: [K01, K03, K07, K08, K09, K18, K31, K32, K34, K36, K44, K47, K51]
claves_bici: [bikeType]
claves_producto: []
revisado: 2027-01-01
---

# Cómo se juzga una compatibilidad

## Lo esencial

- Para saber si dos piezas calzan, identifica **dónde y cómo se unen**.
  Por ejemplo, el motor debe calzar con la caja del cuadro y también con
  el volante. Comprueba esas dos uniones por separado [K18].
- Comprueba **cada unión** con las piezas que van a quedar instaladas. En un
  cassette, contrasta el código con el estriado, el largo útil del núcleo y
  los separadores que pide. Contar los piñones no identifica el núcleo [K08][Fab].
- **Identifica el modelo y la versión.** Una medida orienta la búsqueda sin
  identificar por sí sola un producto. Para confirmar el montaje revisa las
  piezas que van a trabajar juntas [Taller].
- **El alcance manda.** La guía general (Sheldon Brown, Park Tool) explica qué
  comparar; la tabla del fabricante de ese modelo y revisión certifica qué
  combinaciones aprueba; una medición describe sólo el ejemplar medido. No se
  convierten una en otra ([K07], [K36], [K44]).
- **Posible no es aprobado.** Muchas cosas funcionan «a martillazos». Bike
  Matrix lo dice así: no recomiendan una combinación salvo que nueve de cada
  diez mecánicos la respalden [BM]. Lo que sólo funciona con
  trucos no se ofrece como compatible ([K07], [K31]).

## Los cinco veredictos

| Veredicto | Cuándo | Ejemplo |
|---|---|---|
| **Compatible** | todas las interfaces que importan coinciden y nada lo contradice | CS-HG700 de 11 directo en núcleo HG M [Fab] |
| **Compatible con condiciones** | calza con una pieza o paso adicional explícito | CS-HG700 de 11 en HG L con separador de 1,85 mm [Fab] |
| **Incompatible** | una contradicción demostrada para ese montaje | neumático 559 y llanta 622 verificados, se conserva la llanta |
| **Sin confirmar** | falta un dato; no hay contradicción | la bici no tiene registrado el núcleo |
| **En conflicto** | dos fuentes aplicables se contradicen | dos medidas verificadas distintas para la misma variante y posición |

## Reglas que se repiten en todo el wiki

1. **Los adaptadores son direccionales.** Para un disco de 6 pernos en maza
   Centerlock comprueba el adaptador, el modelo y el diámetro del disco. La
   misma pieza no sirve en sentido inverso [PT][Fab][K09][K47].
2. **Una condición es parte del veredicto**, no un detalle. Un separador, unas
   lainas o un adaptador se nombran; si falta, la venta queda incompleta.
3. **Respeta las opciones y sus condiciones.** Un motor puede admitir cajas de
   68 y 73 mm. Revisa el montaje y los separadores para el ancho elegido [K34].
4. **Un dato dimensional necesita pieza, variante y significado.** «29 mm» no
   dice nada sin «ancho interior de llanta, variante X» ([K51]).
5. **No hay bandas universales.** No se deduce la velocidad de una cadena por su
   ancho ni el modelo de un neumático por su medida ([K03], [K32]).
6. **Lo desconocido se pregunta.** Ante la duda se mide la pieza vieja o se pide
   la bici; nunca se completa con un supuesto silencioso.

## Trampas frecuentes

- Igualar nombres comerciales: «26 pulgadas» son al menos cuatro diámetros
  distintos ([ruedas-y-neumaticos.md](ruedas-y-neumaticos.md)).
- Dar por buena cualquier cadena de 12. Comprueba el perfil y la plataforma
  que exige el modelo del piñón [PT][Fab][K01].
- Tratar la cantidad de piñones como «velocidades de la bici»: 3×8 no es una
  bici de 24 compatible con cosas de 24 ([K01]).

## En Vinabike

- El tipo de bici (`bikeType`) orienta la búsqueda. El cálculo por familia
  (§6 del Master Schema) distingue los cinco veredictos y ordena opciones
  para el diagnóstico cuando se habilita la familia. No detiene el trabajo.
- `BikeProductCompatibilityService` es el motor anterior de la app. Sus tres
  estados (*Compatible*, *Revisar* y *No compatible*) no rigen el cierre.
  Ver [el mapa de la bici y las piezas](modelo-vinabike.md).
- En `spec_definitions`, el `form_contract` y las funciones `spec_*_internal_v1`
  se validan opciones, condiciones y filas. Un valor permitido en una ficha
  todavía requiere comprobar su unión con la otra pieza.
- Bike Matrix usa `compatible`, `warning`, `incompatible` y `unavailable` [BM].

## Fuentes

- [Shimano C-731](../fuentes/fabricantes.md), notas 3 y 4 sobre CS-HG700.
- Sheldon Brown, artículos citados en cada página ([fuentes/sheldon-brown.md](../fuentes/sheldon-brown.md)).
- Park Tool, Repair Help ([fuentes/park-tool.md](../fuentes/park-tool.md)).
- Bike Matrix, blog «Anything is compatible if you use a hammer… not!» y
  documentación del SDK ([fuentes/bike-matrix.md](../fuentes/bike-matrix.md)).
