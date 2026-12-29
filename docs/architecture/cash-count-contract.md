# La caja: contarla y explicar la diferencia

Cómo se lleva el efectivo del taller desde el 2026-12-17. La base es
`20261218008000_the_cash_is_counted.sql`; la página, `20261218009000`. Las
pantallas están en `canonical-ui-surfaces.md` («Caja» y «Contar la caja»).

## Qué resuelve

El taller lo pidió (2026-08-24): un contador de caja con opciones «para que se
condiga con las facturas». Hasta entonces se contaba por chat, nada quedaba
anotado y el libro se alejaba del cajón. Reconstruido con los conteos dichos por
chat, casi todo lo que faltaba tenía explicación y era lo mismo cada vez: un
flete pagado al recibir, un cobro anotado con el medio equivocado, un adelanto.

## La regla

**Lo contado manda.** Al guardar un conteo el libro queda en lo que se contó.

1. Lo que se explica se anota como lo que es: un gasto, un cobro corregido, un
   anticipo, plata para el banco.
2. Lo que no se explica va a «Diferencias de Caja» (6199), con el conteo como
   origen del asiento (`source_module = 'cash_counts'`).
3. Nada detiene un conteo. Se guarda aunque no calce y aunque una de las cosas
   que traía no se pueda anotar: esa queda nombrada y las demás se anotan.

`cash_counts` guarda lo contado, los billetes, lo que debería haber, la
diferencia, lo que se anotó, quién y cuándo. Se lee con RLS y sólo la escribe
`record_cash_count_v1`.

## Las cuentas

| Cuenta | Para qué |
|---|---|
| La del medio de pago «efectivo» | La caja (`tenant_cash_account_internal`) |
| 6199 «Diferencias de Caja» | Lo que faltó o sobró sin explicación |
| 1102 «Efectivo entregado por depositar» | Lo que alguien se llevó al banco y la cartola todavía no muestra |

Un taller que no las tiene las recibe al primer uso
(`cash_side_account_internal`).

Lo que se lleva al banco **no** se anota directo en la cuenta del banco: quedaría
un saldo que la cartola no respalda. Pasa por 1102 y sale de ahí cuando la
conciliación encuentra el depósito. La página dice cuánto hay ahí y desde cuándo.

## Qué parece faltar

`cash_count_context_v1` propone, y una persona decide:

- **Un flete sin anotar.** La empresa de envíos manda el monto y quién recibió.
  Sólo cuenta si además llegó su factura a nombre del taller: un envío que pagó
  quien lo mandó no la trae (`freight_to_record_internal`).
- **Un cobro «en efectivo» que llegó por transferencia**: mismo monto y mismo
  nombre en un aviso del banco de esos días.
- **Alguien que se llevó la bici y quedó debiendo**: pudo pagar en efectivo.

Sólo se ofrece lo que va para el lado de la diferencia: si la caja cuadra,
anotar algo la descuadraría.

## Lo que se anota tarde

Un flete que se anota después de un conteo, pero que se pagó antes, ya estaba
dentro de esa diferencia. El gasto baja «Diferencias de Caja» y el conteo queda
explicado con él; la caja del libro no se mueve (`explain_cash_count_internal`).
Si ese gasto se borra, el conteo vuelve a como estaba.

## Contar de nuevo

En menos de dos horas, un conteo corrige al anterior: se compara con lo mismo, la
diferencia es una sola y el aviso al dueño cambia de cifra en vez de repetirse.
Después de dos horas es otro conteo. Es el mismo plazo en que la app guarda un
conteo a medias.

El envío lleva una identidad que vive con el borrador: si se corta la conexión, el
reintento no cuenta dos veces. Si el primero había llegado con otra cifra, el
segundo lo corrige (`CashCountController._correctArrived`).

## Quién se entera

- **Una vez por semana** (`cash_count_due_internal`, `20261230130000`). A los siete
  días del último conteo, «Hoy» pone «Contar la caja · Van 7 días» desde 45 minutos
  antes de cerrar. Antes de esa hora sale sólo si el último conteo dejó mil pesos o más
  sin explicar, tres días de cada diez (`20261231016000`, `agent_today_quiet_mode`; sin
  él, desde la mañana hasta que se cuenta). El aviso del cierre del día la nombra sólo si
  ya tocaba, con los días que lleva. Contarla antes siempre se puede.
  Hasta el 29 de diciembre se pedía todos los días al cerrar: nadie la contó desde
  que está en el ERP, y el aviso repitió «la caja sin contar» siete noches de siete.
  Por chat se contaba cada ocho días más o menos, entre las once y las seis.
- Al guardar, quien manda recibe el aviso con lo contado y lo que falta
  (`cash_counted`, `cash_counted_push.ts`).

## Trampas

- `expenses` borra su asiento y su rastro con varios disparadores; el que
  devuelve la explicación a un conteo tiene que correr al final, por eso se llama
  `zzzz_unexplain_cash_count`.
- «Cuánto hay» dice de más mientras haya fletes sin anotar: la página los muestra
  con su total al lado.
- Los conteos anteriores al 2026-12-17 vienen de los mensajes del taller
  (`source = 'chat'`): tienen fecha, no hora.
