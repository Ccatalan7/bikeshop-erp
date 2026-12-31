import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/models/record_change.dart';
import 'package:vinabike_erp/shared/widgets/change_mark_copy.dart';

import '../support/fake_change_history_service.dart';

void main() {
  // Martes 29 de diciembre de 2026, 17:00 en el taller.
  final now = DateTime.utc(2026, 12, 29, 20);
  DateTime ago({int days = 0, int hours = 0, int minutes = 0}) =>
      now.subtract(Duration(days: days, hours: hours, minutes: minutes));

  RecordChange change(Map<String, dynamic> map) => RecordChange.fromMap(map)!;

  test('la hora, en el reloj del taller', () {
    expect(changeWhen(ago(minutes: 18), now: now), '16:42');
    expect(changeWhen(ago(minutes: 18), now: now, withDay: true), 'hoy 16:42');
    expect(changeWhen(ago(days: 1), now: now), 'ayer 17:00');
    expect(changeWhen(ago(days: 1), now: now, short: true), 'ayer');
    expect(changeWhen(ago(days: 4), now: now), 'vie 17:00');
    expect(changeWhen(ago(days: 20), now: now), '9 dic');
    expect(
      changeWhen(ago(days: 20), now: now, withDay: true),
      '9 dic 17:00',
    );
    expect(changeWhen(DateTime.utc(2025, 12, 12, 15), now: now), '12 dic 25');
    // 00:30 del 29 en el taller ya es «hoy», aunque en UTC sean las 3:30.
    expect(changeWhen(DateTime.utc(2026, 12, 29, 3, 30), now: now), '0:30');
    expect(
      changeWhen(DateTime.utc(2026, 12, 29, 2, 30), now: now),
      'ayer 23:30',
    );
    expect(changeDay(ago(days: 20), now: now), 'mié 9 dic');
    expect(changeDay(ago(days: 1), now: now), 'Ayer');
  });

  test('quién y cómo', () {
    (String, String?) said(
      Map<String, dynamic>? actor, {
      String aspect = 'deadline',
      String? what,
      String? note,
    }) {
      final parsed =
          change(changeMap(aspect, now, actor: actor, what: what, note: note));
      return (changeActorName(parsed.actor), changeHow(parsed));
    }

    expect(said(personActor('Vera Ejemplo')), ('Vera', null));
    expect(
      said(personActor('Vera Ejemplo', source: 'proposal')),
      ('Vera', 'Aceptó la propuesta de Claude'),
    );
    expect(
      said(personActor('Vera Ejemplo', source: 'bank')),
      ('Vera', 'Con el aviso del banco'),
    );
    expect(said(claudeReadTheChat), ('Claude', 'Leyó el chat'));
    expect(said(customerButton), ('Cliente', 'Con el botón'));
    expect(
      said({'kind': 'supplier', 'source': 'mail'}),
      ('Proveedor', 'Avisó por correo'),
    );
    expect(
      said({'kind': 'supplier', 'source': 'portal'}),
      ('Proveedor', 'Según su portal'),
    );
    expect(said(null), ('Sin firma', null));

    // La cuenta de alguien que no estaba: no se dice quién fue.
    expect(
      said(personActor('Vera Ejemplo', there: ['Beto'])),
      ('Cuenta de Vera', 'En el taller estaba Beto'),
    );
    expect(
      said(personActor('Vera Ejemplo', there: ['Beto', 'Rosa'])),
      ('Cuenta de Vera', 'En el taller estaban Beto y Rosa'),
    );
    expect(
      said(personActor('Vera Ejemplo', there: [])),
      ('Cuenta de Vera', 'No estaba en el taller'),
    );

    // Sí estaba, y no sola: firma ella, y se dice.
    final together = ChangeActor.fromMap(
      personActor('Vera Ejemplo', also: ['Beto']),
    );
    expect(changeActorName(together), 'Vera');
    expect(changeAlsoThere(together), 'También estaba Beto');
    expect(changeAlsoThere(null), isNull);

    // Lo que se movió solo dice con qué.
    expect(
      said(
        {'kind': 'system', 'source': 'rule', 'cause': customerButton},
        aspect: 'status',
        what: 'approve',
      ),
      ('Automático', 'Al aprobar el cliente'),
    );
    expect(
      said(
        {'kind': 'system', 'source': 'rule', 'cause': personActor('Vera E')},
        aspect: 'status',
      ),
      ('Automático', 'Con lo que hizo Vera'),
    );
    expect(
      said(personActor('Vera E'), aspect: 'approval', note: 'in_person'),
      ('Vera', 'En persona'),
    );
  });

  test('de qué a qué', () {
    ({String? before, String? after}) sides(Map<String, dynamic> map) =>
        changeSides(change(map), now: now);

    expect(
      sides(changeMap('deadline', now,
          before: '2026-12-28T20:00:00+00:00',
          after: '2026-12-30T20:00:00+00:00')),
      (before: 'lun 28 dic', after: 'mié 30 dic'),
    );
    expect(
      sides(changeMap('deadline', now,
          before: '2026-12-30T15:00:00+00:00',
          after: '2026-12-30T20:00:00+00:00')),
      (before: 'mié 30 dic 12:00', after: 'mié 30 dic 17:00'),
      reason: 'el mismo día a otra hora muestra la hora',
    );
    expect(
      sides(changeMap('deadline', now, before: '2026-12-30T15:00:00+00:00')),
      (before: 'mié 30 dic', after: 'Sin plazo'),
    );
    expect(
      sides(changeMap('priority', now, before: 'ALTA', after: 'NORMAL')),
      (before: 'Alta', after: 'Normal'),
    );
    expect(
      sides(changeMap('payment', now, amount: 40000, label: 'Efectivo')),
      (before: null, after: r'Efectivo · $40.000'),
    );
    expect(
      changeSides(
        change(changeMap('value', now, before: 'act', after: 'shadow')),
        now: now,
        label: (aspect, value) =>
            {'act': 'Lo hace', 'shadow': 'Propone'}[value],
      ),
      (before: 'Lo hace', after: 'Propone'),
      reason: 'un ajuste lo dice su pantalla',
    );
  });

  test('una fila de la historia', () {
    String line(Map<String, dynamic> map) {
      final said = changeLine(change(map), now: now);
      return [said.title, if (said.detail != null) said.detail].join(' | ');
    }

    expect(
      line(changeMap('deadline', now,
          before: '2026-12-28T20:00:00+00:00',
          after: '2026-12-30T20:00:00+00:00',
          actor: claudeReadTheChat)),
      'Plazo de entrega: lun 28 dic → mié 30 dic | Leyó el chat',
    );
    expect(
      line(changeMap('approval', now,
          what: 'quote',
          amount: 60000,
          actor: customerButton,
          then: [
            {'aspect': 'status', 'what': 'approve', 'after': 'En curso'},
          ])),
      r'Presupuesto aprobado · $60.000 | Con el botón · pasó a En curso',
    );
    expect(
      line(changeMap('line', now,
          what: 'added',
          label: 'Cadena Beta · Piñón Alfa',
          count: 2,
          actor: personActor('Vera E'))),
      '2 ítems agregados · Cadena Beta · Piñón Alfa',
    );
    expect(
      line(changeMap('line', now,
          what: 'price',
          label: 'Cadena Beta',
          before: '10000',
          after: '12000',
          actor: personActor('Vera E'))),
      r'Cadena Beta: $10.000 → $12.000',
    );
    expect(
      line(changeMap('diagnosis', now,
          before: 'Nada',
          after: 'Un texto largo del diagnóstico',
          actor: personActor('Vera E', there: ['Beto']))),
      'Diagnóstico: Un texto largo del diagnóstico | '
      'Cuenta de Vera · en el taller estaba Beto',
    );
    // Se corta en una palabra; vacío, se dice.
    expect(
      line(changeMap('work', now,
          after: '${'Cambio de cadena y ajuste ' * 5}final')),
      'Trabajos a realizar: Cambio de cadena y ajuste Cambio de cadena y '
      'ajuste Cambio de cadena y ajuste Cambio de…',
    );
    // Los que entraron juntos: los primeros en una línea, y cuántos faltan.
    expect(
      line(changeMap('line', now,
          what: 'added',
          label: 'CADENA 6 VEL\nBETA C/U · Mantención de freno · '
              'Un nombre largo que ya no cabe en la fila · Cuarto',
          count: 4)),
      '4 ítems agregados · CADENA 6 VEL BETA C/U · Mantención de freno y 2 más',
    );
    // La base corta en 240 letras: el que viene a medias no se nombra.
    final cut = 'Mantención de cambio y freno · ' * 8;
    expect(
      changeSides(
        change(changeMap('line', now,
            what: 'added', label: cut.substring(0, 240), count: 12)),
        now: now,
      ).after,
      '${List.filled(7, 'Mantención de cambio y freno').join(' · ')} y 5 más',
    );
    expect(line(changeMap('notes', now, before: 'Avisar antes')),
        'Notas: Sin notas');
    expect(line(changeMap('created', now)), 'Recibida');
    expect(
      line(changeMap('notice', now, what: 'ready', actor: {
        'kind': 'system',
        'source': 'rule',
      })),
      'Aviso de lista para retiro',
    );
  });

  // Cada código que la base permite (sus `check`) tiene sus palabras. Si se
  // agrega uno, `one_story_per_thing.sql` lo avisa y se escribe aquí.
  test('los códigos de la base, dichos', () {
    String said(String aspect, {String? what, String? note, Object? actor}) {
      final parsed = change(changeMap(aspect, now,
          what: what,
          note: note,
          actor: actor as Map<String, dynamic>? ??
              {'kind': 'system', 'source': 'rule'}));
      return [changeField(parsed), changeHow(parsed) ?? '—'].join(' | ');
    }

    expect(
      {
        for (final kind in [
          'received', 'reception_copy', 'quote_ready', 'quote_reminder', //
          'change_approval', 'change_notice', 'part_ordered', 'part_late',
          'ready', 'pickup_reminder', 'storage_notice', 'delivered',
          'released', 'maintenance_reminder',
        ])
          said('notice', what: kind),
      },
      hasLength(14),
      reason: 'cada aviso con su nombre',
    );
    expect(said('notice', what: 'uno_nuevo'), 'Aviso al cliente | —');
    expect(said('notice', what: 'ready', note: 'whatsapp'),
        'Aviso de lista para retiro | Por WhatsApp');
    expect(said('notice', what: 'delivered', note: 'whatsapp,email'),
        'Comprobante de entrega | Por WhatsApp y correo');

    String reception(String method) => said('reception',
        what: method, actor: {'kind': 'customer', 'source': method});
    expect(reception('whatsapp_button'), 'Recepción aceptada | Con el botón');
    expect(reception('quote_button'), 'Recepción aceptada | Con el botón');
    expect(reception('signature'), 'Recepción aceptada | Firmó en el taller');
    expect(reception('signature_link'),
        'Recepción aceptada | Firmó con su enlace');

    for (final channel in [
      'whatsapp_button', 'whatsapp_text', 'in_person', 'phone', //
      'workshop', 'customer_link', 'erp',
    ]) {
      expect(
        said('approval', note: channel, actor: personActor('Vera E')),
        isNot(endsWith('—')),
        reason: channel,
      );
    }

    expect(
      [
        for (final (aspect, kind) in [
          ('ordered', 'ordered'),
          ('invoiced', 'invoiced'),
          ('shipment', 'ready'),
          ('shipment', 'shipped'),
          ('shipment', 'out_for_delivery'),
          ('shipment', 'delivered'),
          ('received', 'registered'),
          ('received', 'received'),
        ])
          changeField(change(changeMap(aspect, now, what: kind))),
      ],
      [
        'Pedido', 'Factura del proveedor', 'Listo para despacho', //
        'Despachado', 'En reparto', 'Entregado por el transporte',
        'Compra registrada', 'Ingresada',
      ],
    );
  });

  test('lo que cada fila repetiría se puede callar, y sólo eso', () {
    final doubt = change(changeMap('quote', now,
        what: 'sent',
        amount: 60000,
        actor: personActor('Vera E', there: ['Beto']),
        then: [
          {'aspect': 'status', 'after': 'En curso'},
        ]));
    expect(changeOrigin(doubt), 'Cuenta de Vera · en el taller estaba Beto');
    expect(
      changeLine(doubt, now: now).detail,
      'Cuenta de Vera · en el taller estaba Beto · pasó a En curso',
    );
    expect(
        changeLine(doubt, now: now, origin: false).detail, 'pasó a En curso');

    // Con qué lo hizo el cliente es la prueba: no se calla.
    final button = change(changeMap('approval', now, actor: customerButton));
    expect(changeOrigin(button), isNull);
    expect(changeLine(button, now: now, origin: false).detail, 'Con el botón');
  });

  test('en una lista, una palabra', () {
    String short(String aspect, [String? what]) =>
        changeShort(change(changeMap(aspect, now, what: what)));
    expect(short('deadline'), 'Plazo');
    expect(short('line', 'added'), 'Ítems');
    expect(short('approval', 'quote'), 'Aprobado');
    expect(short('quote', 'sent'), 'Enviado');
    expect(short('created'), 'Recibida');
  });

  test('lo que la base no manda bien no rompe la pantalla', () {
    expect(RecordChange.fromMap({'aspect': 'x'}), isNull);
    expect(RecordChange.fromMap('nada'), isNull);
    expect(RecordHistory.fromMap(null).changes, isEmpty);
    expect(RecordMarks.fromMap([1, 2]).isEmpty, isTrue);
    expect(ChangeActor.fromMap({'kind': 'marciano'}), isNull);
    expect(changeField(change(changeMap('algo_nuevo', now))), 'Cambio');
  });

  test('un gasto: qué se corrigió, con las palabras de su ficha', () {
    String line(Map<String, dynamic> map) =>
        changeLine(change(map), now: now, kind: ChangeKind.expense).title;
    final who = personActor('Vera Ejemplo');
    expect(line(changeMap('created', now, actor: who)), 'Anotado');
    expect(line(changeMap('created', now, what: 'bank', actor: who)),
        'Anotado desde el banco');
    expect(line(changeMap('status', now, what: 'void', actor: who)), 'Anulado');
    expect(
      line(changeMap('description', now,
          before: 'Pago Electricidad Valle',
          after: 'Luz de noviembre',
          actor: who)),
      'Qué fue: Pago Electricidad Valle → Luz de noviembre',
    );
    expect(
      line(changeMap('category', now,
          before: 'Gastos Varios', after: 'Luz', actor: who)),
      'Categoría: Gastos Varios → Luz',
    );
    expect(line(changeMap('supplier', now, after: 'Almacén Capri', actor: who)),
        'Proveedor: Almacén Capri');
    expect(
        line(changeMap('supplier', now, before: 'Almacén Capri', actor: who)),
        'Proveedor: Almacén Capri → Sin proveedor');
    expect(
      line(changeMap('document', now,
          before: 'other', after: 'invoice', actor: who)),
      'Documento: Otro → Factura',
    );
    expect(line(changeMap('document_number', now, after: '1400', actor: who)),
        'N° de documento: 1400');
    expect(
      line(changeMap('method', now,
          before: 'Efectivo', after: 'Transferencia', actor: who)),
      'Medio de pago: Efectivo → Transferencia',
    );
    expect(
      line(changeMap('total', now, before: '8000', after: '8500', actor: who)),
      r'Total: $8.000 → $8.500',
    );
  });

  test('la salida que alguien puso después dice de qué día era', () {
    // La del lunes 28 a las 18:30, puesta el martes.
    final put = change(changeMap('check_out', now,
        after: '2026-12-28T21:30:00+00:00',
        actor: personActor('Vera Ejemplo')));
    expect(changeField(put, kind: ChangeKind.attendance), 'Salida');
    expect(changeShort(put, kind: ChangeKind.attendance), 'Puesta después');
    expect(changeLine(put, now: now, kind: ChangeKind.attendance).title,
        'Salida: lun 28 dic 18:30');
    // Y la que otro corrigió encima.
    final again = change(changeMap('check_out', now,
        before: '2026-12-28T21:30:00+00:00',
        after: '2026-12-28T22:05:00+00:00',
        actor: personActor('Vera Ejemplo')));
    expect(changeLine(again, now: now, kind: ChangeKind.attendance).title,
        'Salida: lun 28 dic 18:30 → lun 28 dic 19:05');
  });

  test('un producto: su precio y si se ve en la tienda', () {
    String title(Map<String, dynamic> map) =>
        changeLine(change(map), now: now, kind: ChangeKind.product).title;
    expect(title(changeMap('price', now, before: '4990', after: '8000')),
        r'Precio: $4.990 → $8.000');
    expect(title(changeMap('website_price', now, after: '12990')),
        r'Precio web: $12.990');
    expect(title(changeMap('on_website', now, before: 'false', after: 'true')),
        'En la tienda: Oculto → Visible');
    expect(title(changeMap('name', now, before: 'Camara', after: 'Cámara 29')),
        'Nombre: Camara → Cámara 29');
  });

  test('la fecha de un gasto es un día, también si se anotó de noche', () {
    String day(String raw) => changeValue(
        change(changeMap('date', now, before: raw, actor: null)), raw,
        now: now)!;
    expect(day('2026-12-21 00:00:00+00'), '21 dic', reason: 'un día a secas');
    expect(day('2026-12-24 01:30:00+00'), '23 dic',
        reason: 'a las 22:30 del taller era el 23');
    expect(day('2025-12-21 12:00:00+00'), '21 dic 25');
  });
}
