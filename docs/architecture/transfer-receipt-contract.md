# El comprobante de una transferencia deja el pago anotado

Desde el 2026-12-30, apagado. La base es `20261231026000_a_receipt_notes_the_payment.sql`
(usa los sueldos de `20261231126000`), la lectura es la función `transfer-receipt-read` y la
app, `lib/modules/accounting/transfer_receipts/`. Las cifras del negocio no van aquí.

## Qué resuelve

El dueño paga desde la app de su banco y comparte el comprobante. Eso no anotaba nada: el
pago quedaba sin escribir hasta la cartola, que llega dos o tres veces al mes, y ahí el banco
preguntaba qué era. Ahora el mismo gesto lo deja escrito, y la cartola lo encuentra sola.

**Nunca mueve plata.** Anota una transferencia que ya se hizo, y lo aprieta una persona.

## De dónde llega

| Lugar | Cómo |
|---|---|
| Teléfono | Compartir › «Viñabike ERP» (`IncomingSharePage`). Mientras lee, las opciones de siempre siguen a mano; leído, quedan en «⋯» |
| «Hoy» | La línea «Esperan la cartola»: «Subir un comprobante», o soltarlo encima aunque esté cerrada (`AgentTodayProofDrop`). La ficha se abre encima de la lista |
| Asistente | Una sola imagen adjunta. Se lee al adjuntarla; al mandarla, la respuesta es su ficha (`AIAssistantTranscriptEntry.proof`) y el asistente contesta además sólo si el mensaje pregunta algo |

Los tres muestran lo mismo: `TransferReceiptView` sobre `TransferReceiptController`. Lo que no
es el comprobante de una transferencia hecha sigue su camino de siempre.

## Qué se lee

`transfer-receipt-read` recibe la imagen y contesta monto, día, hora, a quién y número de la
transacción (`_shared/transfer_receipt_read.ts`; el modelo, en la ruta `transfer_receipt` de
`claude_models.ts`). No guarda la imagen, no escribe lo que dice y **nunca devuelve un RUT ni
un número de cuenta**. Compara los cuatro últimos números de la cuenta de origen con los que
imprime la cartola y contesta sólo si salió de la cuenta del taller: sí, no, o no lo dice.
Claude transcribe el número entero y la función lo corta: pedirle «los últimos cuatro» de una
cuenta con guiones falló en los seis comprobantes de verdad de la primera prueba (2026-12-30).

## A qué corresponde

`transfer_receipt_sheet_v1` trae lo que puede ser y `TransferReceiptMatcher` elige, con el
criterio de nombres del banco (`BankCounterpartyIdentity`) y el monto al peso:

1. **Primero, lo que ya está anotado.** El mismo número es el mismo comprobante. Un pago
   igual, a esa persona, ese día o que la cartola ya mostró, es ése: sólo se le guarda la
   imagen. Va primero porque, con dos semanas iguales y una escrita a mano, la única
   pendiente sería la equivocada.
2. **Lo que se debe:** una semana terminada, un pedido, cotización o compra de un proveedor
   (también descontando lo que debe), la cuenta del mes. Si una sola calza, va marcada.
3. **Más de una, o una semana que no es la última que terminó:** se muestran y ninguna va
   marcada. Lo mismo un trabajador por otro monto: puede ser un anticipo, que le bajaría el
   sueldo que viene, o una semana que nadie guardó («Otro sueldo» lleva a Nóminas).
4. **Un proveedor sin nada anotado:** «Compra por ingresar»; la compra que llegue lo usa.
5. **Nada calza:** un gasto. Falta su categoría, que se elige ahí mismo, salvo a quien
   siempre se le anota en la misma.

Lo de otra persona por el mismo monto queda en «Otra opción», nunca marcado. Quien dice a
quién fue lo deja aprendido: la próxima vez ese nombre ya se conoce.

**Lo que no hace:** dividir una transferencia entre dos cosas, ni redondear. Las tres que en
la práctica pagaron un sueldo y algo más se anotan a mano.

## Cómo se anota

`transfer_receipt_note_v1` usa el comando que ya existía para cada cosa, en una transacción:

| Paga | Comando |
|---|---|
| Sueldo | `wages_paid_v1` |
| Anticipo | `register_employee_advance_v3` |
| Proveedor | `supplier_transfer_note_v1` |
| Cuenta del mes y otro gasto | `post_paid_expense_internal`, el gasto de siempre con su medio (lo comparte `post_cash_expense_internal`) |
| Ya estaba escrito | Nada: se le guarda el comprobante |

- **Un comprobante es un pago:** su número es único en el taller, y cada reintento lleva la
  misma llave. Dos toques, dos aparatos o una respuesta perdida son un solo pago.
- **Se anota lo que se vio:** si la semana, la cuenta o el pedido cambió, no se anota nada y se
  vuelve a mirar.
- **Deshacer** usa el deshacer de ese mismo comando. Lo que la cartola ya mostró no se
  deshace. Un sueldo deshecho deja la semana confirmada: se debe.
- **La imagen sube después**, aunque se cierre la pantalla. Si no subió, compartirla otra vez
  la sube sin repetir el pago.

## La cartola

El banco imprime en la cartola el mismo nombre que en el comprobante. Queda guardado como un
nombre más de esa operación (`transfer_receipt_names_internal`), y con él la fila calza sola
aunque la ficha de la persona diga otro.

## Quién lo ve

- Sólo quien lleva la contabilidad (`can_manage_tenant_accounting`), y los sueldos con él.
- **El RUT y las cuentas están sólo en la imagen.** `transfer_receipts` no tiene dónde
  guardarlos, y nadie la lee directo. La imagen queda en Archivos con el contexto
  `transfer_receipt`: la ven quien la subió y quien lleva la contabilidad.
- Interruptor: `company_settings.transfer_receipt_mode` = `on`, o el id de una persona para
  que lo pruebe sólo ella. Sin la fila no existe para nadie. La app de prueba de quien
  administra lo ve igual (`trying_new_things_internal`, `20261231210000`).

## Cómo se probó, y cómo probar un cambio

- **El repaso** (`tool/transfer_receipt/exam.dart`, con sus hechos en `exam_facts.sql`): 67
  transferencias reales de agosto a diciembre, cada una con lo que el ERP sabía esa tarde.
  **Lo que importa es que ninguna quede marcada mal.** La primera versión marcó una: la
  semana correcta no estaba guardada y la anterior, por el mismo monto, era la única
  pendiente. De ahí sale la regla de «la última que terminó».
- **El examen del banco** (`tool/bank_engine/exam.dart`) antes y después, en sus tres modos.
- **Producción con vuelta atrás:** los últimos doce gastos en efectivo dejaron el mismo
  asiento con el camino compartido, y cada clase de pago se anotó y se deshizo con las cuentas
  iguales.
- Base: `supabase/tests/a_receipt_notes_the_payment.sql`. App:
  `test/unit/transfer_receipt_*`, `test/widget/transfer_receipt_view_test.dart`,
  `incoming_share_receipt_test.dart`, `agent_today_proof_test.dart` y
  `ai_assistant_proof_test.dart`.

Los hechos del repaso y del examen son los libros del negocio: se quedan en una carpeta
privada.
