// «Condiciones y firma» (lienzo «Documentos para el cliente»,
// `FirmaEnElMeson`, 2026-12-23): los plazos, cómo llegó la bici, la firma con el
// dedo o el envío por WhatsApp, y con qué se aceptó. Datos inventados.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:vinabike_erp/modules/bikeshop/pages/job_reception_page.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_reception_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/quick_review_service.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/hand_signature_pad.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_public_core/public_store/documents/job_reception_pdf.dart';

import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// Contesta como `job_reception_v1` y las suyas (20261224020000).
class _FakeReception implements JobReceptionStore {
  _FakeReception({this.applies = true, this.bikes = 1});

  final bool applies;
  final int bikes;
  bool accepted = false;
  Map<String, Object?>? said;
  Map<String, Object?>? notice;
  Map<String, Object?> sending = {'sent': true};
  var version = 1;
  final marks = <String>[], stays = <String>[];
  final calls = <String>[];
  Object? failure;
  VoidCallback? changed;
  HandSignature? signature;

  JobReception _state([Map<String, Object?> more = const {}]) =>
      JobReception.fromMap('trabajo', {
        'applies': applies,
        'accepted': accepted,
        'terms': {
          'free_days': 15,
          'daily_amount': 1000,
          'cap_amount': 30000,
          'service_warranty_days': 45,
          'parts_warranty_months': 6,
        },
        if (notice != null) 'notice': notice,
        if (applies)
          'document': {
            'id': 'version-$version',
            'content_hash': 'huella-$version',
            'job_number': 'PG-00781',
            'received_at': '2026-12-23T18:40:00Z',
            'customer': {'name': 'Camila Rojas', 'phone': '56955550101'},
            'item': bikes == 1 ? 'Trek 3700' : '2 bicicletas',
            'bikes': [
              for (var i = 0; i < bikes; i++)
                {
                  'name': i == 0 ? 'Trek 3700' : 'Oxford Merak',
                  if (i == 0 && marks.isNotEmpty) 'state': [...marks],
                  if (i == 0 && stays.isNotEmpty) 'stays': [...stays],
                },
            ],
            'steps': [
              {
                'kind': 'free',
                'title': '15 días sin costo',
                'body': 'Desde el aviso de que está lista.'
              },
            ],
            'conditions': const [],
            'storefront': {'displayName': 'Taller de prueba'},
            if (said != null) 'acceptances': [said],
          },
        ...more,
      });

  Future<JobReception> _answer(String call,
      [Map<String, Object?> more = const {}]) async {
    calls.add(call);
    if (failure case final error?) {
      failure = null;
      throw error;
    }
    return _state(more);
  }

  @override
  Future<JobReception> open(String jobId) => _answer('open');

  @override
  Future<JobReception> read(String jobId) => _answer('read');

  @override
  Future<List<BikeArrival>> arrivals(String jobId) async => [
        for (var i = 0; i < bikes; i++)
          BikeArrival(
              bikeId: 'bici-$i', name: i == 0 ? 'Trek 3700' : 'Oxford Merak'),
      ];

  @override
  Future<JobReception> note(String jobId, BikeArrival arrival) {
    marks
      ..clear()
      ..addAll(arrival.marks);
    stays
      ..clear()
      ..addAll(arrival.stays);
    version++;
    return _answer('note ${arrival.bikeId}');
  }

  @override
  Future<JobReception> sign(JobReception reception, HandSignature drawn) {
    if (failure == null) {
      signature = drawn;
      accepted = true;
      said = {
        'method': 'signature',
        'accepted_at': '2026-12-23T18:44:00Z',
        'code': '7F3A-91C2',
        'signature': drawn.toJson(),
      };
      notice = {'state': 'pending'};
    }
    return _answer('sign ${reception.paper?.id} ${reception.contentHash}');
  }

  @override
  Future<JobReception> send(String jobId) {
    if (sending['sent'] == true) {
      notice = {'state': 'sent', 'sent_at': '2026-12-23T18:45:00Z'};
    }
    return _answer('send', sending);
  }

  @override
  Future<Uint8List> draw(JobReceptionPdfInput paper) =>
      throw UnimplementedError();

  @override
  Future<Future<void> Function()> listen(
      String jobId, VoidCallback changed) async {
    this.changed = changed;
    return () async => this.changed = null;
  }
}

void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
  });

  Future<void> open(WidgetTester tester, _FakeReception store,
      {Size size = const Size(390, 844),
      Brightness brightness = Brightness.light,
      double textScale = 1,
      List<QuickReviewTask> toReview = const []}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp.router(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.resolve(
          preset: AppearancePresets.vinabike, brightness: brightness),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      routerConfig: GoRouter(initialLocation: '/taller/pegas', routes: [
        GoRoute(
            path: '/taller/pegas',
            builder: (context, _) => Scaffold(
                body: TextButton(
                    onPressed: () => context.push(jobReceptionRoute('trabajo')),
                    child: const Text('la app')))),
        GoRoute(
            path: '/taller/pegas/firma/:id',
            builder: (_, state) => JobReceptionPage(
                  jobId: state.pathParameters['id']!,
                  store: store,
                  includeWorkspaceShell: false,
                  pendingReviews: (_) async => toReview,
                  preview: (paper) =>
                      Center(child: Text('papel ${paper.fileName}')),
                )),
        GoRoute(
            path: '/taller/pegas/revision/:id',
            builder: (_, state) =>
                Scaffold(body: Text('revisión ${state.pathParameters['id']}'))),
      ]),
    ));
    await tester.tap(find.text('la app'));
    await tester.pumpAndSettle();
  }

  final pad = find.byKey(const ValueKey('hand-signature-pad'));
  final sign = find.byKey(const ValueKey('reception-sign'));
  bool enabled(WidgetTester tester, Finder button) =>
      tester.widget<FilledButton>(button).onPressed != null;

  /// Una firma de dos trazos, con el dedo.
  Future<void> draw(WidgetTester tester) async {
    final box = tester.getRect(pad);
    for (final (from, step) in [
      (const Offset(40, 120), const Offset(12, -8)),
      (const Offset(150, 60), const Offset(10, 9)),
    ]) {
      final finger = await tester.startGesture(box.topLeft + from);
      for (var i = 0; i < 8; i++) {
        await finger.moveBy(i.isEven ? step : Offset(step.dx, -step.dy * 1.4));
      }
      await finger.up();
    }
    await tester.pump();
  }

  testWidgets('los plazos en una línea cada uno, y se firma lo que se mostró',
      (tester) async {
    final store = _FakeReception();
    await open(tester, store, toReview: [
      QuickReviewTask(
          jobId: 'trabajo',
          jobBikeId: 'bici-del-trabajo',
          bikeName: 'Trek 3700',
          missing: 3,
          total: 3,
          arrivedAt: DateTime.utc(2026, 12, 23)),
    ]);
    for (final text in [
      'Retiro sin costo',
      '15 días',
      'Bodegaje',
      '\$1.000 por día, tope \$30.000',
      'Un año sin retiro',
      'Abandonada (Ley 19.496)',
      'Ver el documento',
      'Camila Rojas',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(enabled(tester, sign), isFalse, reason: 'sin firma no se firma');
    await captureFrame('firma-parte');

    // Un toque suelto no es una firma.
    await tester.tapAt(tester.getCenter(pad));
    await tester.pump();
    expect(enabled(tester, sign), isFalse);
    await tester.tap(find.byKey(const ValueKey('hand-signature-clear')));
    await draw(tester);
    expect(enabled(tester, sign), isTrue);
    await tester.pumpAndSettle();
    await captureFrame('firma-lista');

    await tester.tap(sign);
    await tester.pumpAndSettle();
    expect(store.calls.last, 'sign version-1 huella-1');
    expect(store.signature!.strokes, hasLength(2));
    expect(store.signature!.width, 358);
    expect(find.text('Firmado en el taller'), findsOneWidget);
    expect(find.text('23 dic 2026, 15:44 · 7F3A-91C2'), findsOneWidget);
    expect(find.text('Copia por WhatsApp'), findsOneWidget);
    expect(find.text('Por salir'), findsOneWidget);
    expect(pad, findsNothing);
    await captureFrame('firma-aceptada');

    await tester.tap(find.byKey(const ValueKey('reception-review')));
    await tester.pumpAndSettle();
    expect(find.text('revisión bici-del-trabajo'), findsOneWidget);
  });

  testWidgets('firmar no mueve la página, y «Borrar» parte de nuevo',
      (tester) async {
    await open(tester, _FakeReception(), size: const Size(390, 640));
    await tester.ensureVisible(pad);
    await tester.pumpAndSettle();
    final before = tester.getTopLeft(pad);
    await tester.drag(pad, const Offset(20, -120));
    await tester.pump();
    expect(tester.getTopLeft(pad), before);
    await draw(tester);
    expect(enabled(tester, sign), isTrue);
    await tester.tap(find.byKey(const ValueKey('hand-signature-clear')));
    await tester.pump();
    expect(enabled(tester, sign), isFalse);
  });

  testWidgets('sin conexión la firma sigue ahí para mandarla otra vez',
      (tester) async {
    final store = _FakeReception();
    await open(tester, store);
    await draw(tester);
    store.failure = TimeoutException('sin red');
    await tester.tap(sign);
    await tester.pumpAndSettle();
    expect(find.text('No se pudo guardar. Revisa la conexión'), findsOneWidget);
    expect(enabled(tester, sign), isTrue);
    store.failure = const PostgrestException(
        message: 'job_reception_changed', code: '55000');
    await tester.tap(sign);
    await tester.pumpAndSettle();
    expect(find.text('El documento cambió. Revisar y firmar de nuevo'),
        findsOneWidget);
    await tester.tap(sign);
    await tester.pumpAndSettle();
    expect(find.text('Firmado en el taller'), findsOneWidget);
  });

  testWidgets('se anota cómo llegó y qué queda con ella', (tester) async {
    final store = _FakeReception();
    await open(tester, store);
    expect(find.text('Anotar'), findsNWidgets(2));
    await tester.tap(find.byKey(const ValueKey('reception-state')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rayones'));
    await tester.tap(find.text('Luces'));
    await tester.enterText(find.byKey(const ValueKey('arrival-mark-other')),
        'pedal izquierdo suelto');
    await tester.pumpAndSettle();
    await captureFrame('firma-como-llego');
    await tester.ensureVisible(find.byKey(const ValueKey('arrival-save')));
    await tester.tap(find.byKey(const ValueKey('arrival-save')));
    await tester.pumpAndSettle();
    expect(store.calls.last, 'note bici-0');
    expect(store.marks, ['Rayones', 'Pedal izquierdo suelto']);
    expect(store.stays, ['Luces']);
    expect(find.text('Rayones, Pedal izquierdo suelto'), findsOneWidget);
    await captureFrame('firma-anotada');
    // Lo que se firma es la versión nueva.
    await draw(tester);
    await tester.tap(sign);
    await tester.pumpAndSettle();
    expect(store.calls.last, 'sign version-2 huella-2');
  });

  testWidgets('por WhatsApp: sale, se dice, y el sí llega solo a la pantalla',
      (tester) async {
    final store = _FakeReception();
    await open(tester, store);
    await tester.tap(find.byKey(const ValueKey('reception-send')));
    await tester.pumpAndSettle();
    expect(find.text('Enviada por WhatsApp'), findsOneWidget);
    expect(find.text('Enviado 15:45'), findsOneWidget);
    expect(find.byKey(const ValueKey('reception-send')), findsNothing);
    expect(find.byKey(const ValueKey('reception-done')), findsOneWidget);
    await captureFrame('firma-enviada');

    store
      ..accepted = true
      ..said = {
        'method': 'whatsapp_button',
        'accepted_at': '2026-12-23T18:50:00Z',
        'phone': '56955550101',
        'button_text': 'Acepto las condiciones',
        'code': '7F3A-91C2',
      };
    store.changed!();
    await tester.pumpAndSettle();
    expect(find.text('Aceptado por WhatsApp'), findsOneWidget);
    expect(find.text('Enviada por WhatsApp'), findsNothing);
    expect(
        find.text('23 dic 2026, 15:50 · +56 9 5555 0101 · '
            '«Acepto las condiciones» · 7F3A-91C2'),
        findsOneWidget);
    await captureFrame('firma-por-whatsapp');
  });

  testWidgets('sin celular lo dice y la firma sigue siendo posible',
      (tester) async {
    final store = _FakeReception()
      ..sending = {'sent': false, 'reason': 'no_mobile'};
    await open(tester, store);
    await tester.tap(find.byKey(const ValueKey('reception-send')));
    await tester.pumpAndSettle();
    expect(find.text('Sin celular'), findsOneWidget);
    await draw(tester);
    expect(enabled(tester, sign), isTrue);
  });

  testWidgets('la que ya estaba en el taller no lleva condiciones',
      (tester) async {
    await open(tester, _FakeReception(applies: false));
    expect(find.text('Este ingreso no lleva condiciones'), findsOneWidget);
    await tester.tap(find.text('Volver'));
    await tester.pumpAndSettle();
    expect(find.text('la app'), findsOneWidget);
  });

  testWidgets(
      'el documento se abre encima en el teléfono y va al lado en el mesón',
      (tester) async {
    await open(tester, _FakeReception());
    expect(find.textContaining('papel'), findsNothing);
    await tester.ensureVisible(find.byKey(const ValueKey('reception-paper')));
    await tester.tap(find.byKey(const ValueKey('reception-paper')));
    await tester.pumpAndSettle();
    expect(find.text('papel Recepción PG-00781.pdf'), findsOneWidget);

    await open(tester, _FakeReception(bikes: 2), size: const Size(1360, 820));
    expect(find.text('papel Recepción PG-00781.pdf'), findsOneWidget);
    expect(find.byKey(const ValueKey('reception-paper')), findsNothing);
    expect(find.text('Oxford Merak'), findsOneWidget,
        reason: 'con varias bicis, una línea cada una');
    expect(tester.getSize(find.byType(HandSignaturePad)).width, 420);
    await captureFrame('firma-meson');
    expect(tester.takeException(), isNull);
  });

  for (final brightness in Brightness.values) {
    testWidgets('con letra grande no se corta (${brightness.name})',
        (tester) async {
      await open(tester, _FakeReception(),
          size: const Size(360, 700), brightness: brightness, textScale: 1.5);
      await tester.ensureVisible(pad);
      await tester.pumpAndSettle();
      await draw(tester);
      await captureFrame('firma-letra-grande-${brightness.name}');
      expect(tester.takeException(), isNull);
    });
  }
}
