import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:vinabike_erp/modules/sales/transfers/incoming_transfer.dart';
import 'package:vinabike_erp/modules/sales/transfers/incoming_transfer_page.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/utils/chilean_utils.dart';

import '../support/frame_capture.dart';

String _clp(double amount) => ChileanUtils.formatCurrency(amount);

const _phone = Size(412, 915);
const _computer = Size(1280, 800);

Map<String, dynamic> _sale(
  String id,
  String who,
  int owes, {
  String? job,
  bool draft = false,
}) =>
    {
      'id': id,
      'number': 'FV-$id',
      'label': job ?? 'FV-$id',
      'customer': who,
      'owed': owes,
      'draft': draft,
      'created_at': '2026-12-28T15:00:00Z',
    };

/// Con [sure] se propone; sin ella hay que revisarla, y [words] dice por qué.
Map<String, dynamic> _notice({
  Map<String, dynamic>? sure,
  Map<String, dynamic>? near,
  String? words,
  Map<String, dynamic>? order,
  List<Map<String, dynamic>> others = const [],
}) =>
    {
      'id': 'aviso',
      'show': sure == null ? 'review' : 'confirm',
      'amount': 45000,
      'payer': 'ANA PRUEBA NORTE',
      'bank': 'Banco del Sur',
      'at': '2026-12-30T18:04:00Z',
      'words': words ?? (sure == null ? null : 'Calza con ${sure['label']}'),
      'sale': sure ?? near,
      'order': order,
      'others': others,
    };

/// La base: anota en la venta que se le diga, una vez.
class _Desk extends IncomingTransferService {
  _Desk(this.now);

  Map<String, dynamic>? now;

  /// Qué se contestó, y de qué venta.
  final asked = <(String, String, String?)>[];
  bool offline = false;

  /// Anotó, y se cortó antes de leer en qué quedó.
  bool offlineAfter = false;

  /// La venta cambió entre que se miró y que se confirmó.
  Map<String, dynamic>? changesTo;

  /// Lo que se demora en llegar la segunda.
  Completer<Map<String, dynamic>>? next;

  void _reach() {
    if (offline) throw Exception('SocketException: Failed host lookup: x.co');
  }

  @override
  Future<IncomingTransfer?> read(String id) async {
    _reach();
    if (id != 'aviso') return IncomingTransfer.fromJson(await next!.future);
    return now == null ? null : IncomingTransfer.fromJson(now!);
  }

  @override
  Future<TransferAnswer> note(
    String id,
    TransferSale sale, {
    required bool isSure,
  }) async {
    asked.add((id, isSure ? 'confirm' : 'other_sale', sale.id));
    _reach();
    if (changesTo case final changed?) {
      now = changed;
      return (done: false, words: 'Cambió el saldo: hay que revisarla');
    }
    now = {
      ...now!,
      'show': 'done',
      'words': 'Anotado · ${sale.name} · Ana',
      'sale': _sale(sale.id, sale.customer, 0, job: sale.name),
      'others': const <Object>[],
    };
    offline = offlineAfter;
    return (done: true, words: 'Anotado · ${sale.name}');
  }

  @override
  Future<TransferAnswer> notASale(String id) async {
    asked.add((id, 'not_a_sale', null));
    _reach();
    now = {
      ...now!,
      'show': 'gone',
      'sale': null,
      'words': 'No es de una venta · Ana',
    };
    return (done: true, words: 'No es de una venta');
  }
}

Future<void> _open(
  WidgetTester tester,
  _Desk desk, {
  Size size = _phone,
  Brightness brightness = Brightness.light,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final router =
      GoRouter(initialLocation: '/sales/transferencias/aviso', routes: [
    GoRoute(
      path: '/sales/transferencias/:id',
      builder: (_, state) => IncomingTransferPage(
        id: state.pathParameters['id']!,
        service: desk,
        includeWorkspaceShell: false,
      ),
    ),
    GoRoute(
      path: '/sales/invoices/:id',
      builder: (_, state) => Text('La venta ${state.pathParameters['id']}'),
    ),
    GoRoute(
      path: '/website/orders',
      builder: (_, state) =>
          Text('El pedido ${state.uri.queryParameters['order']}'),
    ),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.resolve(
        preset: AppearancePresets.all.first, brightness: brightness),
    routerConfig: router,
  ));
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es_CL');
    await prepareFrameCapture();
  });

  final proposed = _sale('9001', 'Ana Prueba Norte', 45000, job: 'PG-9001');
  final others = [
    _sale('9002', 'Ana Prueba Norte', 80000, job: 'PG-9002'),
    _sale('9003', 'Luz Prueba Sur', 45000),
    _sale('9004', 'Ana Prueba Norte', 12000),
  ];

  for (final (name, size, brightness) in const [
    ('celular', _phone, Brightness.light),
    ('celular-oscuro', _phone, Brightness.dark),
    ('computador', _computer, Brightness.light),
  ]) {
    testWidgets('la propuesta viene elegida, en un $name', (tester) async {
      final desk = _Desk(_notice(sure: proposed, others: others));
      await _open(tester, desk, size: size, brightness: brightness);
      expect(find.text(_clp(45000)), findsNWidgets(3));
      expect(find.text('Confirmar en PG-9001'), findsOneWidget);
      expect(find.text('Calza con PG-9001'), findsNothing,
          reason: 'ya se ve elegida');
      await captureFrame('transferencia-$name');
      expect(desk.asked, isEmpty);
    });
  }

  testWidgets('confirmar la anota, y desde ahí se abre la venta',
      (tester) async {
    final desk = _Desk(_notice(sure: proposed));
    await _open(tester, desk);
    await tester.tap(find.text('Confirmar en PG-9001'));
    await tester.pumpAndSettle();
    expect(desk.asked, [('aviso', 'confirm', '9001')]);
    expect(find.text('Anotado · PG-9001 · Ana'), findsOneWidget);
    await captureFrame('transferencia-anotada');
    await tester.tap(find.text('Ver la venta'));
    await tester.pumpAndSettle();
    expect(find.text('La venta 9001'), findsOneWidget);
  });

  testWidgets('se puede anotar en otra, y no en una que debe menos',
      (tester) async {
    final desk = _Desk(_notice(sure: proposed, others: others));
    await _open(tester, desk);
    expect(find.text('quedaría ${_clp(35000)}'), findsOneWidget);

    await tester.tap(find.text('debe menos'));
    await tester.pumpAndSettle();
    expect(find.text('Confirmar en PG-9001'), findsOneWidget);

    await tester.tap(find.text('quedaría ${_clp(35000)}'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar en PG-9002'));
    await tester.pumpAndSettle();
    expect(desk.asked, [('aviso', 'other_sale', '9002')]);
  });

  testWidgets('sin propuesta dice por qué, y hay que elegir', (tester) async {
    final desk = _Desk(_notice(
      words: 'PG-9002 debe ${_clp(80000)}',
      near: others.first,
      others: [
        others[1],
        _sale('9006', 'Ana Prueba Norte', 45000, draft: true)
      ],
    ));
    await _open(tester, desk);
    expect(find.text('PG-9002 debe ${_clp(80000)}'), findsOneWidget);
    expect(find.textContaining('en borrador'), findsOneWidget);
    await tester.tap(find.text('Falta elegir la venta'));
    await tester.pumpAndSettle();
    expect(desk.asked, isEmpty);
    await captureFrame('transferencia-por-elegir');

    await tester.tap(find.text('quedaría ${_clp(35000)}'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar en PG-9002'));
    await tester.pumpAndSettle();
    expect(desk.asked, [('aviso', 'other_sale', '9002')],
        reason: 'la que casi calza no es la propuesta');
  });

  testWidgets('la de un pedido web se confirma en el pedido', (tester) async {
    final desk = _Desk(_notice(
      words: 'Pedido WEB-26-90001',
      order: {'id': 'pedido', 'number': 'WEB-26-90001'},
    ));
    await _open(tester, desk);
    expect(find.text('Pedido WEB-26-90001'), findsOneWidget);
    await captureFrame('transferencia-pedido-web');
    await tester.tap(find.text('Ver el pedido'));
    await tester.pumpAndSettle();
    expect(find.text('El pedido pedido'), findsOneWidget);
    expect(desk.asked, isEmpty);
  });

  testWidgets('la que no es de una venta queda dicha, y se puede cambiar',
      (tester) async {
    final desk = _Desk(_notice(others: [others[1]]));
    await _open(tester, desk);
    expect(find.text('Ninguna venta por cobrar calza'), findsOneWidget);
    await tester.tap(find.text('No es de una venta'));
    await tester.pumpAndSettle();
    expect(desk.asked, [('aviso', 'not_a_sale', null)]);
    expect(find.text('No es de una venta · Ana'), findsOneWidget);
    expect(find.text('Falta elegir la venta'), findsNothing);

    await tester.tap(find.text('Elegir una venta'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Luz Prueba Sur'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar en FV-9003'));
    await tester.pumpAndSettle();
    expect(desk.asked.last, ('aviso', 'other_sale', '9003'));
  });

  testWidgets('si la venta cambió se dice, con lo de ahora a la vista',
      (tester) async {
    final desk = _Desk(_notice(sure: proposed))
      ..changesTo = _notice(others: [_sale('9001', 'Ana Prueba Norte', 60000)]);
    await _open(tester, desk);
    await tester.tap(find.text('Confirmar en PG-9001'));
    await tester.pumpAndSettle();
    expect(find.text('Cambió el saldo: hay que revisarla'), findsOneWidget);
    expect(find.text('Falta elegir la venta'), findsOneWidget);
  });

  testWidgets('con otro aviso no queda elegida la venta del anterior',
      (tester) async {
    final desk = _Desk(_notice(sure: proposed))..next = Completer();
    await _open(tester, desk);
    expect(find.text('Confirmar en PG-9001'), findsOneWidget);

    tester
        .element(find.byType(IncomingTransferPage))
        .go('/sales/transferencias/otro');
    await tester.pump();
    await tester.pump();
    expect(find.text('Confirmar en PG-9001'), findsNothing,
        reason: 'la de antes no se anota en la nueva');

    desk.next!.complete({
      ..._notice(sure: _sale('9005', 'Luz Prueba Sur', 45000, job: 'PG-9005')),
      'id': 'otro',
    });
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar en PG-9005'));
    await tester.pump();
    expect(desk.asked, [('otro', 'confirm', '9005')]);
  });

  testWidgets('sin conexión no se anota, y se puede repetir', (tester) async {
    final desk = _Desk(_notice(sure: proposed))..offline = true;
    await _open(tester, desk);
    expect(find.text('No se pudo leer: sin conexión con el servidor'),
        findsOneWidget);
    desk.offline = false;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    desk.offline = true;
    await tester.tap(find.text('Confirmar en PG-9001'));
    await tester.pumpAndSettle();
    expect(find.text('No se pudo anotar: sin conexión con el servidor'),
        findsOneWidget);
    desk
      ..offline = false
      ..offlineAfter = true;
    await tester.tap(find.text('Confirmar en PG-9001'));
    await tester.pumpAndSettle();
    expect(find.text('Anotado · PG-9001'), findsOneWidget,
        reason: 'quedó anotado aunque no se alcanzó a leer');
    expect(find.text('Confirmar en PG-9001'), findsNothing);
  });
}
