---
titulo: Horario de atención
resumen: el horario lo manda el ERP; cómo llega a cada lugar que lo muestra, cuáles se escriben solos, cuáles a mano y cómo avisa si uno cambia por su cuenta
fuentes: [consolas-google, instagram-y-meta, repositorio]
archivos: [supabase/functions/business-hours-sync/index.ts, supabase/functions/_shared/business_hours_sync.ts, supabase/functions/_shared/business_hours.ts, supabase/functions/_shared/google_business_connection.ts, lib/modules/settings/pages/business_hours_settings_page.dart, packages/vinabike_public_core/lib/public_store/models/public_business_hours.dart]
tablas: [business_hours_places, business_hours_sync, business_hours_sync_runtime, google_business_connections, workshop_calendar_days, website_settings]
revisado: 2026-12-31
---

# Horario de atención

## Lo esencial

**Manda el ERP** (Configuración › Horario de atención). «Ese horario es el que
debería mandar y propagarse para todo el resto… donde sea que haya algún
horario» `[Dueño 2026-12-25]`. Un cambio se publica solo donde se puede. Un
lugar que cambia por su cuenta no se deshace: queda «Distinto», avisa una vez
en la campana y la persona elige entre volver al del ERP o usar ese en todos.

Hasta ese día mandaba Google sin que nadie lo supiera: la lectura diaria de la
ficha escribía su horario encima del ERP, y la pantalla lo mostraba como
«Ajuste manual». Además la pantalla guardaba una forma que la base no entiende,
y apretar «Guardar» habría dejado al taller cerrado toda la semana para los
recordatorios y las métricas (de 39 horas abiertas a ninguna, ensayado con
rollback) `[Prod 2026-12-25]`.

## Cada lugar

| Lugar | Cómo se lee | Cómo se escribe |
|---|---|---|
| Página web | las páginas del `sitemap.xml` que no son productos, como las ve un cliente | el pie, Contacto, Nosotros y el JSON-LD leen el del ERP; un texto escrito a mano en un bloque se corrige en el editor |
| Google Maps | la ficha, con la cuenta conectada; sin ella, el dato público (Places) | con la cuenta conectada: la semana y los días cerrados (horario especial) |
| Facebook | el campo `hours` de la página | el mismo campo |
| WhatsApp de los avisos | la descripción del perfil | la misma descripción |
| Instagram | la biografía | **a mano**: Meta no deja editarla por programa; la pantalla copia el texto ya corregido |
| WhatsApp del local | no se puede | **a mano**, en ese teléfono; la pantalla pide confirmarlo |

- Se mira cada seis horas y una hora después de publicar: Google revisa el
  cambio y la página web demora en armarse.
- Los días cerrados del ERP van a Google Maps como horario especial. El ERP
  recuerda qué fechas escribió: si se quita un cierre, se quita allá, y lo que
  otra persona escribió en Google para otra fecha se respeta.
- Un texto sólo se compara en los días que nombra: una biografía que dice
  «Lunes a viernes» no contradice al sábado.

## La cuenta de Google

Una cuenta de servicio no puede administrar una ficha, así que una persona
conecta la suya una vez («Conectar»). Google vuelve por `gmail-oauth`, la única
dirección registrada en el cliente OAuth del proyecto; un `state` que empieza
con `gbp_` es de aquí, lo crea la base, dura quince minutos y sirve una vez. La
llave queda en Vault y sólo la lee el servidor. Google muestra un aviso de
«app no verificada»: es la nuestra, en producción y con menos de cien cuentas
`[Consola 2026-12-25]`. Si alguien quita el permiso, la pantalla vuelve a decir
«Conectar» y se sigue leyendo lo público. La de Viñabike quedó conectada el
2026-12-31 `[Prod 2026-12-31]`; la de Meta se renovó ese día y desde entonces se
renueva sola.

Las API de Business Profile piden una aprobación aparte de habilitarlas: sin
ella la cuota es cero y todo responde 429. El proyecto `vinabikeapp` ya la tiene,
con 300 pedidos por minuto `[Consola 2026-12-25]`. El mismo permiso alcanza para
leer y contestar las reseñas de la ficha.

## Trampas

- **Una sola forma.** Google usa dos (Places, `{"open":{"day":1,"time":"1030"}}`,
  y Business Profile, `{"openDay":"MONDAY","openTime":{"hours":10}}`, que además
  omite lo que vale cero). `business_hours_json` se guarda siempre en la de
  Places: un disparador convierte lo que llegue, también de una versión antigua
  de la app, y rechaza lo que no entiende.
- **La biografía de Instagram no se puede guardar desde el computador**: «You
  need an email or confirmed phone number» `[IG 2026-12-25 y 2026-12-31]`. La
  página manda el nombre, el usuario, el enlace y la biografía, pero no el
  correo, y el servidor lo exige. No lo arregla tener correo y teléfonos en la
  cuenta de Meta (los tiene), ni poner el correo público del negocio en «Cuenta
  profesional» (se puso el 31-dic y ese formulario sí guarda). Se cambia desde
  la app de un teléfono, con «Copiar texto».
- **La llave de Meta viene envuelta**: `get_meta_channel_access_token` devuelve
  `{"access_token": …}`. Usarla entera da error 190, que parece llave vencida.
- Un lugar nuevo se agrega en cuatro partes: la restricción de
  `business_hours_places`, `business_hours_note_place`, `business_hours_sync.ts`
  y la pantalla.

## En el código y la base

- Pantalla: `business_hours_settings_page.dart` con `business_hours_board_v1`,
  `save_business_hours_v1` y `business_hours_place_command_v1`.
- La pasada: `dispatch_business_hours_sync` (pg_cron a la hora y 12, y al tiro
  cuando cambia el horario) llama a `business-hours-sync` con un boleto de un
  solo uso. Interruptor: `business_hours_sync_runtime.enabled`.
- Avisos: `erp_notifications` de tipo `business_hours_differs`; se dan por
  vistos solos cuando el lugar vuelve a calzar.
- Pruebas: `supabase/tests/one_schedule_ruled_by_the_erp.sql`,
  `business_hours_test.ts`, `business_hours_sync_test.ts` y
  `test/widget/business_hours_settings_page_test.dart`.
- El asistente lo explica con la ficha `horario_del_local` del manual del
  taller (`shop_manual_entries`): si cambia un botón de la pantalla, se corrige
  ahí también.

## Fuentes

- [Consolas de Google](../fuentes/consolas-google.md) ·
  [Instagram y Meta](../fuentes/instagram-y-meta.md) ·
  [repositorio](../fuentes/repositorio.md)
- [Business Information API: `locations.patch`](https://developers.google.com/my-business/reference/businessinformation/rest/v1/locations/patch) ·
  [página de Facebook, `hours`](https://developers.facebook.com/docs/graph-api/reference/page/) ·
  [cuenta de Instagram](https://developers.facebook.com/docs/instagram-platform/instagram-graph-api/reference/ig-user/)
