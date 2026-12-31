# Contar la bodega

Cómo se comprueba que lo que dice el ERP está en el estante, desde el
2026-12-17. La base es `20261218014700_counting_what_is_there.sql` (y
`20261218014800`, dónde va en «Hoy»); la pantalla está en
`canonical-ui-surfaces.md` («Contar la bodega»).

## Por qué

La ficha de un producto decía tener cosas que no estaban, y por eso nadie las
pedía: el comprador (`20261216190000`) las daba por cubiertas. Había tres causas
y ninguna se arregla sola.

1. **Corregir una factura de compra revivía lo vendido.** Deshacerla topaba el
   stock en cero y volver a ingresarla lo sumaba entero. Cerrado en
   `20261218014500`: la resta se hace completa, y si queda bajo cero se ve.
   Anular una recepción se negaba en vez de topar, y como un repuesto se vende el
   mismo día, casi ninguna se podía anular. Desde `20261231203000` sale todo lo que
   entró, de donde está hoy. Por eso la mercadería puede salir antes que la compra: con
   una recepción vigente no vuelve a borrador
   (`docs/inventory-accounting/purchase-receiving-credit-notes-standard.md`).
2. **Se vende una marca y se anota otra.** Una ficha queda bajo cero y otra dice
   tener lo que ya salió. La suma de las dos está bien; cada una está mal.
3. **Salió sin anotarse**: se usó en el taller, se perdió, se regaló.

Igualar la contabilidad a la ficha no arregla nada de esto. El 2026-12-12 se
regularizó la cuenta Inventarios contra las fichas (R-73) y con eso las unidades
que no existían quedaron por buenas: **una diferencia se explica antes de
igualarla**. Lo único que prueba la ficha es contar.

Es normal que esté mal: en [370.000 registros de 37 tiendas de una misma
cadena](https://econpapers.repec.org/RePEc:inm:ormnsc:v:54:y:2008:i:4:p:627-641)
(DeHoratius y Raman, 2008) el 65 % no calzaba, y calzaba más donde se contaba
más seguido. Y cuesta más de lo que parece: lo que el sistema no ve que falta
[no se repone](https://dspace.mit.edu/handle/1721.1/36193?show=full) (Kang, MIT,
2004), y lo que se deja de vender puede valer más que lo perdido.

## De a un grupo

Contar todo de una vez no se hace nunca. Un grupo es lo que está junto en el
estante (`stock_count_items_internal`):

- una **necesidad** del comprador con todas sus marcas («Cámara 26, válvula
  auto»), que es justo donde una marca se anota por otra;
- o la **categoría**, si el producto no tiene necesidad.

No entran servicios, juegos, insumos del taller, herramientas ni lo que se mira a
ojo (`stock_needs.by_eye`). Lo que figura en cero y se movió en 90 días se cuenta
igual. El resto de lo agotado va aparte y cerrado, «Sin stock en el ERP», por si
aparece.

El orden (`stock_count_groups_internal`):

1. uso diario con algo que no puede ser cierto;
2. lo demás dudoso, por lo que vale;
3. uso diario que nadie cuenta hace 60 días;
4. lo que vale y nadie cuenta hace un año.

**Dudoso** es bajo cero, o con stock y fuera de la tienda sin que nadie lo haya
contado en 180 días: cuando el equipo no encuentra algo, lo saca de la web.
Desde el 2026-12-20 (`20261220141000`) también lo es lo que se compró por paquete y
entró como una unidad, mientras nadie lo cuente después de esa compra: dos
publicaciones decían «4 pares» y entró un par por paquete, y una de las dos quedó
bajo cero al venderse. El asistente avisa «hay una ficha bajo cero, conviene contar
antes de pedir» en vez de proponer sólo la compra. Y desde `20261231610000`, lo que
alguien buscó para sacarle la foto y marcó «No está»
([fotos de la tienda](fotos-de-la-tienda.md)). Nada se ajusta sin contar.

«Hoy» ofrece uno por día (`agent_today_counts_internal`), en «Con calma», después
de la caja: esa parte muestra tres filas y guarda el resto, así que más abajo no se
ve. Se apaga con `company_settings.stock_count_daily = off`.

## Guardar

`stock_count_save_v1(p_group, p_counts, p_operation_key)`:

- **Se guarda lo que se escribió**, aunque sea medio grupo.
- **Quien cuenta no ve lo que decía la ficha.** Aparece después, o antes si el
  número está tan lejos que puede ser un dedo de más: ahí pide un segundo toque.
- **Lo contado viaja con lo que decía la ficha al abrir.** Si entretanto se vendió
  o llegó, ese número ya no dice nada: no se guarda y se cuenta de nuevo.
- **Lo que es de un trabajo abierto no se descuenta dos veces**
  (`stock_count_jobs_internal`). La ficha resta una pieza al facturar, no al
  ponerla. Entonces la que ya está en la bici sin factura falta en el estante, y la
  facturada que sigue ahí sobra. Cuando la diferencia calza con uno de esos
  trabajos, la pantalla lo propone («1 ya en la bici de Ana») y un toque lo
  confirma o lo saca. Sólo pregunta si hay diferencia. `stock_counts.apart` guarda
  cuánto fue.
- **El mismo envío dos veces no cuenta dos veces** (`stock_counts_once`). Si la
  respuesta se pierde, repetir contesta lo mismo; si antes de repetir se corrigió
  un número, cambia sólo ése.
- Cada diferencia deja su ajuste con motivo `count`, su movimiento y su asiento
  (`private.apply_inventory_stock_adjustment_v1`): lo que falta a 6198, lo que
  sobra a 4203. Es el mismo camino que un ajuste a mano.
- **Queda anotado también lo que estaba bien** (`stock_counts`): quién, cuándo,
  cuánto decía y cuánto había. Es lo que permite no volver a pedirlo.
- Lo que estaba y no se vendía en la web vuelve, si tiene foto y un precio sobre
  su costo, y si quien cuenta puede cambiar la tienda. Lo que se dejó afuera a
  propósito (`not_for_web`) no se toca.
- Una ficha que se archivó mientras contaban no detiene a las demás.
- **Contar menos de lo apartado se escribe igual** (`20261223380000`, desde el
  2026-12-23; antes se rechazaba, con todas las demás filas). Vale para cualquier
  ajuste que cuenta un hecho: conteo, merma, daño o robo. Lo que los pedidos web
  tenían apartado y ya no existe se suelta, el último primero, y el pedido que
  estaba confirmado vuelve a «Hoy»; lo apartado por un trabajo queda. Vender en el
  mesón o usar en el taller lo de otro sigue protegido
  (`guard_product_reserved_inventory_balance`).

`stock_counts` se lee con RLS y sólo la escribe ese comando.

## Trampas

- **En «Hoy», los datos de una fila se juntan con `key`, `kind`, `group` y
  `audience` en un mismo objeto** (`agent_today_v1`). Un dato propio llamado
  `group` tapa la parte del día y la app bota la fila sin avisar. Por eso el
  grupo viaja como `shelf`. Una fuente nueva de «Hoy» se prueba por
  `agent_today_v1`, no sólo por su función.
- Los planes de `products` estiman una fila por los `coalesce` del filtro, y un
  `join` con una lista agrupada se repite por cada producto: 145 ms contra 16 ms
  con `not exists` por producto.

Pruebas: `supabase/tests/counting_what_is_there.sql`,
`supabase/tests/editing_a_purchase_keeps_the_stock_true.sql`,
`test/unit/stock_count_test.dart`, `test/widget/stock_count_page_test.dart`.
