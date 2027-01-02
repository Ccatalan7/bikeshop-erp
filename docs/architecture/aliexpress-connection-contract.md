# AliExpress por la vía oficial

La cuenta con que el taller compra en AliExpress, autorizada para que el ERP lea
precios, stock, envío y pedidos sin abrir páginas, y para que lo comprado entre solo.
Desde el 2026-12-28 (`20261228070000` a `20261228100000`, `20261228140000`,
`20261228150000`, `20261228210000` a `20261228230000`, `20261229080000` a
`20261229140000`, `20261231238000` y `20261231239000`).

## Lo que no se mueve

- **La contraseña no pasa por el ERP.** Se escribe en AliExpress, que devuelve dos
  llaves. Viven en Vault y sólo las lee el servidor; ninguna pantalla, registro ni
  mensaje las muestra.
- **Pagar es de una persona.** Nada llama a los métodos de pago. Crear un pedido sin
  pagar por la vía oficial funciona, pero no toma los cupones («Dejar el pedido hecho»).
- **Un número que no se entiende queda sin respuesta, nunca en cero.** Un envío que
  no se pudo leer no es envío gratis.
- Lo leído no toca la contabilidad ni el stock. La compra, su pago y la mercadería
  entran cuando una persona revisa la caja y toca «Ingresar».

## La cuenta

- La aplicación es de tipo *Drop Shipping* en `openservice.aliexpress.com`, en línea
  desde el 2026-12-28, con vuelta a `…/functions/v1/aliexpress-oauth`. Su clave y su
  secreto son `ALIEXPRESS_APP_KEY` y `ALIEXPRESS_APP_SECRET` en las funciones; el
  secreto lo carga el dueño.
- Se conecta en el carro de AliExpress, franja «Cuenta de AliExpress sin conectar» →
  «Conectar» (`AliAccountStrip`). La ve quien edita ajustes, y sólo cuando hay algo que
  hacer. Abre la página donde AliExpress pregunta por «Vinabike ERP»: tiene un solo
  botón, «Buyer login», y se entra con la cuenta **compradora**. La consola
  (`openservice.aliexpress.com`) es otra cosa: su botón rojo «Quick access with
  AliExpress» lleva a la entrada de vendedores, que es otra cuenta.
- Antes de abrir esa página se prueba la clave de la aplicación con un código inventado
  (`aliExpressKeyWorks`): AliExpress revisa primero la firma, y a una clave mala contesta
  `IncompleteSignature`. Así nadie entra a su cuenta en vano. La clave se lee sin los
  espacios que se cuelan al pegarla.
- La llave de uso dura 30 días y la de renovar, 60. **Renovar no alarga la de 60**: cada
  dos meses una persona autoriza otra vez. La base renueva sola a mitad de plazo
  (`renew_aliexpress_connections`, cada hora) y diez días antes avisa en la campana, con
  el carro como destino.
- El permiso de ida y vuelta sirve una vez y dura quince minutos; el código con que
  AliExpress vuelve, treinta.

## Lo que se lee

- `aliexpress_variants_internal` dice qué variante exacta se compró para cada necesidad
  y **cuántas unidades trae el paquete**: lo que dice la publicación («4 pares») manda
  sobre lo que entró la vez anterior, y la diferencia queda como `pack_in_doubt`. Un
  juego delantero y trasero reparte su precio con `share`.
- `aliexpress_reading_list_internal`: hasta tres variantes por necesidad que falta, con
  los paquetes que la cubren, y los pedidos cuyo número conoce el ERP. La vía oficial
  **no lista pedidos**: hay que saber el número. Sirve también para uno hecho a mano.
- La lectura corre al autorizar, cada madrugada y al pedirla
  (`refresh_aliexpress_prices_v1`; dos personas a la vez esperan la misma). Si una
  variante falla, conserva la anterior con su fecha y dice por qué.
- `aliexpress_prices_v1` entrega el costo puesto acá por unidad del taller: paquetes,
  envío e IVA si la vía oficial dice que falta. Si no lo dice, `tax` queda sin respuesta.

## Lo comprado entra solo

Nadie copia números ni arma la compra. Del pedido a la caja lista para ingresar:

1. **Un número basta.** Llega por el aviso de AliExpress (`aliexpress-notices`), por un
   correo suyo, al abrir un pedido en el navegador del ERP o pegándolo en el carro
   («Traer una compra»). `aliexpress_own_numbers_internal` reconoce los de la cuenta: los
   últimos cuatro dígitos de un pedido son los de quien compra, y así una publicación no
   se confunde con un pedido.
2. **Los demás se encuentran.** AliExpress parte una compra en un pedido por vendedor.
   Los de una misma compra comparten el segundo en que se crearon y tienen números
   vecinos (de diez mil en diez mil): `lookAround` los busca y para tras ocho vacíos.
3. **Queda una compra** (`aliexpress_purchases_settle_internal`): `supplier_orders` de
   origen `portal`, con el nombre que ya usaba el taller (`AE131126`, y `-2` la segunda
   del día), pagada, con todo lo que se pagó repartido en sus líneas. La que alguien ya
   registró a mano se une a su factura, y lo que se pagó y no quedó en ella aparece
   aparte para ingresarlo.
4. **Cada línea trae su producto.** Lo dice la última vez que se ingresó esa variante.
   Un paquete puede traer varias o dos productos distintos (delantero y trasero).
5. **Va en camino y llega** con lo que dice el transporte, y entra por «Llegó la caja»
   (`supplier-box-contract.md`) con su pago del día de la compra.

La lectura se repite cada seis horas mientras algo viaja, y al tiro si hay un aviso.
Un pedido anulado por el vendedor sale de la compra; si se anulan todos, se cierra.

### Lo que nunca se había comprado

Al terminar una lectura, `aliexpress-catalog` le pasa a Claude las variantes sin
producto (`aliexpress_items_to_name_internal`): foto, variante, título en inglés y
precio, con los nombres del catálogo y cómo se recibieron otras. Usa el modelo de
`product_sheet_read`. `save_aliexpress_item_names` guarda qué producto es, cuántas trae
el paquete y con qué nombre crearlo.

- **Lo seguro queda puesto y «Por confirmar».** Marcar la línea es confirmarlo. Lo
  dudoso no se pone: sale primero al elegir.
- **No enseña la variante hasta que una persona la ingresa** (`source.guess`), ni se usa
  su precio. En una compra ya registrada sólo vale si ese producto está en su factura.
- Medido el 2026-12-28 con las 27 variantes ya compradas, sin decirle las respuestas:
  las que dio por seguras estaban todas bien. Una parecía un error y no lo era: ese
  asiento estaba dos veces en el catálogo, y lo vio por lo que dice en la foto.
- Se intenta tres veces y sólo cuando falta algo: mandar el catálogo cuesta.

### Los avisos

En la consola, *Webhooks*: tipos 51 y 53 a `…/functions/v1/aliexpress-notices`.

- La firma va en `Authorization`: HMAC-SHA256 de la clave de la aplicación más el cuerpo
  tal como llega, con el secreto, en hexadecimal.
- Hay que contestar 200 en menos de medio segundo; si no, reintenta doce veces cada
  media hora, y si falla más de la mitad deja de avisar. Por eso primero se contesta y
  después se anota.
- Es una dirección por aplicación. *API Push Log* muestra cada entrega.
- Con un pedido creado por la vía oficial llega en segundos (2027-01-01). **Falta verlo con una
  compra hecha a mano**: mientras no se compruebe, el navegador y «Traer una compra» son el
  segundo camino.

### Dejar el pedido hecho: funciona, sin cupones

El dueño (2026-12-28): «¿al final tú podrás generar los carros y presentárselos a Vicente o a mí
para la aprobación?». Presentarlos ya se hace (`hoy-stock-y-precios.md` «A quién le toca pedido»).
Dejar el pedido creado y sin pagar se probó el 2027-01-01, con su permiso, con
[`aliexpress.ds.order.create`](https://openservice.aliexpress.com/doc/api.htm#/api?cid=21038&path=aliexpress.ds.order.create)
y `payment.try_to_pay` siempre en `false`:

- **No usa los cupones, y no avisa.** La [guía larga](https://openservice.aliexpress.com/doc/doc.htm#/?docId=1617)
  trae `promotion.promotion_code`, pero el pedido se crea igual y con descuento cero. Se probó con
  un código vigente, sobre su mínimo, en dólares y con `pay_currency` en pesos. En septiembre, en
  esa misma tienda y comprando en la página, el cupón había bajado 11,8 %.
- La función que entrega cupones existe y no está en la lista publicada
  ([`aliexpress.ds.promotion.query`](https://openservice.aliexpress.com/doc/api.htm#/api?path=aliexpress.ds.promotion.query)):
  contesta `OnlyOpenForWhiteListAPP`, y su ficha pide acordar antes un presupuesto con ellos. Es lo
  mismo que dice DSers: por la API
  [no se pueden usar cupones](https://help.dsers.com/how-to-place-orders-using-dsers-chrome-extension-2/).
- **Chile exige el RUT de quien recibe** en `rut_no`, aunque la ficha diga «not used». Sin él
  contesta `B_DROPSHIPPER_DELIVERY_ADDRESS_VALIDATE_FAIL` sin decir qué falta: seis formas de la
  misma dirección fallaron y con el RUT pasó a la primera. Además: nombre y apellido, `phone_country`
  `+56`, el celular con sus nueve dígitos, y la región y la comuna escritas como las da
  `aliexpress.ds.address.get` (`Valparaiso`, `Vina del Mar`). El envío es el `code` que contesta
  `aliexpress.ds.freight.query`.
- Quién recibe lo escribe una persona una vez y queda en Vault
  (`save_aliexpress_receiver_internal`, `20270101220000`); sólo lo lee el servidor al pedir.
- Un pedido sin pagar **vence solo a las 24 horas** (`pay_timeout_second`), y sale un número por
  línea. El aviso `OrderCreated` llegó en segundos, y el ERP no lo cuenta como compra mientras no
  esté pagado.
- No hay cómo ver el total antes de crearlo.

Por eso la compra se hace en la página («Comprar desde el ERP»). La cuenta y el pago son siempre de
una persona.

### Los cupones

El dueño (2026-12-29): «eso es cuando hay cupones de descuento por tramos de pagos. En este
momento no hay». Hasta ese día el ERP tomaba el descuento de las compras anteriores (26 %) como
si estuviera siempre.

- **Cómo son.** AliExpress saca códigos por campaña y por país, cada uno con una compra mínima.
  Se usa uno por pedido y se suma a los descuentos de cada tienda. El mínimo se mira sin IVA y
  después de lo que descuentan las tiendas.
- **Cómo se reconocen en un pedido leído.** El cupón se reparte parejo: es el menor descuento de
  todas las líneas. Lo que pase de ahí es de cada tienda. En tres compras: 0, 11,8 y 17 %.
- **Cuánto bajan en Chile**, sobre su mínimo: 17 a 20 % en
  [Black Friday](https://duplos.cl/dato-util/aliexpress-black-friday-chile-2026-cupones-descuentos/286767/2026/11/26/)
  y 11.11; 12 a 14 % en [Choice Day](https://ndescuento.cl/cupones/78-aliexpress-choice-day) y las
  [rebajas de enero](https://www.aliexchile.cl/promo-verano); 10 a 11 % en la
  [Big Sale](https://codigodescuentos.com/aliexpress/chile/) de diciembre. Subir de tramo casi no
  cambia el porcentaje: sirve para sumar algo que ya hacía falta, no para inflar el pedido.
- **Cuándo.** Choice Day, los primeros siete días del mes, y una campaña más a mitad de casi
  todos los meses. Las fechas se repiten cada año y se anuncian una o dos semanas antes.
- **Fuera de campaña** la portada no muestra cupones, pero hay
  [códigos mensuales](https://budgetlightforum.com/t/aliexpress-promo-codes-coupons-december-2026-by-country-updated-daily/228872)
  que AliExpress entrega a sitios afiliados, cerca de 10 % y con cupo. No están probados aquí.
- `aliexpress_sales` guarda las campañas del país (`20261229200000`). Las de 2027 son las fechas
  esperadas (`expected`) y pasan a `seen` cuando se ven sus cupones. `off` es cuánto baja una
  compra mediana, algo menos que sobre el mínimo.
- **Los códigos se leen solos** (`20261229210000`, función `aliexpress-coupons`). La vía oficial
  no los da: `aliexpress.affiliate.promotion.info.get` es de los afiliados y esta aplicación no
  tiene permiso. Se lee la [página de Chile de codigodescuentos.com](https://codigodescuentos.com/aliexpress/chile/),
  que transcribe la portada de AliExpress con su fecha y cuyo robots.txt permite que la lea una IA.
  - Claude (`task_text`) dice qué códigos siguen vigentes y la base decide si son creíbles:
    dos o más, entre 4 y 35 % de su mínimo, con término en los próximos cuarenta días.
  - Cada tres horas desde el día antes de una campaña hasta ver sus códigos; después, una vez al
    día. Si la página no cambió, no se le pregunta a nadie. Una lectura cuesta US$0,0006.
  - Si la página deja de servir, la campaña queda como esperada y nada se detiene.
- **El precio que muestra el ERP** (`aliexpress_discount_internal`) es el oficial menos el cupón de la
  campaña de hoy o de la que viene en menos de tres semanas (`aliexpress_sale_counted_internal`), y
  nada más (`20270101230000`). El carro recibe sólo esa campaña (`sale` en `aliexpress_connection_v1`,
  `20261229220000`): con otra, su «sin cupón» no correspondería.
- **Lo que bajan las tiendas no se supone.** Hasta el 2027-01-01 se restaba además el 17 % que habían
  bajado en las compras de septiembre y noviembre, y el ERP mostraba 17 % menos de lo que se paga. Ese
  día, abierta la campaña: 50 variantes costaban lo mismo que los cuatro días anteriores
  (`aliexpress_price_days`, mediana −0,3 %) y catorce renglones del carro de la página salieron al
  precio de la vía oficial. Sólo desde dos unidades la página baja cerca de 5 %, que la vía oficial no
  dice y sí respeta al crear un pedido.
- **Qué código sirve para un carro** lo sabe la base para el aviso
  (`aliexpress_coupon_for_internal`) y la app para lo que se está cambiando (`AliSale.couponFor`):
  el que más baja de los que alcanza el total sin cupón y sin IVA. Las dos llevan los mismos
  casos en sus pruebas.

### Comprar desde el ERP

El dueño (2027-01-01): «que le presente la compra que se armó, como un preview… que le dé un
botón que lo lleve directamente a la confirmación del carro, y que ahí en la página, usando el
navegador integrado del ERP, pueda ingresar el cupón y hacer la compra». Por la vía oficial no
hay cupones ni carro, así que el ERP arma la compra y la abre hecha en la página:

- **La confirmación acepta toda la lista en su dirección** (`aliCheckoutUrl`, visto el
  2027-01-01): `https://www.aliexpress.com/p/trade/confirm.html?multiProducts=<publicación>:<opción>:<veces>,…&orderFrom=BUY_NOW`.
  No pasa por su carro ni toca lo que haya ahí. Abrirla no compra nada.
  - Los «:» y las «,» van tal cual: con `%3A` la abre vacía. Con otro parámetro más
    (`productId`, `skuId`) muestra sólo ése.
  - En un teléfono la lleva sola a `/s/placeorder/index`. Sin la cuenta abierta pide entrar y
    vuelve: es una vez por equipo.
  - Lo agotado queda abajo, en «Artículos no disponibles», y lo demás se puede pagar.
  - Si no abre, la página queda con `.placeorder-render-error` o `.shopcart-empty`: la franja
    ofrece «Reintentar».
- **Un solo botón, en los cuatro lugares donde se ve el pedido** (`aliPurchaseOf`, `openAliOrder`):
  «Comprar en AliExpress» en su carro, en «Hoy», en «Compras» y en el asistente. Lleva lo mismo
  que suma el carro, y la misma compra abierta dos veces sigue en su pestaña.
- **La franja de abajo** (`AliPurchaseRun`, `AliPurchaseStrip`) dice qué código poner, con «Copiar
  cupón», cuánto baja como lo escribe la página (sin IVA) y cuánto debería dar. Poner el código y
  pagar son de la persona: el ERP no aprieta nada en esa página.
- **Al pagar, la dirección trae los números del pedido.** El ERP los lee, sigue hasta que la
  compra está entera y la registra (`followAliPurchase`, «Lo comprado entra solo»). Lo comprado
  sale del carro, y cada opción ya sabe qué producto es: la anotó el botón
  (`note_aliexpress_checkout_v1`, `20270101250000`).
- **Abrirla otra vez no la paga dos veces:** durante tres horas el botón vuelve a la pestaña de
  esa misma compra, también mientras se lee o si AliExpress todavía no la entrega.
- **Lo que no tiene dónde comprarse va aparte** (`20270101260000`): ni en la compra ni en su total, con
  su motivo y «Buscar» o «Comparar». Si en la de siempre hoy no se puede, o no le
  quedan tantos paquetes (`20270101270000`), y hay otra igual, se compra en la otra. Una elegida a
  mano que se agotó deja de cubrir esa falta, y se vuelve a proponer la de siempre. Si nada del pedido se puede comprar ahí, es un pedido como cualquiera.
  La cuenta la llevan iguales la base (`stock_orders_internal`) y la app (`StockOrder.inOnePage`).
- **El cupón siguiente se propone solo** (`StockOrder.boost`): cuando agregar algo que igual hace
  falta cuesta menos de la mitad de lo que vale, porque alcanza un código más grande. Nada que
  quede guardado más de ocho meses.
- La página puede pedir «no soy un robot». Lo marca la persona.
- En la página web del ERP no hay navegador propio: la confirmación se abre en otra pestaña y lo
  pagado entra por el aviso de AliExpress.

Antes (2026-12-29) el ERP abría las publicaciones una por una y la persona agregaba cada una. El
dueño: «está quedando ultra manual».

**Otra vía, sin usar:** AliExpress ofrece pagar por la API con una tarjeta guardada en la cuenta
(`try_to_pay`). No aplica cupones y mueve plata sin que nadie la apriete: no se prende.

### Lo que no hay

La vía oficial no lista pedidos. `aliexpress.ds.commissionorder.listbyindex` existe, pero
con esta aplicación contesta siempre que se pasó del límite, y es sólo para los que
pagan comisión. Tampoco dice seguidores del vendedor, Combo Ahorro, SuperOfertas ni
monedas.

## El precio de hoy es el costo

Encendido en Viñabike desde el 2026-12-28, después de comparar la primera lectura
completa con lo que se había pagado: quedó entre 17 % menos y 18 % más, y el orden de lo
que conviene pedir se mantuvo. Lo prende la fila `aliexpress_prices_mode` = `on` de
`company_settings` (llave y valor, no una columna); cualquier otro valor lo apaga para
ese taller, sin publicar la app.

- **Una sola función elige** (`aliexpress_offers_internal`): por necesidad y ficha, de
  las variantes que ya se compraron, la que hoy sale más barata puesta acá. Todo lo
  demás la hereda en `buy.ali`: qué conviene pedir primero, la lista, el carro, «Hoy»
  y el asistente. Vale una lectura de hasta siete días y en pesos.
- **Se paga el paquete entero.** `stock_need_order_cost_internal` cobra paquetes
  completos más su envío. Un paquete se propone si, en promedio, sus unidades pagan
  (`20261228150000`): once, de a cuatro, son doce; de a diez, son diez. Si algo hace
  falta va al menos uno. En el carro se suma y se resta de a un paquete.
- **Un juego se compra una vez** (`20261228140000`). El freno hidráulico y el caliper
  vienen en una sola opción con los dos lados (`share` 0,5): lo pide el lado al que más
  le falta, por el precio entero, y el otro no se propone aparte porque viene adentro.
- **El precio por unidad depende de cuántas se lleven**, porque el envío se reparte. La
  pantalla compara contra la última compra con la cantidad del carro
  (`AliOffer.changeFor`), y calla si se movió menos de 3 %.
- **«Antes» es lo que se pagó, con el cupón de esa compra** (`20261231237000`). En una compra
  registrada a mano el cupón está al pie de la factura y no en sus líneas: se resta con el factor de
  esa misma factura (`private.purchase_invoice_cost_factor_v1`), no con el descuento habitual, porque
  un cupón es de una vez. Lo que entra por la vía oficial ya lo trae repartido en sus líneas.
- **Lo que no se puede volver a comprar no desaparece.** El renglón dice por qué (sin
  stock, ya no está esa opción, ya no se vende, no llega a Chile, sin precio de hoy) y
  conserva en gris lo que costó la última vez.
- `aliexpress_connection_v1` dice si rigen, cuándo se leyeron y si se están leyendo:
  «Precios de AliExpress · hoy 07:50», con su botón para leerlos otra vez. La pantalla
  sigue la lectura hasta tres minutos y trae la lista de nuevo al terminar.

## Lo mismo en otra tienda

Hasta el 2026-12-28 sólo se sabía el precio de lo ya comprado: la misma opción en la
misma publicación. En AliExpress la misma pieza está en cien. Con `purchase_concepts_mode`
en `on` lo reemplaza la comparación entre todas las marcas que calzan y la compra decidida
entera: `aliexpress-buyer-contract.md`.

- **Qué se busca.** Cada cosa que falta, una vez por semana; al día siguiente si algo
  falló, o si la de siempre ya no se puede comprar y tampoco hay otra encontrada. Va por
  la foto (`aliexpress.ds.image.searchV2`) y, si no tiene o la de siempre ya no se vende,
  también por su texto (`aliexpress.ds.text.search`).
- **De a seis**, que es lo que alcanza una función, y sin esperar a mañana: al guardar la
  última, la base pide las que siguen hasta vaciar la lista. Primero lo que nunca se
  buscó. Hasta el 2026-12-30 iban seis por noche, las más caras, y las que no tenían una
  de siempre volvían a la fila cada día: a las baratas no les tocaba nunca.
- **Con su propio tope** (`20261231239000`). Cada cosa cuesta entre 3 y 6 centavos de
  dólar en Claude. `aliexpress_search_room_internal` dice cuántas caben en la vuelta que
  sigue: las que alcanzan con US$0,50 al día (`aliexpress_search_daily_usd` en
  `company_settings` lo cambia; `0` la deja sin buscar), y ninguna si quedan menos de US$5
  del mes, sea del tope de la Consola o del crédito. Lo que no cabe queda para otro día. Lo
  que un cliente pidió cotizar en la web se busca igual.
- **El gasto dice de qué tarea fue** (`aliexpress_search`), y de ahí sale lo que lleva
  gastado en el día. Todas las funciones lo dicen: `claude-en-la-operacion.md` «Cuánto gasta
  y en qué».
- **Quién decide.** Claude dice qué opciones son la misma pieza y cuántas trae cada
  paquete; el código comprueba la marca, la medida y la cuenta. Otra marca no es lo
  mismo, y lo que no se sabe queda como duda, con lo que falta saber
  (`aliexpress_finds.differs`). Lo ya mirado no se vuelve a preguntar mientras la
  publicación no cambie (`aliexpress_finds.seen`) ni cambien las reglas (`RULES`).
- **A quién se le compra.** Nota de 4,6 o más, 20 reseñas y 50 ventas, por lo menos.
  Cuántos seguidores tiene una tienda no lo dice la vía oficial.
- **Cuándo se muestra.** Si por lo que se lleva se paga al menos 5 % y $1.500 menos, con
  el envío y también sin el descuento habitual (`AliOtherListing.worthFor`), comparando
  las dos por las mismas unidades. Si la de siempre ya no se puede comprar, se muestra
  igual. Nunca la reemplaza sola, y a una publicación que alguien eligió no se le busca
  otra.
- **El envío es la trampa.** Los frenos de $29.900 cobraban $20.779 por traerlos y
  salían más caros que los de siempre, a $47.700 con envío gratis.
- **Lo que esta vía no ve:** Combo Ahorro, SuperOfertas, monedas ni cupones («Los cupones»). Medido ese
  día con todo lo que faltaba, lo de siempre estaba cerca del mejor precio: entre 1 % y
  11 % sobre la mejor alternativa seria.
- `aliexpress_finds_mode` en `company_settings`: `shadow` busca y guarda sin mostrar,
  `on` lo muestra, cualquier otro valor lo apaga.

### Lo que nunca se supo dónde se compró

Casi todo lo que se compra ahí es de fichas hechas antes de que el ERP guardara la opción
exacta. De eso no había precio de hoy: el carro sumaba el costo de la ficha, que puede
tener años. El 2026-12-30 eran dos de cada tres cosas por pedir.

- **La segura cuenta** (`other.counts`). El carro, el pedido, el presupuesto del mes y el
  asistente suman lo que se pagaría hoy, con sus paquetes y su envío, y va en la compra. En el
  carro queda en «Por confirmar», primero que lo demás.
- **También decide qué se pide y cuánto** (`20270101240000`, `aliexpress_found_cost_internal`).
  Hasta el 2027-01-01 eso se decidía con el costo viejo de la ficha, y el carro proponía cosas que
  a su precio de hoy casi no dejaban: al corregirlo pasó de 14 a 9.
- **La dudosa no cuenta** (`maybe`). Sale sólo si no hay una segura, y es la que más se
  parece: qué falta saber («En duda · el modelo»), fuera de la compra, con «Comparar».
- **La resuelve una persona** en «Comparar» (`AliMatchView`): las dos fotos, cuánto sale,
  cuánto deja y quién la vende. «Es la misma» la vuelve una conocida
  (`aliexpress_variants_internal`): se cotiza cada madrugada, vale como costo, y lo que se
  compre ahí entra con su producto. «No es» la descarta. `aliexpress_finds.confirmed`
  manda sobre lo que se leyó, y otra búsqueda no lo borra.
- **El color es el del nombre y, si no lo dice, el de la foto.** Sin esa regla proponía
  una maza plateada por la negra.
- **Se cuenta como cuenta el taller.** Un cierre de cadena se vende y se usa por par:
  juzgado por unidad, cinco pares eran diez paquetes (`count` en
  `aliexpress_search_list_internal`).
- **Por texto, sólo con un buen texto.** El título con que se compró encuentra la misma
  publicación. El nombre de la ficha se usa sin foto, y sirve si trae marca o medida: con
  uno genérico AliExpress devuelve cremas para la cara. Queda lo que nombra al menos la
  mitad de lo pedido (`namedAlike`).
- `aliexpress_finds_count` = `on` en `company_settings` prende que cuente y que se vean
  las dudas. Sin él se busca igual, y lo seguro sale como «En AliExpress», sin sumar. Se
  prende cuando la app que lo entiende ya está instalada: una anterior no suma lo que
  suma la base, y el total del carro sería otro que el de «Hoy».

### El precio de lo que está en el carro

**Lo que está en el carro tiene su precio de hoy** aunque nunca se haya comprado: lo
elegido en el navegador se cotiza al agregarlo y todas las madrugadas, y la línea trae
`official`, en pesos, con el envío y el descuento habitual. Lo que dice la página depende
del país de la sesión, y no se usa si hay uno oficial.

**La página y la vía oficial nombran distinto la misma opción.** Una usa el código de sus
propiedades (`props:14:29`) y la otra el número (`sku:12000…`); la cotización trae los
dos en `sku_attr`. `aliexpress_sku_internal` los une, y con eso la franja del navegador
sabe si la opción abierta es la que se revisó, muestra su precio oficial y, si no lo es,
dice cuál elegir. AliExpress abre la publicación en otra opción aunque la dirección pida
una.

## Lo que un cliente pide cotizar en la web

Una cotización de la tienda por algo que se compra en AliExpress abría una tarea con un
mensaje para un vendedor que no existe. Desde el 2026-12-29 (`20261230040000`) la busca
la misma vía de arriba:

- La pasada de las cotizaciones (`read_web_quotes_on_ali_v1`, cada 15 minutos) pone lo
  pedido primero en la lista. No va en la solicitud: al cliente no se le hace esperar una
  lectura ajena, y su cuenta no puede pedir las lecturas que son del equipo.
- La línea queda con el costo puesto en el taller, el plazo y lo que deja al precio
  publicado (`customer_quote_price_ali_lines_internal`), con la publicación en
  `supplier_offer`. **Sigue «por confirmar»:** la confirma y la manda una persona. Una
  nota escrita a mano no se pisa.
- Mientras espera, su precio se lee cada madrugada con los demás.
- La lista cuenta los proveedores de los que falta saber, no los mensajes por mandar
  (`20261230060000`): sin tarea abierta, una cotización sin confirmar salía «Lista para
  enviar».
- Si la misma no aparece, la línea lo dice. Pasó con la primera: ocho publicaciones
  buenas y ninguna con ese núcleo. Lo que el taller compró una vez puede no volver.

El plazo que se propone sale de lo que ese proveedor ha demorado
(`supplier_promise_days_internal`, desde tres llegadas), en días hábiles y con dos días de
holgura. Antes eran «3 a 5» para todos: de los seis con historia, sólo dos caben ahí.

## Cómo responde AliExpress

- Dos puertas: las llamadas del sistema (llaves) van a `/rest` y firman también la ruta;
  las del negocio van a `/sync` con `method`. La firma es HMAC-SHA256 de los parámetros
  ordenados; las pruebas la repiten con los dos ejemplos de su documentación.
- El error puede venir con código 200 y dentro de `error_response`; `605` es que la
  publicación ya no está y `602`, que no la venden a Chile.
- `shipping_fee_cent` viene en la moneda y no en centavos. El peso chileno no tiene
  decimales: ahí todo punto o coma es de miles.
- Los descuentos y combos de la página no aparecen en el precio oficial. El que hace al
  pagar se mide con lo ya comprado («Los cupones»).
- Más de unas cinco llamadas por segundo contestan `AppApiCallLimit`: van cada 200 ms y
  se reintentan. Un envío que no se lee (`508`) se vuelve a pedir; mientras, vale el
  último que se supo.
- La hora de creación de un pedido es la de China, sin decirlo; la del pago trae su zona.
- `end_reason: CANCELED` sale también en pedidos entregados. Anulado es el que terminó sin
  haber salido nunca.
- Los nombres en español son una traducción mala («auriculares» por un juego de
  dirección). El de un pedido viene en inglés.
- La forma de cada primera respuesta queda en el registro de `aliexpress-catalog`
  («shape»): claves, tipos y cifras cortas, sin lo que dice la publicación ni el pedido.

## El costo y el IVA

Las compras de AliExpress se registran sin IVA aparte: el costo guardado es todo lo que
se pagó. Cómo cobra un proveedor lo dice su última compra recibida, y lo responde una
sola función (`supplier_no_tax_internal`, `20261228110000`):

- el carro, el panel y el presupuesto suman 19 % sólo al que lo cobra aparte, y el
  asistente lo dice en el renglón;
- «Llegó la caja» ingresa la compra sin IVA, por todo lo que se pagó, y reparte el envío
  en el costo de cada unidad.

## Pruebas

`supabase/tests/the_aliexpress_connection.sql`, `what_aliexpress_costs_today.sql`, `before_counts_the_coupon.sql`,
`todays_price_is_the_cost.sql`, `stock_cart.sql`, `an_aliexpress_purchase_comes_in.sql`,
`what_never_was_bought_gets_its_name.sql`, `the_same_thing_in_another_store.sql`,
`what_was_bought_and_nobody_knew_where.sql`, `the_search_has_its_own_budget.sql`,
`what_the_web_asks_comes_with_its_cost.sql`, `the_order_is_decided_with_what_is_paid.sql`,
`what_the_erp_buys_comes_back_whole.sql`, `what_has_nowhere_to_be_bought_goes_apart.sql`;
`_shared/aliexpress_connection_test.ts`, `aliexpress_catalog_test.ts`,
`aliexpress_search_test.ts`, `aliexpress_notice_test.ts`, `aliexpress_names_test.ts`;
`test/widget/ali_account_strip_test.dart`, `ali_purchase_dialog_test.dart`,
`ali_listing_bar_test.dart`, `ali_purchase_strip_test.dart`, `stock_cart_page_test.dart`,
`test/unit/ali_offer_test.dart`, `ali_sale_test.dart`, `ali_purchase_run_test.dart`,
`stock_cart_test.dart`.
