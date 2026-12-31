---
titulo: Portal de clientes
resumen: lo que ve un cliente con cuenta en /cuenta — pedidos, taller, bicis, soporte — cómo entra, cómo se ve y qué sigue pendiente
fuentes: [repositorio]
archivos: [packages/vinabike_public_core/lib/public_store/models/contact_greeting.dart, services/storefront_html/lib/src/reception_sign_view.dart, services/storefront_html/lib/src/reception_sign_script.dart, services/storefront_html/lib/src/reception_sign_route.dart, services/storefront_html/lib/src/workshop_notice_document_route.dart, packages/vinabike_public_core/lib/public_store/documents/job_quote_pdf.dart, supabase/functions/_shared/workshop_notice_document.ts, services/storefront_html/lib/src/claim_page_view.dart, services/storefront_html/lib/src/claim_page_script.dart, services/storefront_html/lib/src/delivery_document_pdf_route.dart, packages/vinabike_public_core/lib/public_store/documents/delivery_warranty_pdf.dart, packages/vinabike_public_core/lib/public_store/documents/job_reception_pdf.dart, packages/vinabike_public_core/lib/public_store/models/customer_claim_words.dart, packages/vinabike_public_core/lib/public_store/models/customer_phone_words.dart, supabase/functions/customer-phone-verification/index.ts, services/storefront_html/lib/src/portal_page_view.dart, services/storefront_html/lib/src/portal_forms_view.dart, services/storefront_html/lib/src/portal_page_route.dart, packages/vinabike_public_core/lib/public_store/models/customer_portal_forms.dart, packages/vinabike_public_core/lib/public_store/models/customer_portal_plans.dart, packages/vinabike_public_core/lib/public_store/models/customer_portal_snapshot.dart, packages/vinabike_public_core/lib/public_store/models/customer_portal_presentation.dart, lib/public_store/pages/customer_dashboard_page.dart, lib/public_store/pages/customer_orders_page.dart, lib/public_store/pages/customer_service_history_page.dart, lib/public_store/pages/customer_bikes_page.dart, lib/public_store/pages/customer_chat_hub_page.dart, lib/public_store/pages/customer_auth_page.dart, lib/public_store/widgets/customer_portal_style.dart, lib/public_store/widgets/customer_portal_layout.dart, lib/public_store/services/customer_account_service.dart, services/storefront_html/lib/src/android_download_page.dart, packages/vinabike_public_core/lib/public_store/models/android_download_words.dart, services/storefront_html/lib/src/portal_chat_view.dart, services/storefront_html/lib/src/portal_chat_script.dart, packages/vinabike_public_core/lib/public_store/models/customer_chat_words.dart]
tablas: [customers, bikes, mechanic_jobs, online_orders, website_settings, conversations, messages, messaging_attachments, mechanic_job_delivery_documents, mechanic_job_reception_documents, mechanic_job_reception_acceptances, mechanic_job_reception_links, customer_portal_claim_codes, customer_portal_phone_verifications, customer_portal_verified_phones, customer_workshop_notice_preferences, workshop_customer_notices, workshop_notice_document_tokens, whatsapp_template_reviews]
revisado: 2026-12-24
---

# Portal de clientes

## Lo esencial

El cliente entra en `/cuenta` (correo o Google) y ve lo suyo del ERP: sus pedidos
web, sus trabajos en el taller (con presupuestos por aprobar), sus bicicletas y
el soporte por chat. No es otra base: lee los mismos `online_orders`,
`mechanic_jobs`, `bikes` y conversaciones, filtrados a su ficha de cliente
(`customers.auth_user_id`) `[Repo]`. De sus trabajos y sus bicicletas recibe sólo
lo que la página muestra ([qué ve de un trabajo](#qué-ve-de-un-trabajo-2026-12-17)).

## Páginas

| Ruta | Página | Qué muestra |
|---|---|---|
| `/cuenta` | `customer_dashboard_page.dart` | Resumen: lo que necesita atención (presupuesto por aprobar, bici lista) y lo último |
| `/cuenta/pedidos` | `customer_orders_page.dart` | pedidos web |
| `/cuenta/cotizaciones` | sólo HTML (`portal_quotes_view.dart`, 2026-11-02) | cotizaciones de la cuenta (`list_my_customer_quotes_v1`); cada una abre `/cotizacion#q=<id>` |
| `/cuenta/servicios` | `customer_service_history_page.dart` | trabajos del taller; `?bike_id=` filtra por bici |
| `/cuenta/bicicletas` | `customer_bikes_page.dart` | sus bicis (dibujadas por tipo: 0 de 472 bicis tienen foto) |
| `/cuenta/chats`, `/cuenta/chats/:id` | `portal_chat_view.dart` del servidor HTML (2026-10-08); en el ERP sigue `customer_chat_hub_page.dart` | soporte: la lista y cada conversación |
| `/cuenta/perfil`, `/cuenta/direcciones` | `customer_profile_page.dart`, `customer_addresses_page.dart`; en el perfil, «Avisos del taller» sólo en HTML (2026-11-05) | datos, direcciones y por dónde le avisamos de su bici |
| `/cuenta/login` | `customer_auth_page.dart` | entrar o crear cuenta |
| `/cuenta/descargas/android` | `android_download_page.dart` del servidor HTML (2026-10-08); en el ERP sigue `android_app_download_page.dart` | la app Android privada, para el equipo |
| `/cuenta/mensajes`, `/cuenta/mensajes/:id` | redirigen a `/cuenta/chats` y `/cuenta/chats/:id` (2026-10-07) | enlaces viejos del chat |
| `/cuenta/vincular#c=<código>` | `claim_page_view.dart` del servidor HTML (2026-11-04) | el QR de la recepción o del comprobante: saluda por el nombre, crea la cuenta (Google o correo) y la liga a la ficha del taller |
| `/cuenta/firmar#c=<código>` | `reception_sign_view.dart` del servidor HTML (2026-12-24) | el botón «Firmar con el dedo» de la recepción: la bici, los plazos, las condiciones y el recuadro para firmar; sin cuenta ni sesión, el código es la llave |
| `POST /cuenta/firmar`, `POST /cuenta/firmar.pdf` | `reception_sign_route.dart` (2026-12-24) | con el código, la recepción dibujada o firmada, y su PDF |
| `POST /cuenta/comprobante.pdf` | `delivery_document_pdf_route.dart` (2026-11-04) | el comprobante de entrega y garantía de un trabajo de la cuenta, dibujado con su sesión |
| `POST /cuenta/recepcion.pdf` | `delivery_document_pdf_route.dart` (2026-12-23) | la recepción de un trabajo de la cuenta, con la aceptación puesta, dibujada con su sesión |
| `POST /cuenta/aviso.pdf` | `workshop_notice_document_route.dart` (2026-11-07) | el PDF de un aviso de WhatsApp (recepción, presupuesto o comprobante), con el código de un solo uso del aviso; lo pide whatsapp-send, no un navegador |

Todas llevan `noindex` por cabecera ([rutas](rutas-y-navegacion.md)).

## En HTML desde el 2026-10-06

`/cuenta`, `/cuenta/pedidos`, `/cuenta/servicios` y `/cuenta/bicicletas` las
responde el servidor HTML (y `/cuenta/cotizaciones`, que nació ahí el
2026-11-02, sin página Flutter), y desde la fase 4b también `/cuenta/perfil` y
`/cuenta/direcciones`, y desde la fase 4c `/cuenta/login`; el soporte y los
enlaces que vuelven de un correo o de Google siguen en Flutter, y entre unas y
otras se pasa con una carga completa. La
página llega sin datos; el navegador pide `POST /cuenta/vista` con el token
del cliente y el servidor lee Supabase como ese cliente: la base decide qué
ve (RLS) y cada lectura filtra la tienda. El token no se guarda ni se anota.
Las reglas (qué va en «Para ti ahora», los estados, el dibujo de la bici, la
garantía) están en el núcleo y Flutter usa las mismas `[Repo]`. Medido contra
Flutter con datos reales anonimizados a 1440 y 412 px: mismos bordes y el
texto a ±1 px `[Repo 2026-10-06]`.

Lo que se guarda (el perfil, la contraseña, agregar, editar, hacer principal o
borrar una dirección) va a `POST /cuenta/accion`: el servidor revisa con las
reglas de `customer_portal_forms.dart`, escribe como el cliente con la tienda
en cada filtro (el cliente y la tienda los pone el servidor) y responde la
página de nuevo; la contraseña va a Supabase Auth con la misma sesión, sin
guardarse. Arreglado en las dos tiendas al mudarlo (2026-10-06): borrar el
RUT o el teléfono ahora los borra (volvían), un obligatorio con sólo espacios
ya no pasa y las fechas de una dirección se escriben en UTC (iban 3 a 4 h
corridas) `[Repo 2026-10-06]`.

**Entrar (fase 4c).** El login HTML entra, crea la cuenta, abre Google y
manda el enlace de «¿Olvidaste tu contraseña?», con las palabras y reglas de
`customer_auth_forms.dart` (Flutter usa las mismas). El navegador llama a
Supabase Auth directo, como Flutter: Auth cuenta los intentos por dirección y,
pasando por el servidor, todos los clientes compartirían una. Lo que Auth da
queda donde lo deja `supabase_flutter` (la sesión en `sb-<ref>-auth-token`, el
verificador PKCE en `flutter.supabase.auth.token-code-verifier`), así que
quien canjee el enlace del correo o la vuelta de Google lo encuentra. Desde el
2026-10-08 la vuelta de Google (`/auth/callback?code=`) y la confirmación de
una cuenta (`/cuenta/login?confirmed=true&code=`) las canjea el mismo login
HTML (`POST /auth/v1/token?grant_type=pkce`, como `exchangeCodeForSession`)
y sigue con `enter`; el código y el verificador se olvidan cuando Auth
contesta (un corte de red los deja para reintentar al recargar); un enlace abierto en otro navegador
no tiene verificador y queda el aviso «Tu cuenta ha sido confirmada». Los
enlaces que fijan una contraseña también son del login HTML (2026-10-08): el
correo de recuperación o de invitación pasa por `auth-action.html` y llega con
`#token_hash=…&type=recovery|invite`; un guion antes de pintar lo lee y lo saca
de la dirección, el login lo verifica (`POST /auth/v1/verify`) y pide «Nueva
contraseña» o «Crea tu contraseña». La sesión del enlace queda sólo en la
página (nunca como la sesión del navegador), cambia la clave por la tienda
(`set-password`: el comando del portal sin código de verificación, que cierra
las demás sesiones; la invitación primero pasa por `enter`), se cierra y el
login dice «Contraseña actualizada / creada». Un enlace usado o vencido dice
«El enlace de recuperación venció…» o muestra «No pudimos validar esta
invitación». Sólo la vuelta de Google del editor (su intención
`google_oauth_editor_intent` en este navegador) vuelve al servidor con
`?enlace=1`, que responde Flutter.
Desde el 2026-12-30 la salida a Google y la llave PKCE son de `vinabikeSession`
(`offersGoogle`, `google`, `pkce`): las usan el login, la página del QR y el
[pago](checkout-y-pedidos.md#entrar-con-google-al-pagar-2026-12-30). La vuelta
muestra «Entrando…» en lugar del formulario, con un tope de 20 segundos, y no
queda en el historial; si no entró, regresa a la página que ofreció el botón
(`vb-google-from`). Dentro de Instagram, WhatsApp y otras apps, donde Google
rechaza el ingreso, el login lo dice y la página del QR deja sólo el correo
`[Repo 2026-12-30]`.
Antes de llamar a Auth el servidor revisa los campos (`check`); la contraseña
no le llega, sólo su forma (cada letra, número o signo cambiado por uno de su
tipo), que es todo lo que miran las reglas. Con la sesión, `enter` crea o
confirma el cliente de la tienda; si no puede serlo, la sesión se cierra y
dice lo mismo que Flutter. Al terminar una recuperación o una invitación el
login vuelve a `/cuenta/login?clave=…` y dice lo que Flutter decía.
Arreglado en las dos tiendas (2026-10-06): el teléfono escrito al crear la
cuenta se perdía si había que confirmar el correo (1 de 7 cuentas); ahora se
guarda al entrar si el cliente no tiene. El gris del panel de la izquierda
llega al fondo de la tarjeta `[Repo 2026-10-06]`.

## Transferencias en la cuenta (2026-12-21)

El resumen de la cuenta también invitaba a transferir. Al activar la revisión
de stock, un pedido que espera al taller deja de figurar entre las tareas del
cliente. Una vez confirmado, el pedido vuelve a pedir atención. El asunto
viene de [Pagos](editor-del-sitio.md) y la cuenta bancaria se muestra en
`/pedido/:id` con el acceso del pedido. [Repo]

`customerOrderColumns` pide el campo calculado `customer_transfer_notice`
en la misma consulta de pedidos, con la sesión del comprador en HTML y Flutter.
`20261222022000_customer_transfer_notice.sql` verifica que la ficha activa
de esa tienda corresponde a la sesión y lee el pedido guardado. Usa la misma
decisión que [la página del pedido](checkout-y-pedidos.md) y omite los datos
bancarios. Quien compró antes de encenderlo (2026-12-23) recibe nulo: ya tenía la
cuenta a la vista y la sigue viendo. [Repo]

**Prueba con sesión de cliente (2026-12-21).** En
`supabase/tests/customer_transfer_notice.sql`, el comprador hace el pedido por
`create_public_online_order_with_access` con un producto publicado y su IVA.
Insertar sólo la cabecera dispara el cálculo de impuestos antes de tener
líneas y aborta con `23514`. Antes de comprobar el aviso nulo en sombra, la
prueba verifica que el comprador puede leer el pedido y su línea. Una consulta
sin filas también devolvería nulo. [Repo]

## «Soporte» en HTML (2026-10-08)

Los chats del portal (7 conversaciones en toda su vida al 2026-10-06, 105
mensajes, todos de texto `[Prod 2026-10-08]`) los dibuja el servidor desde la
fase 4h, con las palabras y reglas del núcleo (`customer_chat_words.dart`)
que la copia Flutter del ERP también usa. La página calza la ventana bajo el
encabezado, sin franja: la lista con su «Nueva consulta», o la conversación
con sus avisos («Esperando respuesta del equipo…», archivada, cerrada), los
mensajes por día, las solicitudes de la tienda (aprobar o pedir cambios a un
presupuesto, confirmar una entrega; un pago sólo informa) y los archivos, y
al lado, en ancho, el trabajo del que trata.

- Lee y escribe **como el cliente**: la base decide qué conversación, mensaje
  o archivo ve (`messaging_can_read_conversation_messages`,
  `messaging_attachment_storage_can_read`) y las acciones son sus funciones
  auditadas (`create_customer_support_request`, `mark_conversation_read`,
  `respond_to_action_request`). Cada lectura nombra la tienda.
- En vivo con Supabase Realtime (la sesión del cliente; la seguridad de filas
  filtra los cambios); sin conexión, pregunta cada 15 s mientras se ve.
- Un mensaje lleva su `client_message_id`: si se pierde la respuesta y se
  reenvía, no queda dos veces. Lo asegura la base
  (`messages_one_per_client_key`, 2026-10-08), no la consulta previa: dos
  envíos a la vez no alcanzan a verse.
- Una consulta o un mensaje llegan hasta 8.000 caracteres y la nota de
  «Solicitar cambios» hasta 1.000, los topes de la base; las dos tiendas cortan
  ahí (`customerChatMessageMaxLength`, `customerChatNoteMaxLength`), contando
  puntos de código como la base, no caracteres de Flutter ni unidades UTF-16.
- El contexto de una factura no se muestra: `sales_invoices` deja leer a la
  tienda (`customer_id = auth.uid()` nunca calza con un cliente del portal);
  el de un trabajo sale de los trabajos del propio cliente `[Prod 2026-10-08]`.

## La descarga de Android del equipo (2026-10-08)

`/cuenta/descargas/android` no es del cliente: el equipo entra con su correo y
baja el APK privado del ERP. La dibuja el servidor HTML con las palabras de
`android_download_words.dart` (las mismas de la copia Flutter del ERP). El
servidor firma y lee el manifiesto **como la cuenta** (`POST
/cuenta/descargas/android/version`): Storage sólo lo deja leer a un perfil
activo del tenant, y lo valida `AndroidReleaseManifest` del núcleo. El
navegador baja las partes, revisa tamaño y SHA-256 de cada una y del total, y
guarda el archivo. Storage esconde lo que no deja leer: una cuenta sin perfil
ve «todavía no está publicada», igual que en Flutter `[Repo 2026-10-08]`.

## La cuenta queda con la ficha del taller (2026-11-04 → 05)

La mayoría de los clientes del taller nunca dejó correo: de 1.800 fichas
activas, 536 tienen teléfono y 83 correo `[Prod 2026-11-04]`. Una cuenta nueva
del portal nace con su propia ficha vacía; para ver sus trabajos tiene que
quedar con la del taller. Hay tres caminos, y los tres terminan en el mismo
paso de la base (`link_portal_account_to_customer_internal`: archiva la ficha
vacía, copia sus direcciones y la ficha del taller toma la cuenta y el
correo):

1. **El QR** del comprobante o de la recepción (`/cuenta/vincular#c=…`). El
   código va en el fragmento, que no llega a ningún servidor ni a GA4; la
   página lo pasa a la pestaña y saluda por el nombre de pila
   (`peek_customer_portal_claim_code_v1`, sin teléfono ni correo). Con Google
   liga al volver; con correo deja el código en los metadatos de la cuenta y
   liga al entrar, en el navegador donde se confirme. El teléfono que escribe
   tiene que calzar con el de la ficha (`phone_mismatch`).
2. **El correo confirmado**: si el taller ya tenía ese correo, liga al crear
   la cuenta (`provision_current_public_store_customer`, arreglado en
   20261104240000: antes lo frenaba la guardia de identidad). El correo es
   único por tienda, así que no hay dos fichas que elegir.
3. **El teléfono confirmado por WhatsApp** (20261105010000). Ligar por un
   teléfono escrito le mostraría a un extraño los trabajos y facturas de
   otro, así que primero se confirma: el portal ofrece «Confirma tu teléfono»
   a una cuenta sin historial propio, `customer-phone-verification` manda un
   código de 6 dígitos con la plantilla de autenticación
   `codigo_verificacion_v1` (10 minutos, 5 intentos, un código por minuto,
   cinco al día por cuenta y por número) y, al escribirlo, la cuenta queda con
   la única ficha sin cuenta que tiene ese número. Con varias fichas no elige
   (teléfono compartido); con historial propio no archiva nada. Es
   bidireccional: si el taller crea la ficha después, el portal la liga al
   entrar (`customer_portal_phone_state_v1`, `linked_now`). El código nunca
   vuelve a quien llama ni queda en el chat; la base sólo guarda su hash con el
   id.

Lo enciende el taller en Configuración › WhatsApp («Confirmar teléfono en el
portal», `customer_portal_phone_verification_enabled`), sólo con la plantilla
aprobada por Meta. El trabajo entregado muestra en `/cuenta/servicios` su
garantía (días que quedan) con «Descargar comprobante», y su factura.

**La recepción (2026-12-23).** Un trabajo que se recibió con condiciones muestra
además «Recepción»: cuándo y cómo se aceptaron («por WhatsApp», «con el
presupuesto», «con tu firma en el taller», «con tu firma, por WhatsApp») o «Por
aceptar», y «Descargar recepción», el mismo PDF que llegó por WhatsApp. Sale la versión que el cliente
aceptó; si ninguna, la última que se le entregó (`list_my_job_reception_documents_v1`).
La firma dibujada va en el PDF y nunca en el HTML de la cuenta. Se acepta por
WhatsApp o en el mesón, no desde la cuenta. El contrato es
`docs/architecture/documentos-para-el-cliente.md` `[Repo 2026-12-23]`.

**La firma desde el mensaje (2026-12-24).** «Firmar con el dedo» abre
`/cuenta/firmar#c=…`. La página llega igual para todos, sin datos de nadie; el
código pasa a la pestaña, sale de la dirección antes de pintar y se manda en el
cuerpo de `POST /cuenta/firmar`, que contesta el papel ya dibujado (`open`,
`signed`, `closed` o `gone`). No lleva menú, carro, chat ni GA4, y responde con la
tienda cerrada. La firma va en los puntos del recuadro, con la huella de la versión
que se vio. Lo dibujado queda ahí si falla la conexión `[Repo 2026-12-24]`.

**La barra del navegador de WhatsApp (2026-12-24).** En Android ese navegador se
presenta como Chrome con `WA4A/…` al final, esconde su barra negra cuando el
documento baja y la trae cuando sube. Al final de una página que apenas pasa la
pantalla eso se vuelve un ciclo: la barra se va, la pantalla crece y empuja el
documento hacia arriba; la barra vuelve y el anclaje del navegador
(`overflow-anchor`) lo baja de nuevo. En `/cuenta/firmar` pasaba cada 0,77 s. Se
arregla con `overflow-anchor:none`, y ahí además la página corre dentro de `main`,
así que la barra no se mueve nunca. Medidas ese día, `/`, `/cuenta/vincular` y
`/cotizacion` no entran en el ciclo. Se reproduce sin teléfono cambiando el alto de
la pantalla emulada (733 y 785) según hacia dónde se movió el documento. En 14 días
se abrieron 40 páginas de la tienda dentro de WhatsApp `[Prod 2026-12-24]`.

## Qué ve de un trabajo (2026-12-17)

Su estado, sus fechas, el total y **«Trabajo y repuestos»**: los mismos nombres del
presupuesto y del comprobante («Mantención de freno · Cámara 29, válvula auto»),
desde que el taller se lo dijo. Antes mostraba «Lo que pediste», «Diagnóstico» y
«Trabajo realizado» tal como los anota el taller, que a veces son un recado entre
mecánicos, y las notas de la bicicleta. Ninguna de esas notas se lee ya desde la
tienda: los trabajos llegan por `list_my_workshop_jobs_v1` (con su bicicleta, un
viaje menos) y las bicicletas por `list_my_bikes_v1`; algo nuevo que mostrar se
agrega ahí, nunca leyendo la fila `[Repo 2026-12-17]`.

Los dos PDF dicen además cómo está cada cosa según el diagnóstico y lo que quedó
**para más adelante**; qué entra y por qué, en `docs/architecture/entrega-y-garantia.md`,
«Los papeles que recibe el cliente».

## Los avisos del taller y lo que elige el cliente (2026-11-05)

Desde la 1.0.48 el taller avisa solo en cuatro momentos: la bici recibida, el
presupuesto listo, la bici lista para retirar y la entrega con su comprobante
y su garantía (20261105130000; cómo y cuándo, en
`docs/architecture/avisos-del-taller.md` «Avisos del taller al cliente»). Cada aviso
lleva a `/cuenta/servicios` a quien ya tiene cuenta, o a
`/cuenta/vincular#c=…` con un código nuevo a quien todavía no: el aviso de la
recepción es la otra puerta del QR, y la que llega a quien no estaba en el
mesón `[Repo]`.

Avisa todo trabajo con la bici o el componente en el taller, también los de
«Presupuestar primero» (`quotation` con la bici recibida), que son casi todos:
la primera versión miraba sólo `service` y callaba 64 de 71 recepciones de los
60 días anteriores (corregido en 20261105185000). Probado de punta a punta el
2026-11-05 con el cliente «Test» (PG-00667): los cuatro correos salieron, y
por WhatsApp el presupuesto y la lista con las plantillas antiguas mientras
Meta revisa las `taller_*_v1` `[Prod 2026-11-05]`.

**Con botón (2026-11-07, 20261107120000).** El dueño vio los avisos en su
teléfono: «parecen de esos SPAM que te mandan desde la cárcel». Las `_v1` van
como texto con el link largo del código. Las `taller_*_v2` llevan título, el
pie «Viñabike · Taller de bicicletas» y un botón que abre la misma
`/cuenta/vincular#c=…`: la dirección fija termina en `#c=` y el código va como
sufijo del botón, porque Meta codifica los caracteres especiales de la parte
variable. Con botón, el código se genera también para quien ya tiene cuenta, y
la página lo lleva a entrar con la suya (`already_yours` → `/cuenta`).
«Listo para retirar» trae el mapa del taller y el horario en el texto. Se
crearon en Meta el 2026-11-07 y salen apenas las aprueba; hasta entonces sigue
la `_v1` `[Prod 2026-11-07]`.

**Con el PDF arriba (2026-11-07, 20261107130000).** Sobre el lienzo de los
avisos el dueño eligió la versión con documento: el presupuesto llega como PDF
con su monto en el texto y dos respuestas rápidas, «Aprobar presupuesto» (que
aprueba de verdad, como en el ERP) y «Tengo una consulta»; la entrega llega
con el comprobante en PDF y «Guardar en mi cuenta» (`taller_presupuesto_pdf_v1`,
`taller_entregada_pdf_v1`). El PDF lo dibuja el servidor HTML en
`POST /cuenta/aviso.pdf` con el mismo estilo de los documentos de la tienda
(`job_quote_pdf.dart`, y el comprobante de siempre); lo pide whatsapp-send con
un código de un solo uso que la base deja al despachar el aviso
(`workshop_notice_document_tokens`: sólo la huella, 2 días, 10 lecturas), lo
sube a Meta y lo manda por id. El código va en el cuerpo de la petición, nunca
en una dirección. Se encienden con
`company_settings.workshop_notice_documents_enabled` y salen cuando Meta las
aprueba; un trabajo que no puede llevar PDF sale con la `_v2` `[Repo]`.

**Sólo plantillas de servicio (2026-11-07, 20261107140000).** Meta dejó
`taller_lista_v2` (el mapa y «Te esperamos …») como MARKETING al crearla,
aunque se pidió UTILITY. Un mensaje de publicidad cuesta más, Meta lo retiene
a quien ya recibió mucha publicidad y supone que el cliente la aceptó: un
aviso del taller sólo sale con una plantilla aprobada como UTILITY. La
`taller_lista_v3` dice lo mismo con «Puedes retirarlo …» y Meta la dejó como
UTILITY al crearla `[Prod 2026-11-07]`.

En «Mi cuenta › Perfil», entre «Datos personales» y «Seguridad», la sección
«Avisos del taller» tiene un interruptor por canal (correo, WhatsApp): se
guarda al tocarlo (`notice-prefs` → `set_my_workshop_notice_preferences_v1`) y
dice qué queda. Un canal que la ficha no puede recibir —sin correo, o un
teléfono que no es celular— se ve apagado y deshabilitado con lo que falta, y
conserva lo que el cliente eligió para cuando lo agregue. Sin elegir, por los
dos: es lo que pidió el dueño («correo y WhatsApp las dos, dale con todo»); y
que el cliente pueda apagar uno es la regla que dejó para las cotizaciones
(«que el cliente pueda elegir») `[Dueño]`. Sólo en el servidor HTML: ninguna
ruta de vinabike.cl dibuja el perfil en Flutter desde el 2026-10-08.

## «Cómo te saludamos» (2026-11-21)

En «Mi cuenta › Perfil», entre «Datos personales» y «Avisos del taller», el
cliente elige con qué nombre empiezan los avisos del taller, los correos y los
mensajes: «así yo no voy a tener que yo manualmente estar uno por uno
definiendo cómo se le va a llamar a cada uno» `[Dueño]`. Cada opción se ve por
el nombre que da («María», «María José», «José», el nombre completo; cada
nombre una vez, `contactGreetingChoices`) y «Otro nombre» abre su campo (una
línea, 60 letras). Se guarda al tocarla (`greeting` en `POST /cuenta/accion` →
`set_my_customer_greeting_v1`, sólo la ficha de la propia cuenta en su tienda)
y la página vuelve dibujada. El taller elige lo mismo en la hoja «Datos» del
cliente. El encabezado de la tienda y el resumen saludan con ese nombre: el
encabezado lo pide como la columna calculada `greeting_name`, así la regla no
se repite en JavaScript `[Repo 2026-11-21]`.

La regla es una sola: `contact_greeting.dart` en el núcleo y
`contact_greeting_name_internal` en la base, con los mismos casos en sus
pruebas. Sin elegir, el primer nombre; un nombre compuesto de la lista de
`whatsapp-send` («María José», «Juan Pablo») parte con dos nombres, al
desplegar y al crear la ficha (20261121200000). La guardia de la ficha
(`guard_customer_identity_update`) deja que la cuenta cambie su saludo, igual
que su nombre y su teléfono.

## Cómo se ve: dirección «Sendero» (2026-09-26)

El dueño encontró el portal anterior «AI'ish and childish» y aprobó la dirección
D «Sendero», sacada de sitios de marcas MTB (Commencal, Fox, RockShox, YT…):
contenedores rectos, títulos condensados en mayúsculas con etiquetas chicas
espaciadas, base clara con **un** acento, botones rectos de 40–48 px, foto a
sangre con el texto abajo, líneas de 1 px en vez de sombras. El primario del
sitio (navy `#123F68` desde el 2026-09-26) es la acción; el naranjo marca «te
necesita». Esa dirección la eligió el dueño `[Dueño]`; desde el 2026-12-06 no
es una regla escrita sino lo que está construido, porque el aspecto lo crea
Claude (`CLAUDE.md`) `[Repo]`.

Las fotos del portal salen del editor (`theme_customer_portal_image`,
`theme_customer_portal_workshop_image`), no del código.

## Seguridad de las cuentas

- Cualquiera puede crear cuenta (correo o Google). Una cuenta de cliente **no**
  es personal del taller: desde el 2026-09-23 no ve el catálogo por la tabla
  (lo ve por las funciones públicas, como cualquier visitante), y no lee costos
  ([seguridad](seguridad.md)).
- El portal sólo muestra filas del cliente dueño de la sesión.

## Pendiente

- El login `/cuenta/login` no pasó por «Sendero» (en Flutter y en HTML se ve igual).
- Para mirar el portal sin sesión (un agente no ingresa contraseñas):
  `test/widgets/customer_portal_pages_test.dart`.

## En el código y la base

- Estilo y piezas: `customer_portal_style.dart`, `customer_portal_layout.dart`,
  `customer_job_row.dart`, `customer_order_row.dart`, `customer_bike_card.dart`,
  `customer_bike_drawing.dart`; datos en `customer_account_service.dart`.
- Reglas puras, en el núcleo (`packages/vinabike_public_core`):
  `customer_portal_presentation.dart`, `customer_portal_plans.dart`,
  `customer_portal_snapshot.dart`, `customer_bike_drawing_geometry.dart`,
  `portal_time_zone.dart`.
- HTML: `services/storefront_html/lib/src/portal_page_view.dart` (la vista),
  `portal_page_css.dart`, `portal_page_script.dart` y
  `portal_page_route.dart` (`/cuenta/vista`, `/cuenta/archivo`,
  `/cuenta/accion`); el perfil y las direcciones en `portal_forms_view.dart`;
  lecturas en `SupabasePublicReads.customerPortal`, escrituras en
  `customerWrite` y `customerAuth`; la búsqueda de Maps en `places_script.dart`
  (la misma del checkout).
- El login en HTML: `login_page_view.dart`, `login_page_css.dart`,
  `login_page_script.dart`; `check` y `enter` en `portal_page_route.dart`, el
  alta en `SupabasePublicReads.customerEnter`.
- Reglas de los formularios en el núcleo: `customer_portal_forms.dart`,
  `customer_auth_forms.dart`, `self_password_rules.dart`,
  `customer_address.dart`, `auth_input_validation.dart`.
- Tablas: `customers` (`auth_user_id`), `customer_addresses`, `online_orders`, `mechanic_jobs`, `bikes`.
- El QR y la cuenta: `claim_page_view.dart`, `claim_page_script.dart`,
  palabras en `customer_claim_words.dart`; `claim-peek` y `claim` en
  `portal_page_route.dart`. El comprobante y la recepción:
  `delivery_document_pdf_route.dart` y los PDF compartidos con el ERP,
  `delivery_warranty_pdf.dart` y `job_reception_pdf.dart`; las piezas que
  comparten los tres papeles, en `workshop_paper.dart`, y «Para más
  adelante», en `workshop_later.dart`.
- La firma desde el mensaje: `reception_sign_view.dart`,
  `reception_sign_script.dart` y `reception_sign_route.dart`; lecturas
  `receptionByLink` y `signReceptionByLink` → `job_reception_by_link_v1` y
  `sign_job_reception_by_link_v1`. Tabla: `mechanic_job_reception_links` (sólo la
  huella).
- Los PDF de los avisos: `workshop_notice_document_route.dart` (`POST
  /cuenta/aviso.pdf`, lectura `workshopNoticeDocument` →
  `workshop_notice_document_v1`), el presupuesto en `job_quote_pdf.dart` y la
  recepción en `job_reception_pdf.dart`; del
  lado de WhatsApp, `supabase/functions/_shared/workshop_notice_document.ts`
  y `whatsapp-send`. Tabla: `workshop_notice_document_tokens` (sólo la huella).
- El teléfono: `phone-send` y `phone-confirm` en `portal_page_route.dart`,
  el diálogo en `portal_forms_view.dart` (`_phoneDialog`), palabras en
  `customer_phone_words.dart`; la función `customer-phone-verification` y la
  plantilla en `supabase/functions/_shared/whatsapp_templates.ts`.
- Tablas del QR y del teléfono: `customer_portal_claim_codes`,
  `customer_portal_claim_attempts`, `customer_portal_phone_verifications`
  (sólo hash), `customer_portal_verified_phones`.
- Superficie registrada: fila «Customer portal» de `canonical-ui-surfaces.md`.
- El saludo: `contact_greeting.dart` (núcleo), `_greetingPreference` en
  `portal_forms_view.dart`, `greeting` en `portal_page_route.dart` y
  `customerGreeting` en `public_reads.dart`; en la base
  `customers.greeting_style`/`greeting_custom_name`,
  `set_my_customer_greeting_v1`, `greeting_name(customers)` y
  `contact_greeting_name_internal`.
