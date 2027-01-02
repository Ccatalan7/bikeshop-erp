# Cómo decide el ERP qué comprar en AliExpress

Dueño, 2027-01-01: «lo que más me importa es la lógica detrás de la compra, cómo el ERP va a decidir cuáles
productos elegir en AliExpress (como hay tantas publicaciones por cada producto), para encontrar los mejores
precios dentro de los vendedores con suficiente buena reputación… en base a tech specs y los conceptos de
productos más allá de productos específicos… una especie de second brain que progresivamente se vuelva mejor».

Cómo se conecta la cuenta, se leen precios y se abre la compra está en `aliexpress-connection-contract.md`. Cuánto
falta de cada cosa y cuánto cabe en el mes, en `hoy-stock-y-precios.md`. Aquí está lo que va entre medio: **qué
publicación, de qué marca, cuántos paquetes, y si conviene esperar**.

## La idea

Lo que falta es un **concepto** («pastillas B01», «disco de 180»), no un producto. Antes el ERP volvía a comprar la
misma publicación de la última vez, o la misma pieza en otra tienda. Ahora compara todo lo que calza, de cualquier
marca, y elige **el carro completo** de una vez: un cupón se alcanza o no según lo que se elija en las demás cosas.

Cada capa hace sólo lo suyo, y la más barata primero:

| Capa | Qué hace | Dónde |
|---|---|---|
| Ficha de compra | Qué tiene que cumplir, qué se evita, cómo se busca. La escribe Claude una vez | `purchase_cards` |
| Opciones | Cada publicación que calza, con su variante, lo que trae, marca y calidad | `purchase_options`, `aliexpress_quotes` |
| Cuenta | Ordena las opciones de una cosa: lo que cuesta cada unidad que se va a ocupar, más su riesgo | `purchase_options_internal` |
| Óptimo | El carro entero más conveniente, con despacho compartido, cupón y presupuesto | `_shared/purchase_basket.ts` |
| Revisión | Claude mira el carro como lo miraría quien compra: variantes, precios raros, marcas, Chile | `purchase-buyer` |
| Lecciones | Lo que dijo el equipo y lo que enseñó cada compra | `purchase_lessons` |

La cuenta nunca la hace Claude. Él elige entre opciones que ya pasaron el filtro, y el código recalcula el total.

## Qué puede entrar sola al carro

- **Calza de verdad.** La variante manda sobre el título. Si falta un dato para saberlo, queda como duda y se ofrece.
- **De una marca que el taller ya vende o usa** para esa cosa, o que alguien aceptó. Una publicación sin marca sólo
  donde el taller ya vende genéricos. Una marca nueva se muestra con lo que ahorraría, y espera.
- **Con calidad suficiente** (`part_grades`; primero la nota del producto exacto y después la de la marca) y una tienda
  con historia.
- **Una publicación que cambia pierde su aprobación.** `purchase_options.shape` guarda cómo era al juzgarla; si cambia
  la variante o sus propiedades, vuelve a ser duda.

## Cuánto pesa el riesgo

`purchase_worry_internal` lo dice como parte del precio: poca nota, pocas reseñas, una tienda que no describe bien lo
que vende o una calidad menor que la de siempre la encarecen; los pedidos que ya llegaron bien la abaratan. Sobre eso se
suma lo que se deja de vender mientras llega, y se resta la mitad de lo que esa tienda suele bajar al pagar.

Las unidades que sobran no cuentan como ahorro: un paquete de cien sale barato por unidad y caro si se venden cinco al
año.

## La compra entera

- `ask_purchase_plan_internal` la pide cuando ya no queda nada por buscar: a lo más dos veces en veinte horas, y no la
  repite si nada cambió. Con menos de US$5 de crédito no la pide.
- La función recibe un encargo (`purchase_brief_internal`) con lo que falta, sus opciones, el presupuesto del mes, la
  campaña de hoy y la que viene, lo que ya se pagó y las lecciones.
- El óptimo sale siempre. Claude lo revisa con dos herramientas: `calcular`, para probar cambios, y `buscar`, con otras
  palabras, a lo más tres veces.
- **Lo que propone se valida.** Sólo opciones conocidas, paquetes justos, dentro del presupuesto. Pagar más de 5 % o
  $3.000 sobre el óptimo exige un motivo de calidad, tienda o venta. Si algo no cuadra o la API falla, queda el óptimo.
- **Esperar una campaña** conviene sólo si lo que se ahorra supera lo que se deja de vender. Lo que espera un trabajo no
  espera.
- Vale 36 horas. Vencida, el carro usa la opción más conveniente de cada cosa.

## En cuánto vuelve la plata

Dueño, 2027-01-01: «considering budgets and how we prioritize products, its rotations, how important is for working
capital». `stock_payback_internal` lo dice de cada cosa y del pedido entero, con cualquier proveedor.

- **Cuántas hay que vender** para recuperar lo que se paga (despacho y cupón incluidos, sin IVA de los dos lados), **a lo que
  se vende al mes**, contando primero lo que ya hay y lo que viene en camino: lo nuevo se vende después.
- El del pedido es el mes en que lo vendido de todas sus cosas junta lo pagado. Lo que se gasta en el trabajo sin cobrarse
  aparte (un terminal de piola) lo devuelven las demás. Si no se sabe de al menos 70 % de la plata, no se dice.
- El precio de venta es el de la marca que de verdad se trae (`stock_sale_price_internal`), no el de la que se vende siempre:
  un motor Shimano salía perdiendo porque se comparaba con el precio del económico.
- Con el mes apretado, primero va lo que espera un trabajo y después lo que más deja por peso y por mes
  (`prioridad_del_mes` en la función). Claude recibe el plazo, lo que deja cada peso y lo que se pierde al esperar.
- En el carro se dice abajo del total y, en una fila, sólo si pasa de tres meses.

## Quién manda

1. Lo que eligió una persona («Usar»).
2. El plan.
3. La más conveniente por sí sola.
4. La de siempre, si ninguna le gana por 5 % y $1.000.

Nada se compra solo: el ERP arma y una persona paga. En el carro, cada cosa cambiada lo dice bajo su nombre, y al
tocarla se ve por qué, qué más calza, qué tiene que cumplir y lo aprendido. Desde ahí se cambia («Usar»), se descarta
(«No calza», «No comprar esa marca», «No comprar en esa tienda») o se olvida una lección.

Lo que el plan deja fuera («En Chile sale menos», «No conviene traerlo») va aparte, con su motivo y fuera del total;
«Llevar» lo suma igual. Lo que se eligió entre todo lo que calza va listo, con su marca: «Por confirmar» queda sólo para lo que
tiene una duda. Una elección del plan vale mientras su precio no suba más de 5 %.

## Lo que aprende

El dueño rechazó «un manual cada vez más grande». Cada cosa aprendida va a la capa más barata que la sostiene:

- **Lo que se mide se calcula de nuevo en cada compra**, no se escribe. `purchase_results_internal` arma, de cada línea
  pagada, cuánto se cotizó y cuánto se pagó sin la parte del cupón, si se compró lo propuesto u otra cosa, cuántos días tardó
  y si llegó completa. De ahí salen solos el antecedente de cada tienda (pedidos que llegaron completos, y los que no), los
  días que de verdad demora un envío (desde tres entregas mandan sobre la promesa) y cuánto creerle a una campaña que todavía
  no se confirma.
- **Lo que se entiende lo anota Claude** al revisar la compra siguiente, con los resultados que no había visto. Una lección es un
  criterio que sirve la próxima vez y que no está en los datos: «esa variante es resina aunque el título diga otra cosa».
  Ventas, notas, precios y cupones no son lecciones: envejecen.
- **Cada lección cita su prueba** (un resultado, una opción o una búsqueda de esa corrida), y la base comprueba que exista y que
  toda cifra salga de ahí. A lo más tres cambios por compra, cinco vivas por cosa y doce generales. La que se retira queda
  guardada con su motivo y no vuelve.
- **Lo que dijo una persona no lo toca.** Si un resultado lo contradice, queda un aviso para que decida alguien.
- Una lección cambia lo que Claude propone. Nunca autoriza una compra ni salta una validación.
- `purchase_monthly_internal` dice si va mejor: cuánto se equivocó la cotización, qué parte se compró como se propuso,
  cuánto menos que lo de siempre, y cuántas piezas faltaron o no servían.

## Las formas de comprar

- **Choice.** Llega en menos días y comparte el despacho entre tiendas, gratis desde un mínimo. Lo dice la vía oficial.
  Fuera de Choice el despacho suele costar más que la pieza: es la trampa más común.
- **Cupones de campaña.** Uno por compra, con un mínimo que AliExpress mira sin IVA. Están en `aliexpress_sales`.
- **Más de una igual, Combo Ahorro, SuperOfertas y monedas** no salen en la vía oficial. Cuánto bajan se aprende de lo
  pagado: lo que cada línea bajó aparte de la parte del cupón, según cuántas iguales se llevaron y de qué tienda
  (`aliexpress_paid_internal`, `aliexpress_likely_internal`). Sirve para elegir, nunca para decir cuánto se va a pagar.
- **No se lee la página de pago.** Sus condiciones no permiten recoger su contenido en forma sistemática; se aprende de la
  vía oficial y de los pedidos ya pagados.

## Interruptores (`company_settings`)

- `purchase_concepts_mode`: sin valor no busca; `shadow` busca, compara y arma la compra sin tocar el carro; `on` la usa.
  Volver a `shadow` deja el carro como antes, al instante.
- `purchase_concepts_daily_usd`: tope diario de la búsqueda por concepto. Sin valor, US$1,50.

El gasto queda en dos tareas: `purchase_concepts` (fichas y juicios) y `purchase_plan` (la revisión). El modelo del
comprador tiene su ruta, `purchase_plan`.

## Lo que costó aprender

- Buscar por texto en todo AliExpress trae ruido. Dentro de Ciclismo (`categoryId` 200003500) aparecen cuatro veces más
  publicaciones que sirven.
- El paquete y la forma de contar no son lo mismo: una caja de quinientos terminales es **una** caja para el taller.
- Comparar precios para distintas cantidades engaña. Todo se compara para las unidades que de verdad faltan.
- El ahorro se mide contra el mismo carro con las publicaciones de siempre **y su propio cupón**. Si no, el cupón parece
  mérito de la elección.
- La primera «memoria» guardaba cifras que la base ya entregaba en cada compra. Estorbaban.
- Una factura no siempre anota los números de todos sus pedidos, y casi ninguna publicación tiene producto conocido: pieza por
  pieza, ninguna de las 32 líneas pagadas figuraba completa aunque las tres compras llegaron enteras. Si llegó todo lo de la
  factura, llegaron todos sus pedidos; sólo cuando falta algo hace falta saber qué venía en cuál.
- El mismo producto en otra tienda también es una opción: el 2027-01-02 no estaba entre las comparadas, y uno salía 35 %
  menos que el elegido. Se vio dibujando el carro con los datos de verdad antes de prenderlo.

## Pruebas

`supabase/tests/every_brand_that_fits_is_compared.sql`, `the_whole_purchase_is_decided_at_once.sql`,
`each_purchase_learns_from_the_last.sql`;
`_shared/purchase_concepts_test.ts`, `purchase_basket_test.ts`, `purchase_buyer_test.ts`, `aliexpress_search_test.ts`;
`test/widget/purchase_choice_test.dart`, `stock_cart_page_test.dart`.
