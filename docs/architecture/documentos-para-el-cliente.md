# Los documentos para el cliente

La recepción, el presupuesto y la entrega con garantía: qué dice cada uno, cómo
los acepta el cliente y qué los respalda. El dueño aprobó el diseño y la forma de
aceptar el 2026-12-23: «me gustó lo que armaste de los documentos y la firma o
aprobacion por whatsapp».

- **Diseño aprobado:** el lienzo «Documentos para el cliente»,
  <https://claude.ai/artifact/Wet3JkQkLQdLQvSyBwTjkL> (páginas «Firma por
  WhatsApp», «Documentos», «Cómo acepta el cliente» y «Como salen hoy»).
- **Los avisos que los llevan:** [`avisos-del-taller.md`](avisos-del-taller.md).
- **El registro de entrega y la garantía:**
  [`entrega-y-garantia.md`](entrega-y-garantia.md).

## Qué es cada uno

| Documento | Cuándo | Qué decide el cliente |
|---|---|---|
| **Recepción** | al ingresar la bici | acepta el retiro, el bodegaje y la garantía |
| **Presupuesto** | con el diagnóstico | aprueba el trabajo y su precio |
| **Entrega y garantía** | al retirarla | nada: es su respaldo |

Ninguno es boleta ni factura, y los tres lo dicen.

## El diseño

Los tres son hermanos de la factura, pero cada uno tiene su propia personalidad
(dueño, 2026-12-23: «no repliquen exactamente lo mismo de la factura. Tienen que
darle la propia personalidad dependiendo del documento»; «tampoco quiero que lo
simplifiquen tanto al nivel de que quede muy monótono y muy fome»).

- Hoja de 420 × 595 pt (A5), margen 34, letra Barlow. Marino `#0B3558`, tinta
  `#15232E`, gris `#5E6D78`, verde `#1F7A54`, ámbar `#D98A1F`, rojo `#B3261E`. La
  línea del encabezado va cortada por la doble barra del logo.
- **Recepción:** la bici, cómo llegó, qué se queda con ella y lo que pidió el
  cliente; después una línea de plazos (gratis, con bodegaje, al año) y la firma.
- **Presupuesto: manda la lista** (dueño, 2026-12-23: «es un poco grande la
  imagen de la bici, en ese documento, lo protagonista debe ser la lista de
  servicio y productos, a veces las listas son largas»). La bici va chica, a la
  derecha del título. Servicios y repuestos separados con su subtotal, el precio
  a la derecha, la razón debajo del nombre y «Urgente» sólo donde lo es. El total
  va grande en la franja del final. Lo que puede esperar va aparte y fuera del
  total.
- **Entrega y garantía:** un sello de plato con la fecha, trabajo realizado y
  repuestos instalados, y la garantía como dos barras sobre el calendario.

Medido el 2026-12-23 en 677 trabajos: la mitad lleva 2 líneas o menos, 9 de cada
10 llevan 6 o menos y el más largo tiene 20. Por eso el presupuesto cabe en una
hoja casi siempre y tiene que verse igual de bien cuando sigue en otra: la
segunda hoja repite un encabezado chico y el total va sólo en la última.

Los nombres salen del catálogo y algunos vienen largos y en mayúsculas: el
documento usa el nombre limpio que ya usa la tienda.

## Las palabras

- **Se escribe como se habla en Chile** (dueño, 2026-12-23: «deja de usar
  lenguaje que no se usa en chile», por «zapatas»; ya lo había corregido el
  2026-10-24). Son patines, piola, funda, motor, piñón, maza, postiza, tee,
  caramayola. Antes de escribir una palabra de taller, en un documento, un aviso,
  una etiqueta o un ejemplo, se mira
  [`palabras-del-taller.md`](../wiki/compatibilidad/paginas/palabras-del-taller.md).
- Los servicios se nombran como en el catálogo del taller: «Centrado de rueda»,
  «Cambio de piola + regulación», «Mantención del sistema de transmisión».
- Títulos serios y cortos: «Servicio solicitado», «Trabajo realizado»,
  «Repuestos instalados», «Válido hasta el…», «Gracias por confiar en Viñabike».
  Nunca «Lo que hicimos» ni «Escríbenos», y sin órdenes.
- Primero la persona y su bici, después el trabajo y al final la garantía.
- Un ejemplo tiene que calzar con la bici que muestra: una Trek 3700 lleva
  V-brake y 8 velocidades, no pastillas ni purgado.

## Cómo acepta el cliente

Hay tres formas y las tres quedan guardadas igual:

1. **En el mesón, con el dedo**, en el paso «Condiciones y firma» del ingreso por
   el teléfono. La firma queda en el documento.
2. **Por WhatsApp, con un toque.** Al recibir la bici le llega el documento con el
   botón «Acepto las condiciones». Al aceptar recibe de vuelta su copia con la
   aceptación puesta.
3. **Por WhatsApp, con el dedo** (dueño, 2026-12-24: «pensé que daría la opción
   para firmarla en el WhatsApp»). El mismo mensaje lleva un segundo botón, «Firmar
   con el dedo», que abre su documento en vinabike.cl. Ahí lo lee, firma y recibe
   la copia firmada por el mismo chat. Un mensaje de WhatsApp no tiene dónde dibujar
   una firma, tampoco en sus formularios
   ([los componentes de Flows](https://developers.facebook.com/docs/whatsapp/flows/reference/components)):
   por eso se firma en una página.

Quien aceptó con un toque puede firmar después: quedan las dos. Quien ya firmó, no
firma otra vez.

De cada aceptación se guarda: el trabajo, la versión exacta del documento con su
huella, la forma, el teléfono o la firma, la fecha y hora, el texto del botón y el
identificador del mensaje. No se edita ni se borra; si cambian las condiciones,
nace otra versión y otra aceptación.

**Riguroso, nunca rígido.** Si el cliente no acepta, la bici se recibe igual y el
trabajo sigue; queda marcado, y el presupuesto es la segunda oportunidad. A quien
no aceptó no se le cobra bodegaje ni le corre el plazo del año. A las bicis que ya
estaban en el taller, tampoco.

## Los plazos

| Qué | Valor de partida |
|---|---|
| Retiro sin costo, desde el aviso de que está lista | 15 días |
| Bodegaje, desde el día 16 | $1.000 por día |
| Tope del bodegaje | $30.000 |
| Garantía del trabajo | 45 días |
| Garantía de los repuestos nuevos | 6 meses |

Se cambian en los ajustes de los avisos, no en el código, y cada documento
conserva los que tenía cuando se aceptó. El bodegaje **nunca se cobra solo**: se
le avisa al cliente antes de que empiece, y en la entrega una persona decide si lo
agrega.

## Qué lo respalda

Revisado el 2026-12-23 en el texto vigente de cada ley, por Claude y por GPT cada
uno por su lado. No reemplaza a un abogado.

- Un documento propio enviado por WhatsApp o PDF vale: no necesita papel, firma
  de puño ni notario. Lo que obliga es la aceptación **previa** de condiciones
  claras ([Ley 19.496](https://www.bcn.cl/leychile/navegar?idNorma=1160403), arts.
  3, 12 y 12 A). Un pie de página que nadie aceptó no permite cobrar.
- Apretar un botón o firmar en una pantalla es firma electrónica
  ([Ley 19.799](https://www.bcn.cl/leychile/navegar?idNorma=196640), arts. 2 f, 3
  y 5). Lo que la hace fuerte es lo que queda guardado. Los dos tickets de
  WhatsApp prueban que llegó, no que aceptó.
- La letra de las condiciones mide al menos 2,5 mm (art. 17): bajo 10,5 pt no
  vale. Después de aceptar, el cliente recibe su copia (art. 12 A).
- **La bici abandonada:** se entiende abandonada a favor del taller un año
  completo después del documento de recepción firmado (art. 42). Ese plazo no se
  acorta por contrato. La firma del mesón es la más fuerte para este caso.
- **El bodegaje** se puede cobrar si se aceptó antes, es una tarifa concreta, con
  días gratis y con tope.
- **La garantía** del trabajo cubre al menos 30 días hábiles (art. 41) y la de un
  producto nuevo, 6 meses (art. 21). El documento dice «Sin perjuicio de la
  garantía legal».
- El trabajo se puede cobrar contra la entrega de la bici (Código Civil, art.
  1552), pero no existe un derecho general a quedársela por una deuda.
- La ley nueva de datos personales rige desde el 15 de octubre de 2027: la firma y
  las fotos van en almacenamiento privado, con acceso sólo del taller.

Queda para una consulta con un abogado, si llega a hacer falta: cómo se dispone de
una bici abandonada de valor.

## Cómo funciona, de punta a punta

El interruptor es `company_settings.workshop_reception_mode`: `off`, `on`, o una
lista de celulares para probar. Se mueve en Taller › Avisos y garantía,
«Recepción con condiciones». La primera vez que se enciende queda anotada la hora
(`workshop_reception_started_at`): un trabajo recibido antes no entra nunca, ni al
aviso, ni a la marca, ni al bodegaje.

1. **Se recibe la bici.** Si el trabajo entra (`job_reception_applies_internal`:
   bici o componente recibido después de encender, cliente con celular en la lista
   si es una prueba), el aviso de «recibida» lleva la recepción en PDF
   (`taller_recepcion_pdf_v2`) con «Acepto las condiciones» y «Firmar con el dedo».
   Mientras Meta no la tenga aprobada como servicio sale la anterior
   (`taller_recepcion_pdf_v1`, con «Acepto las condiciones» y «Tengo una consulta»),
   y si tampoco, la de texto de siempre.
2. **Se arma el documento.** `job_reception_current_internal` compara lo que hoy
   diría el papel con la última versión, por su huella (`content_hash`), y sólo si
   cambió crea otra en `mechanic_job_reception_documents`. Ahí quedan congelados el
   cliente, la bici, cómo llegó, qué se queda, lo pedido, los plazos y las
   condiciones con sus palabras. La imagen de la bici y el membrete se leen al
   dibujar.
3. **El cliente acepta**, por una de estas formas
   (`mechanic_job_reception_acceptances.method`):
   - `whatsapp_button`: el botón viaja con una clave de un solo uso y con la
     versión que ese mensaje llevaba (`reception_document_id`). Tocar un mensaje
     viejo acepta la versión vieja, nunca la nueva.
   - `quote_button`: «Sí, apruebo» de un presupuesto cuyo resumen decía que al
     aprobar acepta también las condiciones con que dejó la bici. Es la segunda
     oportunidad; si anotar la aceptación falla, el presupuesto queda aprobado igual.
   - `signature`: el dedo en «Condiciones y firma».
   - `signature_link`: el dedo en `/cuenta/firmar`. El botón lleva un código de 43
     caracteres que vale sólo para la versión de ese mensaje, por 120 días; la base
     guarda su huella, el celular al que salió y en qué mensaje iba
     (`mechanic_job_reception_links`). El código viaja en el fragmento de la
     dirección, la página lo saca de ahí antes de dibujar nada y lo manda en el
     cuerpo de la petición. Firmar exige la huella de la versión que se está viendo:
     si no calza, la página muestra la vigente y pide la firma de nuevo.
4. **Recibe su copia** (`taller_recepcion_firmada_v1`, aviso `reception_copy`) con
   la aceptación puesta. Si aceptó por el botón, la copia sale como respuesta en la
   misma conversación, que está abierta. La firma hecha en la página no abre la
   conversación, así que esa copia sale como plantilla.
5. **Queda el archivo.** Al enviar, la función guarda ese PDF exacto en el depósito
   privado `customer-papers` y anota su huella en `mechanic_job_reception_files`.
6. **Sin aceptar, se ve y no frena.** El hecho `reception` de la fase
   (`mechanic_job_phase_facts_internal`) agrega «Recepción» a los documentos del
   panel de la etapa, con su marca, y «Lo último» de los avisos dice «Aceptada» o
   «Sin aceptar».
7. **El bodegaje.** Corre sólo con la recepción aceptada, desde el aviso de «lista»
   que de verdad salió, con los plazos de la versión aceptada
   (`job_storage_internal`). Unos días antes le avisa al cliente
   (`taller_bodegaje_aviso_v2`, aviso `storage_notice`). En la entrega se ve
   cuántos días y cuánto suma, con «Agregar a la factura»: lo agrega una persona,
   nunca el sistema, con el servicio «Bodegaje» del catálogo ($1.000, fuera de la
   web). Esa línea pasa de la factura al trabajo y no sale como «Trabajo realizado»
   en el comprobante ni en el correo.

**Encendida el 2026-12-24 a las 06:11 de Chile**, con el sí del dueño a los plazos
(«sí, van esos plazos») y después de probarla de verdad en su celular: llegó el PDF,
apretó «Acepto las condiciones» y su copia volvió por el mismo chat. Desde esa hora
entran los trabajos; los anteriores no llevan condiciones.

**«Firmar con el dedo» va en el mensaje desde las 07:34 de ese día**, cuando Meta aprobó
`taller_recepcion_pdf_v2` como servicio, 25 minutos después de mandarla. Antes se firmó en
la página de verdad con una recepción de prueba: abre en un segundo y queda firmada en 0,8,
y la copia firmada llegó por el mismo chat.

Si un día se apaga y se vuelve a encender:

- Las plantillas tienen que estar aprobadas **y como servicio**: `taller_recepcion_pdf_v2` (o la
  `_v1`), `taller_recepcion_firmada_v1`, `taller_lista_v5` y `taller_bodegaje_aviso_v2`. Se ve
  en la misma pantalla.
- Se enciende en Taller › Avisos y garantía y no por SQL: ahí queda la hora desde la que
  entran los trabajos.
- La guía de ingreso muestra la firma con el dedo («La firma», parte 6), y el asistente la
  sabe (`docs/guides/README.md`).

## Dónde vive cada cosa

| Qué | Dónde |
|---|---|
| Las tablas, los comandos y las reglas | `supabase/migrations/20261224010000_the_papers_carry_the_bike.sql` (lo que ya había, con la bici), `20261224020000_the_customer_accepts_the_reception.sql`, `20261224080000_the_customer_signs_from_whatsapp.sql` y `20261224110000_the_signature_is_kept_whatever_follows.sql` |
| Las pruebas de la base | `supabase/tests/the_customer_accepts_the_reception.sql` y `the_customer_signs_from_whatsapp.sql` |
| Leer, abrir, firmar y mandar desde la app | `job_reception_v1`, `open_job_reception_v1`, `note_job_arrival_v1`, `sign_job_reception_v1`, `send_job_reception_v1`, `job_storage_v1` |
| Lo que ve el cliente en su cuenta | `list_my_job_reception_documents_v1` |
| La página donde firma con el dedo | `/cuenta/firmar#c=<código>`: `reception_sign_view.dart`, `reception_sign_script.dart` y `reception_sign_route.dart` de `services/storefront_html`; `job_reception_by_link_v1` y `sign_job_reception_by_link_v1`, que sólo contestan a quien trae el código |
| Los tres dibujos y sus piezas comunes | `packages/vinabike_public_core/lib/public_store/documents/`: `job_reception_pdf.dart`, `job_quote_pdf.dart`, `delivery_warranty_pdf.dart`, `workshop_paper.dart` (letras, colores, encabezado, condiciones, firma), `workshop_later.dart` |
| Verlos con datos inventados o de un archivo | `packages/vinabike_public_core/tool/render_workshop_papers.dart` |
| Quién los sirve | `services/storefront_html/lib/src/workshop_notice_document_route.dart` (`/cuenta/aviso.pdf`, lo pide WhatsApp) y `delivery_document_pdf_route.dart` (`/cuenta/recepcion.pdf` y `/cuenta/comprobante.pdf`, los pide el cliente) |
| Las plantillas, los botones y sus respuestas | `supabase/functions/_shared/`: `whatsapp_templates.ts`, `whatsapp_job_action_buttons.ts`, `whatsapp_job_action_refusal.ts`; el envío y el archivo, `reception_papers.ts` y `whatsapp-send` |
| La pantalla del mesón | `lib/modules/bikeshop/pages/job_reception_page.dart` (`/taller/pegas/firma/<id>`), `widgets/hand_signature_pad.dart`, `widgets/bike_arrival_sheet.dart`, `services/job_reception_service.dart`; se llega por «Condiciones y firma» al terminar el ingreso por el celular y desde el panel de la etapa |
| Los plazos y el interruptor | Taller › Avisos y garantía: `workshop_customer_notices_page.dart`, `update_workshop_customer_notice_settings_v1` |
| Lo que sabe el asistente | Dos fichas del manual del taller, «Qué garantía tiene lo que hace el taller» y «Con qué condiciones se deja una bici», escritas desde esos mismos ajustes (`shop_manual_terms_internal`, 20261224040000). Cambian solas al guardar un plazo o encender la recepción: no se escriben a mano |

**Lo que no se cambia sin mirar esto:**

- **Un documento, una aceptación y un archivo no se editan ni se borran**
  (`keep_reception_record_internal`). Un texto distinto es otra versión.
- **Guardar la firma va primero y no depende de lo que sigue** (20261224110000): marcar el
  mensaje o pedir la copia pueden fallar sin botarla. El 2026-12-24 la guardia de los
  mensajes enviados rechazaba esa marca y se perdía la firma entera.
- **La firma no se lee desde la app.** La columna `signature` no se puede pedir:
  sale sólo dentro del documento, por los comandos.
- **El código de un enlace no queda a la vista de nadie:** la tabla del enlace guarda
  su huella y el mensaje del chat queda sin él (`withoutLinkCodes`, en
  `whatsapp_job_action_buttons.ts`). Sólo sigue en la cola de envío, que lee el
  servidor y nadie más. Un botón nuevo con código pasa por ahí.
- **La página de la firma se parece al papel, no a la tienda:** sin menú, carro ni chat
  entre las condiciones y la firma, y con el botón «Firmar» siempre a la vista.
- **En el teléfono esa página corre dentro de `main` y el documento no se mueve.** El
  navegador de WhatsApp esconde su barra cuando el documento baja y la trae cuando sube;
  al final de la página eso se repetía solo, cada 0,77 s, con el cliente firmando
  (dueño, 2026-12-24).
- **Las palabras de las condiciones se congelan en la versión**, no en el dibujo:
  cambiar el PDF no cambia lo que alguien aceptó.
- **Un trabajo de prueba usa el celular del taller**, con el interruptor en una
  lista de números. Nunca el de un cliente.
