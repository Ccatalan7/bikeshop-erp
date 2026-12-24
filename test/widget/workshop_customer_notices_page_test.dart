import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:vinabike_erp/modules/bikeshop/pages/workshop_customer_notices_page.dart';
import 'package:vinabike_erp/modules/bikeshop/services/workshop_customer_notice_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

/// Answers like `workshop_customer_notice_overview_v1` and
/// `update_workshop_customer_notice_settings_v1` (20261105130000) without a
/// database. The counts and names are invented.
class _FakeNotices implements WorkshopCustomerNoticeService {
  _FakeNotices({this.canEdit = true});

  final bool canEdit;
  final updates = <Map<String, Object?>>[];
  List<String>? created;
  var whatsappSwitch = true;
  var terms = const WorkshopTerms();
  var receptionOn = false;

  Map<String, dynamic> _data() => {
        'started_at': '2026-11-05T09:00:00Z',
        'can_edit': canEdit,
        'email_switch': true,
        'whatsapp_switch': whatsappSwitch,
        'email_ready': true,
        'whatsapp_ready': true,
        'last_sent_at': '2026-11-05T15:02:00Z',
        'counts': [
          {'kind': 'received', 'channel': 'email', 'state': 'sent', 'count': 4},
          {
            'kind': 'received',
            'channel': 'whatsapp',
            'state': 'sent',
            'count': 21
          },
          {
            'kind': 'received',
            'channel': 'email',
            'state': 'skipped',
            'reason': 'no_email',
            'count': 17
          },
          {
            'kind': 'quote_ready',
            'channel': 'whatsapp',
            'state': 'sent',
            'count': 3
          },
          {
            'kind': 'ready',
            'channel': 'whatsapp',
            'state': 'skipped',
            'reason': 'already_delivered',
            'count': 5
          },
          {
            'kind': 'delivered',
            'channel': 'whatsapp',
            'state': 'pending',
            'count': 1
          },
        ],
        // La recibida con trato humano ya aprobada; el presupuesto con PDF
        // en revisión sale con la anterior; la lista no existe en ninguna
        // versión; la entregada con PDF en revisión y sin anterior espera
        // (y su versión con botón falta).
        'templates': [
          {'name': 'taller_recibida_v3', 'status': 'APPROVED'},
          {'name': 'taller_recibida_v1', 'status': 'APPROVED'},
          {'name': 'taller_presupuesto_pdf_v2', 'status': 'PENDING'},
          {'name': 'taller_presupuesto_v2', 'status': 'PENDING'},
          {'name': 'taller_presupuesto_v1', 'status': 'APPROVED'},
          {'name': 'taller_entregada_pdf_v2', 'status': 'PENDING'},
        ],
        'warranty': {
          'service_days': terms.serviceDays,
          'parts_months': terms.partsMonths,
        },
        // Como `workshop_reception_terms_internal` (20261224020000).
        'reception': {
          'free_days': terms.freeDays,
          'daily_amount': terms.dailyAmount,
          'cap_amount': terms.capAmount,
          'on': receptionOn,
          'received': receptionOn ? 23 : 0,
          'accepted': receptionOn ? 19 : 0,
        },
      };

  @override
  Future<WorkshopNoticeOverview> load({bool refreshTemplates = true}) async =>
      WorkshopNoticeOverview.fromMap(_data(), templateCheckFailed: false);

  @override
  Future<List<WorkshopNoticeRecord>> recent({int limit = 12}) async => [
        WorkshopNoticeRecord(
          id: 'n1',
          jobId: 'job-1',
          kind: WorkshopNoticeKind.received,
          channel: WorkshopNoticeChannel.whatsapp,
          state: 'sent',
          reason: null,
          createdAt: DateTime(2026, 11, 5, 12, 0),
          sentAt: DateTime(2026, 11, 5, 12, 2),
          jobNumber: 'PG-00480',
          customerName: 'Rocío Fuentes',
          accepted: receptionOn ? true : null,
        ),
        if (receptionOn)
          WorkshopNoticeRecord(
            id: 'n0',
            jobId: 'job-0',
            kind: WorkshopNoticeKind.received,
            channel: WorkshopNoticeChannel.whatsapp,
            state: 'sent',
            reason: null,
            createdAt: DateTime(2026, 11, 5, 11, 0),
            sentAt: DateTime(2026, 11, 5, 11, 2),
            jobNumber: 'PG-00479',
            customerName: 'Pedro Soto',
            accepted: false,
          ),
        WorkshopNoticeRecord(
          id: 'n2',
          jobId: 'job-1',
          kind: WorkshopNoticeKind.received,
          channel: WorkshopNoticeChannel.email,
          state: 'skipped',
          reason: 'no_email',
          createdAt: DateTime(2026, 11, 5, 12, 0),
          sentAt: null,
          jobNumber: 'PG-00480',
          customerName: 'Rocío Fuentes',
        ),
      ];

  @override
  Future<WorkshopNoticeOverview> update({
    bool? emailEnabled,
    bool? whatsappEnabled,
    WorkshopTerms? terms,
    bool? receptionOn,
  }) async {
    updates.add({
      if (emailEnabled != null) 'email': emailEnabled,
      if (whatsappEnabled != null) 'whatsapp': whatsappEnabled,
      if (terms != null) 'terms': terms,
      if (receptionOn != null) 'reception': receptionOn,
    });
    if (whatsappEnabled != null) whatsappSwitch = whatsappEnabled;
    if (terms != null) this.terms = terms;
    if (receptionOn != null) this.receptionOn = receptionOn;
    return WorkshopNoticeOverview.fromMap(_data(), templateCheckFailed: false);
  }

  @override
  Future<int> createTemplates(Iterable<String> names) async {
    created = names.toList();
    return created!.length;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es');
    await initializeDateFormatting('es_CL');
    final loader = FontLoader('Roboto');
    for (final asset in const <String>[
      'assets/fonts/Barlow-Regular.ttf',
      'assets/fonts/Barlow-Medium.ttf',
      'assets/fonts/Barlow-SemiBold.ttf',
    ]) {
      loader.addFont(rootBundle.load(asset));
    }
    await loader.load();
    final icons =
        File('${Platform.environment['FLUTTER_ROOT'] ?? '.fvm/flutter_sdk'}'
            '/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (icons.existsSync()) {
      final bytes = icons.readAsBytesSync();
      await (FontLoader('MaterialIcons')
            ..addFont(Future.value(ByteData.view(bytes.buffer))))
          .load();
    }
  });

  Future<void> open(
    WidgetTester tester,
    WorkshopCustomerNoticeService service, {
    Size size = const Size(1600, 1000),
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.resolve(
        preset: AppearancePresets.vinabike,
        brightness: brightness,
      ),
      home: Scaffold(body: WorkshopCustomerNoticesView(service: service)),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets(
      'the four moments say what went out, how each template stands and '
      'what was skipped', (tester) async {
    await open(tester, _FakeNotices());

    expect(find.text('Avisos al cliente'), findsOneWidget);
    expect(find.text('28'), findsOneWidget, reason: '4 + 21 + 3 sent');
    for (final kind in WorkshopNoticeKind.values) {
      expect(find.byKey(ValueKey('workshop-notice-moment-${kind.code}')),
          findsOneWidget);
    }
    expect(find.text('Plantilla aprobada'), findsOneWidget);
    expect(find.text('En revisión · sale con la anterior'), findsOneWidget);
    expect(find.text('Falta crearla en Meta'), findsOneWidget);
    expect(find.text('En revisión de Meta · espera'), findsOneWidget);
    expect(find.text('Omitidos: 17 sin correo'), findsOneWidget);
    expect(find.text('Omitidos: 5 ya la retiraron'), findsOneWidget);
    expect(find.text('PG-00480 · Rocío Fuentes'), findsNWidgets(2));
    expect(find.text('Sin correo'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an admin turns WhatsApp off and creates the missing template',
      (tester) async {
    final service = _FakeNotices();
    await open(tester, service);

    await tester
        .tap(find.byKey(const ValueKey('workshop-notices-whatsapp-switch')));
    await tester.pumpAndSettle();
    expect(service.updates.single['whatsapp'], isFalse);
    expect(
        find.text('Apagado: no sale ningún aviso por aquí.'), findsOneWidget);

    await tester
        .tap(find.byKey(const Key('workshop-notices-create-templates')));
    await tester.pumpAndSettle();
    // El presupuesto en dos toques (2026-12-02), en su v4, también se crea
    // desde aquí, aunque la preferida siga siendo la v2.
    expect(service.created, [
      // Para cuándo llega un repuesto, y si se atrasó (20261218032000).
      // La recepción que se acepta, su copia firmada, «Lista» con el último día
      // sin costo y el aviso antes del bodegaje (20261224020000).
      'taller_recepcion_pdf_v2',
      'taller_recepcion_firmada_v1',
      'taller_repuesto_pedido_v1',
      'taller_repuesto_atraso_v1',
      'taller_presupuesto_pdf_v4',
      'taller_lista_v4',
      'taller_lista_v5',
      'taller_bodegaje_aviso_v2',
      // El comprobante que pregunta por la próxima mantención, y ese aviso
      // (20261218015000).
      'taller_entregada_pdf_v3',
      'taller_mantencion_v1',
      'taller_entregada_v2',
    ]);
  });

  // 20261107120000: al llegar las plantillas con botón, todas faltaban en
  // Meta y la tarjeta las daba «en revisión». Una anterior aprobada cubre el
  // aviso, pero la tarjeta dice qué pasa con la nueva.
  test('the card tells a missing or rejected new template from one in review',
      () {
    WorkshopNoticeTemplateState state(List<Map<String, String>> templates) =>
        WorkshopNoticeOverview.fromMap(
          {'templates': templates},
          templateCheckFailed: false,
        ).templateState(WorkshopNoticeKind.received);

    const old = {'name': 'taller_recibida_v1', 'status': 'APPROVED'};
    expect(state([old]), WorkshopNoticeTemplateState.missingFallback);
    expect(
      state([
        old,
        {'name': 'taller_recibida_v3', 'status': 'REJECTED'},
      ]),
      WorkshopNoticeTemplateState.rejectedFallback,
    );
    expect(
      state([
        old,
        {'name': 'taller_recibida_v3', 'status': 'PENDING'},
      ]),
      WorkshopNoticeTemplateState.fallback,
    );
    expect(
      state([
        {'name': 'taller_recibida_v3', 'status': 'APPROVED'},
      ]),
      WorkshopNoticeTemplateState.approved,
    );
    expect(state(const []), WorkshopNoticeTemplateState.missing);
  });

  // 20261107140000: Meta dejó `taller_lista_v2` (el mapa) como MARKETING al
  // crearla, y la base no manda avisos con una de publicidad. La tarjeta lo
  // dice, y una de publicidad no cubre el aviso.
  test('a template Meta keeps as marketing neither counts nor covers', () {
    WorkshopNoticeTemplateState state(List<Map<String, String>> templates) =>
        WorkshopNoticeOverview.fromMap(
          {'templates': templates},
          templateCheckFailed: false,
        ).templateState(WorkshopNoticeKind.ready);

    const v1 = {
      'name': 'taller_lista_v1',
      'status': 'APPROVED',
      'category': 'UTILITY'
    };
    const v2 = {
      'name': 'taller_lista_v2',
      'status': 'APPROVED',
      'category': 'MARKETING'
    };
    // Desde el 2026-11-08 la nueva de «Lista para retirar» es la v4, con
    // trato humano; las anteriores la cubren mientras Meta la revisa.
    expect(WorkshopNoticeKind.ready.templateName, 'taller_lista_v4');
    expect(state([v1, v2]), WorkshopNoticeTemplateState.missingFallback);
    expect(state([v2]), WorkshopNoticeTemplateState.missing,
        reason: 'a marketing template does not cover the notice');
    expect(
      state([
        v1,
        v2,
        {'name': 'taller_lista_v4', 'status': 'PENDING', 'category': 'UTILITY'},
      ]),
      WorkshopNoticeTemplateState.fallback,
    );
    expect(
      state([
        v1,
        {
          'name': 'taller_lista_v4',
          'status': 'PENDING',
          'category': 'MARKETING'
        },
      ]),
      WorkshopNoticeTemplateState.marketingFallback,
    );
    expect(
      state([
        {
          'name': 'taller_lista_v4',
          'status': 'APPROVED',
          'category': 'MARKETING'
        },
      ]),
      WorkshopNoticeTemplateState.marketing,
    );
    expect(
      state([
        {
          'name': 'taller_lista_v4',
          'status': 'APPROVED',
          'category': 'UTILITY'
        },
      ]),
      WorkshopNoticeTemplateState.approved,
    );
  });

  testWidgets('the terms are saved only with valid values, all five together',
      (tester) async {
    final service = _FakeNotices();
    await open(tester, service);
    String text(String key) =>
        tester.widget<TextField>(find.byKey(Key(key))).controller!.text;
    expect([
      for (final key in [
        'workshop-terms-free-days',
        'workshop-terms-daily',
        'workshop-terms-cap',
        'workshop-warranty-days',
        'workshop-warranty-months',
      ])
        text(key),
    ], [
      '15',
      '1.000',
      '30.000',
      '45',
      '6'
    ]);

    final save = find.byKey(const Key('workshop-warranty-save'));
    await tester.enterText(
        find.byKey(const Key('workshop-warranty-days')), '400');
    await tester.enterText(
        find.byKey(const Key('workshop-terms-daily')), '25000');
    await tester.pump();
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Entre 0 y 365 días.'), findsOneWidget);
    expect(find.text('Entre \$0 y \$20.000.'), findsOneWidget);
    expect(service.updates, isEmpty);

    // Bajo el mínimo de la ley se avisa, y se guarda igual.
    await tester.enterText(
        find.byKey(const Key('workshop-warranty-days')), '21');
    await tester.enterText(
        find.byKey(const Key('workshop-warranty-months')), '3');
    await tester.enterText(
        find.byKey(const Key('workshop-terms-daily')), '1500');
    await tester.pump();
    expect(find.text('Mínimo legal: 30 días hábiles'), findsOneWidget);
    expect(find.text('Mínimo legal: 6 meses'), findsOneWidget);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(
        service.updates.single['terms'],
        const WorkshopTerms(
            dailyAmount: 1500, serviceDays: 21, partsMonths: 3));
    expect(find.text('Plazos guardados. Rigen desde ahora.'), findsOneWidget);
  });

  testWidgets('the reception with terms is switched here and says who accepted',
      (tester) async {
    final service = _FakeNotices();
    await open(tester, service);
    final toggle = find.byKey(const Key('workshop-reception-switch'));
    expect(find.descendant(of: toggle, matching: find.text('Apagada')),
        findsOneWidget);
    expect(find.textContaining('Aceptada'), findsNothing);

    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(service.updates.single, {'reception': true});
    expect(find.text('19 de 23 aceptadas en 30 días'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await open(tester, _FakeNotices()..receptionOn = true);
    expect(find.text('Bici recibida · WhatsApp · Aceptada', findRichText: true),
        findsOneWidget);
    expect(
        find.text('Bici recibida · WhatsApp · Sin aceptar', findRichText: true),
        findsOneWidget);
    expect(find.text('Bici recibida · Correo', findRichText: true),
        findsOneWidget);
  });

  // Encendida, «Bici recibida» sale con la que se acepta; la de siempre la
  // cubre mientras Meta la revisa.
  test('with the reception on, the card follows the template that is accepted',
      () {
    WorkshopNoticeTemplateState state(bool on, List<String> approved) =>
        WorkshopNoticeOverview.fromMap(
          {
            'reception': {'on': on},
            'templates': [
              for (final name in approved)
                {'name': name, 'status': 'APPROVED', 'category': 'UTILITY'},
            ],
          },
          templateCheckFailed: false,
        ).templateState(WorkshopNoticeKind.received);
    expect(state(false, ['taller_recibida_v3']),
        WorkshopNoticeTemplateState.approved);
    expect(state(true, ['taller_recibida_v3']),
        WorkshopNoticeTemplateState.missingFallback);
    expect(state(true, ['taller_recibida_v3', 'taller_recepcion_pdf_v2']),
        WorkshopNoticeTemplateState.approved);
  });

  testWidgets('without permission everything reads but nothing changes',
      (tester) async {
    await open(tester, _FakeNotices(canEdit: false));

    final whatsapp = tester.widget<SwitchListTile>(
        find.byKey(const ValueKey('workshop-notices-whatsapp-switch')));
    expect(whatsapp.onChanged, isNull);
    expect(find.byKey(const Key('workshop-notices-create-templates')),
        findsNothing);
    expect(find.byKey(const Key('workshop-warranty-save')), findsNothing);
    expect(
        tester
            .widget<SwitchListTile>(
                find.byKey(const Key('workshop-reception-switch')))
            .onChanged,
        isNull);
    expect(find.text('Los cambia administración.'), findsOneWidget);
  });

  testWidgets('a phone stacks everything in one column, light and dark',
      (tester) async {
    for (final brightness in Brightness.values) {
      await open(tester, _FakeNotices(),
          size: const Size(390, 844), brightness: brightness);
      expect(tester.takeException(), isNull);
      final received = tester.getRect(
          find.byKey(const ValueKey('workshop-notice-moment-received')));
      final quote = tester.getRect(
          find.byKey(const ValueKey('workshop-notice-moment-quote_ready')));
      expect(quote.top, greaterThan(received.bottom),
          reason: 'one moment under the other');
    }
  });
}
