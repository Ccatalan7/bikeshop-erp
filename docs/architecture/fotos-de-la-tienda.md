# Las fotos que le faltan a la tienda

La foto que le falta a un producto la saca quien está en el local, con su
teléfono y de a pocas, y queda puesta al momento. Desde el 2026-12-31. La base es
`20261231610000_whoever_is_there_takes_the_photo.sql`; la página,
`/inventory/photos`, está en `canonical-ui-surfaces.md` («Fotos para la tienda»).

## Por qué

Un producto sin foto no sale en la tienda. Los que no tienen en internet una foto
que calce esperaban desde octubre que las sacara el dueño, que no atiende el
local. Quien los tiene a mano es quien atiende, y nunca se le pidió: había dónde
subirlas (la ficha y «Catálogo › Por resolver»), pero no quién.

## Cuáles

`store_photos_waiting_internal` pregunta lo mismo que la tienda,
`catalog_product_web_block_v1 = 'missing_image'`: activo, con stock, y es la foto
lo que lo tiene afuera. Lo que no está marcado «Vender en la web», o tiene el
precio bajo el costo, no entra: con foto tampoco saldría. Una regla nueva de la
tienda llega sola a esta lista.

Primero lo que más se vendió en un año; después, lo que más vale.

## De a pocas

`company_settings.store_photos_daily` es cuántas por día, de 1 a 10, entre todos.
**Sin esa fila «Hoy» no dice nada**; la página se abre igual, de a tres.

- En «Hoy» es una línea, después de los trabajos: «Sacar 3 fotos para la tienda».
  No es una fila de la lista: no pesa, no se reparte y no queda en «Hecho hoy»,
  porque que se vaya quien la tenía no es que alguien la hizo. Viaja en su propia
  llave, `photos`, y una app anterior no la muestra.
- Le sale a quien marcó su entrada al menos un día en noventa
  (`shop_regular_internal`), con o sin la entrada puesta hoy. A quien manda y no
  atiende, no.
- «No está» cuenta como una de las del día: buscarla también tomó tiempo.
- Con las del día hechas, la línea se va. En la página queda «Sacar otras», para
  quien quiera seguir.

## Una foto

1. El cuadro abre la cámara. En el computador pide un archivo, y al lado hay un
   código que abre la misma página en un teléfono; lo que se saca allá aparece
   solo acá.
2. «Así queda en la tienda» la muestra como se verá, con «Fondo blanco» o «Como
   salió», y «Repetir» o «Usar».
3. Sube sola: mientras tanto se puede sacar la que sigue. Si no llega, dice «No se
   subió» con «Reintentar», y sigue ahí aunque se salga de la página. Por eso no
   aparece además en «Sin guardar» (`request_safety.dart`). Mientras hay una
   pendiente, la app no se actualiza sola (`UnsavedWork`). Vive en la memoria del
   equipo: si se cierra la app, hay que sacarla de nuevo.
4. `store_photo_save_v1` la deja en el producto: la grande, la liviana y la huella
   con que se buscan duplicados. Dice «En la tienda» sólo si la tienda ya la
   muestra; si le falta otra cosa, «Puesta».

Lo que evita que dos personas con la misma lista se pisen:

- **Sólo entra si el producto no tenía foto.** Si alguien se la puso antes, la
  página muestra ésa y dice «Ya tenía foto».
- **«Repetir» cambia sólo la que se sacó aquí hoy**, diciendo cuál reemplaza.
- El archivo tiene su nombre antes de subir: el mismo envío dos veces no deja dos
  fotos ni la anota dos veces.
- La dirección tiene que ser de la carpeta de productos del taller. Otra no entra.

## El fondo blanco

Lo hace la app en el teléfono (`StorePhotoStudio`), sin red ni servicio pagado. Con
una hoja blanca debajo, busca la hoja, mide cuánta luz recibe en cada parte y
divide la foto por esa luz: el papel queda blanco y la pieza conserva su color y
su sombra. Después la deja al centro con un margen parejo.

**No recorta la pieza ni inventa nada.** Un recorte automático se come lo claro y
lo delgado (un rayo, una piola, un cromado), y una imagen generada no es el
producto que se vende.

Prefiere no tocarla antes que dejarla mal. La foto queda como salió, sin ofrecer
el fondo blanco, cuando:

- no hay hoja, o la hoja no rodea la pieza;
- la pieza se sale de la hoja: quedaría cortada;
- lo claro es la cubierta de madera: de lejos es pareja, pero tiene veta.

## «No está»

La ficha dice que hay y en el estante no aparece. Sale de la lista, y su grupo pasa
a dudoso en «Contar la bodega» (`stock_count_groups_internal`,
`stock-count-contract.md`) hasta que alguien lo cuente. El stock no se toca: eso
lo decide el conteo. Si al contar apareció, la foto se vuelve a pedir. «Deshacer»
la devuelve a la lista.

## «El local»

El frente con el letrero y por dentro. Las saca el dueño, así que sólo le salen a
quien manda y **a nadie se le piden**: no están en «Hoy» ni cuentan en el día.
Quedan en los medios del sitio como cualquier imagen que se sube desde el editor,
con los nombres `el-local-frente` y `el-local-por-dentro`; ponerlas en una página
o en la ficha de Google sigue siendo una decisión aparte.

## Trampas

- **En un navegador la cámara se abre sólo como respuesta directa a un toque.**
  Nada espera antes de `StorePhotosService.pick`: el navegador puede no abrirla, y
  no dice por qué.
- La foto se abre con el decodificador del equipo, ya achicada. Doce megapíxeles
  descomprimidos en Dart toman segundos, y en la web detienen la pantalla.
- Una foto se guarda sin sus datos de lugar y de equipo.
- La primera foto de un producto hace que Claude lea su ficha, y esa lectura se
  paga. Una lista larga de una vez es una cuenta de una vez.

## Pruebas

`supabase/tests/whoever_is_there_takes_the_photo.sql`,
`test/unit/store_photo_studio_test.dart`,
`test/unit/store_photos_controller_test.dart`,
`test/widget/store_photos_page_test.dart` y
`test/widget/today_asks_for_store_photos_test.dart`.

Sin mirar todavía (2026-12-31): la cámara de un teléfono de verdad, en la app de
Android y en el navegador del iPhone, y una hoja de papel real bajo la luz del
local.
