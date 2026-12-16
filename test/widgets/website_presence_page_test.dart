import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/website/presence/instagram_block.dart';
import 'package:vinabike_erp/modules/website/presence/presence_controller.dart';
import 'package:vinabike_erp/modules/website/presence/presence_models.dart';
import 'package:vinabike_erp/modules/website/presence/presence_service.dart';
import 'package:vinabike_erp/modules/website/presence/reports_sections.dart';
import 'package:vinabike_erp/modules/website/presence/website_presence_page.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

/// «Reportes» (Sitio Web › Reportes, 2026-12-05; «Presencia en internet»
/// since 2026-10-14) with rows shaped like the `web_presence_*` tables: every
/// block draws on desktop and phone, light and dark; the period compares
/// whole halves ending on Search Console's last day; Analytics without access
/// says what to do instead of an empty chart; the way to a purchase is in
/// people; the review every two days and the consoles' readings show as read.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('es');
    await initializeDateFormatting('es_CL');
  });

  final end = DateTime(2026, 10, 11);
  String day(int back) =>
      end.subtract(Duration(days: back)).toIso8601String().substring(0, 10);

  // 120 days: the last 28 with 2 clicks and 100 views a day at position 8,
  // the 28 before with 1 click and 80 views at position 12.
  final searchRows = [
    for (var back = 119; back >= 0; back--)
      {
        'day': day(back),
        'clicks': back < 28 ? 2 : 1,
        'impressions': back < 28 ? 100 : 80,
        'position': back < 28 ? 8.0 : 12.0,
      },
  ];

  ThemeData theme(Brightness brightness) => AppTheme.resolve(
        preset: AppearancePresets.all.first,
        brightness: brightness,
      );

  late _FakePresenceService service;
  late PresenceController controller;

  PresenceController build({bool withTraffic = false, bool noAccess = false}) {
    service = _FakePresenceService(
      search: searchRows,
      withTraffic: withTraffic,
      noAccess: noAccess,
      day: day,
    );
    return controller = PresenceController(
      service: service,
      tenantService: TenantService.testing(
        currentUserId: () => 'user-1',
        profileLookup: (_) async => [
          {'tenant_id': 'tenant-1', 'role': 'admin', 'permissions': {}},
        ],
      ),
    );
  }

  Future<void> pump(
    WidgetTester tester, {
    required Size size,
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: theme(brightness),
      home: Scaffold(
        body: WebsitePresencePage(controller: controller, embedded: true),
      ),
    ));
    await tester.pumpAndSettle();
  }

  for (final (label, size) in [
    ('desktop', const Size(1600, 1000)),
    ('tablet', const Size(834, 1112)),
    ('phone', const Size(390, 844)),
  ]) {
    for (final dark in [false, true]) {
      final mode = dark ? 'dark' : 'light';
      testWidgets('every block draws on $label, $mode', (tester) async {
        build(withTraffic: true);
        await pump(
          tester,
          size: size,
          brightness: dark ? Brightness.dark : Brightness.light,
        );
        for (final r in tester.allRenderObjects.whereType<RenderFlex>()) {
          if (r.direction != Axis.horizontal || !r.hasSize) continue;
          var sum = 0.0;
          r.visitChildren((c) => sum += (c as RenderBox).size.width);
          if (sum > r.size.width + 0.5) {
            debugPrint('OVERFLOW ${r.size.width} < $sum: ${r.debugCreator}');
          }
        }
        final error = tester.takeException();
        expect(error, isNull,
            reason: error is FlutterError ? error.toStringDeep() : '$error');
        for (final title in [
          'Clics desde Google',
          'Día a día',
          'Lo que la gente busca',
          'Páginas que aparecen',
          'Páginas en Google',
          'Lo que dice la consola',
          'De dónde llegan',
          'El camino hasta la compra',
          'Publicado',
          'Cuenta suspendida por «Información engañosa»',
          'Bitácora',
        ]) {
          final target = find.text(title);
          await tester.scrollUntilVisible(target, 300,
              scrollable: find.byType(Scrollable).first);
          expect(target, findsOneWidget, reason: '$title on $label $mode');
        }
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets(
      'the period ends on the last Search Console day and compares '
      'with the one before', (tester) async {
    build();
    await pump(tester, size: const Size(1600, 1000));
    expect(controller.currentRange!.to, end);
    expect(controller.current.clicks, 56);
    expect(controller.previous.clicks, 28);
    expect(controller.current.position, closeTo(8, 0.001));
    // 56 against 28: doubled.
    expect(find.text('▲ 100 %'), findsWidgets);
    expect(service.termCalls.last.$2, end);
    expect(service.termCalls.last.$1, end.subtract(const Duration(days: 27)));

    controller.setPeriod(PresencePeriod.week);
    await tester.pumpAndSettle();
    expect(service.termCalls.last.$1, end.subtract(const Duration(days: 6)));
    expect(controller.current.clicks, 14);
  });

  testWidgets('a read in any order still ends the period on the last day',
      (tester) async {
    build();
    service.search = searchRows.reversed.toList();
    await pump(tester, size: const Size(1600, 1000));
    expect(controller.currentRange!.to, end);
    expect(controller.current.clicks, 56);
  });

  testWidgets('a read that never answers is tried again, not waited forever',
      (tester) async {
    build(withTraffic: true);
    service.hangOnce.addAll({'runs', 'traffic'});
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: theme(Brightness.light),
      home: Scaffold(
        body: WebsitePresencePage(controller: controller, embedded: true),
      ),
    ));
    await tester.pump(const Duration(seconds: 16));
    await tester.pump(const Duration(seconds: 16));
    await tester.pumpAndSettle();
    expect(controller.hasData, isTrue);
    expect(controller.hasTraffic, isTrue);
    expect(find.text('Día a día'), findsOneWidget);
  });

  testWidgets('a page outside https is shown whole', (tester) async {
    build();
    service.pages = [
      'http://tienda.example/',
      'https://tienda.example/servicios'
    ];
    await pump(tester, size: const Size(1600, 1000));
    final whole = find.text('http://tienda.example/');
    await tester.scrollUntilVisible(whole, 300,
        scrollable: find.byType(Scrollable).first);
    expect(whole, findsOneWidget);
    expect(find.text('/servicios'), findsOneWidget);
  });

  testWidgets('Analytics without access names the account to add',
      (tester) async {
    build(noAccess: true);
    await pump(tester, size: const Size(1600, 1000));
    final notice = find.text('Analytics todavía no deja leer las visitas');
    await tester.scrollUntilVisible(notice, 300,
        scrollable: find.byType(Scrollable).first);
    expect(notice, findsOneWidget);
    expect(
        find.text('cuenta@proyecto.iam.gserviceaccount.com'), findsOneWidget);
    // One notice across the page, not one per Analytics block.
    expect(find.text('El camino hasta la compra'), findsNothing);
    expect(find.text('Analytics sin datos aún'), findsOneWidget);
  });

  testWidgets('visits by channel and the way to a purchase read Analytics',
      (tester) async {
    build(withTraffic: true);
    await pump(tester, size: const Size(1600, 1000));
    final organic = controller.organic!;
    expect(organic.sessions, 28 * 6);
    expect(organic.previousSessions, 28 * 3);
    expect(controller.visits, 28 * 8);
    final steps = controller.funnelSteps;
    expect(steps.first.label, 'Entraron al sitio');
    expect(steps.first.users, 490);
    expect(steps.last.label, 'Pagaron');
    expect(steps.last.users, 0);
    expect(controller.contactStep!.users, 24);
    final row = find.text('Google y otros buscadores');
    await tester.scrollUntilVisible(row, 300,
        scrollable: find.byType(Scrollable).first);
    expect(row, findsOneWidget);
    expect(find.text('Pagaron'), findsOneWidget);
    // 246 opened a product and 14 added it to the cart: the warning goes on
    // the cart, where the share of the step before is the lowest.
    expect(find.text('aquí se van casi todos'), findsOneWidget);

    // A source opens in place the pages its visits landed on.
    expect(find.text('/guias/en-bici-a-lo-vasquez'), findsNothing);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.text('/guias/en-bici-a-lo-vasquez'), findsOneWidget);
    expect(find.text('Portada'), findsOneWidget);
  });

  testWidgets('the review every two days and the consoles show as read',
      (tester) async {
    build(withTraffic: true);
    service.review = true;
    await pump(tester, size: const Size(1600, 1000));
    // The band shows it at the top; the log lists it too, on its day.
    expect(
        find.descendant(
            of: find.byType(ReportsAnalysisBand),
            matching: find.text('Google trae más gente, pero nadie paga')),
        findsOneWidget);
    expect(find.text('Lo que veo'), findsOneWidget);
    expect(find.text('Lo que haría'), findsOneWidget);
    expect(find.text('227 clics desde Google en 4 semanas.'), findsOneWidget);
    expect(find.text('Revisar el último paso del pago.'), findsOneWidget);
    final speed = find.text('Velocidad en celular');
    await tester.scrollUntilVisible(speed, 300,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('120 rápidas · 0 lentas'), findsOneWidget);
    final merchant = find.text('Clics a la tienda online');
    await tester.scrollUntilVisible(merchant, 300,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('248'), findsOneWidget);
    expect(find.text('▲ 52 %'), findsOneWidget);
  });

  group('Instagram', () {
    // 10:32 of the 16th in Chile; what was published on the 17th of November
    // at 21:30 in Chile is already the 18th in UTC.
    final now = DateTime.utc(2026, 12, 16, 13, 32);
    Map<String, dynamic> item(String kind, String at,
            {int? likes, int? comments}) =>
        {
          'kind': kind,
          'published_at': at,
          'permalink': 'https://www.instagram.com/p/$kind$at/',
          'likes': likes,
          'comments': comments,
        };

    Future<void> pumpBlock(WidgetTester tester, InstagramRecord record,
        {Object? error, double width = 520}) async {
      build(withTraffic: true);
      service
        ..record = record
        ..recordError = error;
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await controller.load();
      await tester.pumpWidget(MaterialApp(
        theme: theme(Brightness.light),
        home: Scaffold(
          body: SingleChildScrollView(
            child: ListenableBuilder(
              listenable: controller,
              builder: (context, _) => ReportsInstagramBlock(
                  controller: controller, clock: () => now),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    InstagramRecord record(
            List<(String, int)> days, List<Map<String, dynamic>> items) =>
        InstagramRecord(
          days: [
            for (final (day, followers) in days)
              InstagramDay.fromRow({'day': day, 'followers': followers}),
          ],
          publications: [
            for (final row in items) InstagramPublication.fromRow(row),
          ],
        );

    testWidgets('what was published, how it did and who follows',
        (tester) async {
      await pumpBlock(
        tester,
        record([
          ('2026-11-10', 1200),
          ('2026-12-16', 1204)
        ], [
          item('story', '2026-12-16T01:00:00Z'),
          item('story', '2026-12-10T12:00:00Z'),
          item('post', '2026-11-29T23:34:37Z', likes: 11, comments: 1),
          // The 28 days start on the 19th of November.
          item('post', '2026-11-18T00:30:00Z', likes: 40, comments: 3),
        ]),
      );
      expect(
          find.text('1.204 seguidores · +4 en 28 días · '
              '0 visitas a la tienda desde redes'),
          findsOneWidget);
      // The shop's day, not the device's or UTC's.
      expect(find.text('15 dic'), findsOneWidget);
      expect(find.text('29 nov'), findsOneWidget);
      expect(find.text('Historia'), findsNWidgets(2));
      expect(find.text('11 me gusta'), findsOneWidget);
      expect(find.text('1 comentario'), findsOneWidget);
      expect(find.text('40 me gusta'), findsNothing);
      // The story of the 10th already left Instagram: only a photo.
      expect(find.bySemanticsLabel('Historia, 15 dic, abrir en Instagram'),
          findsOneWidget);
      expect(find.bySemanticsLabel('Historia, 10 dic'), findsOneWidget);
      expect(
          find.bySemanticsLabel('Publicación, 29 nov, 11 me gusta, '
              '1 comentario, abrir en Instagram'),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a quiet period shows the last ones', (tester) async {
      await pumpBlock(
        tester,
        record([
          ('2026-12-16', 571)
        ], [
          item('post', '2026-07-08T17:49:01Z', likes: 26, comments: 0),
          item('post', '2025-01-01T16:00:00Z', likes: 26),
        ]),
        width: 360,
      );
      expect(find.text('Nada en 28 días. Lo último:'), findsOneWidget);
      expect(find.text('8 jul'), findsOneWidget);
      expect(find.text('1 ene 2025'), findsOneWidget);
      // One day is not a change.
      expect(find.textContaining(' en 28 días · '), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a long period folds, and a failed read is tried again',
        (tester) async {
      final many = record([
        ('2026-12-16', 571)
      ], [
        for (var day = 16; day > 7; day--)
          item('story', '2026-12-${'$day'.padLeft(2, '0')}T12:00:00Z'),
      ]);
      await pumpBlock(tester, many, error: StateError('sin red'));
      expect(find.text('No cargó'), findsOneWidget);
      service.recordError = null;
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();
      // One row, as many as fit.
      expect(find.text('Historia'), findsNWidgets(3));
      await tester.tap(find.text('Ver 6 más'));
      await tester.pumpAndSettle();
      expect(find.text('Historia'), findsNWidgets(9));
      await tester.tap(find.text('Ver menos'));
      await tester.pumpAndSettle();
      expect(find.text('Historia'), findsNWidgets(3));
    });
  });

  test('a review note splits what it saw from what it would do', () {
    final parts = AnalysisParts.of(
        '• Lo primero.\nUna línea suelta.\n→ Hacer esto.\n-> Y esto.\n');
    expect(parts.seen, ['Lo primero.', 'Una línea suelta.']);
    expect(parts.todo, ['Hacer esto.', 'Y esto.']);
  });

  testWidgets('a coverage state opens its addresses', (tester) async {
    build();
    await pump(tester, size: const Size(1600, 1000));
    final state = find.text('Descubierta, aún sin rastrear');
    await tester.scrollUntilVisible(state, 300,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(state);
    await tester.pumpAndSettle();
    expect(service.stateCalls, ['Discovered - currently not indexed']);
    expect(find.text('/producto/bolso-de-cuadro'), findsOneWidget);
    expect(find.text('Google no la ha rastreado'), findsOneWidget);
  });

  test('the position of a period is weighted by impressions', () {
    final totals = SearchTotals.of([
      SearchDay(day: end, clicks: 1, impressions: 90, position: 10),
      SearchDay(day: end, clicks: 0, impressions: 10, position: 50),
    ]);
    expect(totals.position, closeTo(14, 0.0001));
    expect(totals.ctr, closeTo(0.01, 0.0001));
  });
}

class _FakePresenceService extends PresenceService {
  _FakePresenceService({
    required this.search,
    required this.withTraffic,
    required this.noAccess,
    required this.day,
  }) : super(SupabaseClient(
          'http://localhost:54321',
          'test-anon-key',
          // Built inside the test's fake clock: no token refresh timer.
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ));

  List<Map<String, dynamic>> search;
  List<String>? pages;
  final bool withTraffic;
  final bool noAccess;
  final String Function(int back) day;
  final termCalls = <(DateTime, DateTime)>[];
  final hangOnce = <String>{};
  bool review = false;
  InstagramRecord record = const InstagramRecord();
  Object? recordError;

  @override
  Future<InstagramRecord> instagram(String tenantId) async {
    if (recordError case final error?) throw error;
    return record;
  }

  Future<T> _maybeHang<T>(String name, Future<T> Function() answer) =>
      hangOnce.remove(name) ? Completer<T>().future : answer();
  final stateCalls = <String>[];

  @override
  Future<List<SearchDay>> searchDays(String tenantId) async =>
      [for (final row in search) SearchDay.fromRow(row)];

  @override
  Future<List<IndexDay>> indexDays(String tenantId) async => [
        IndexDay.fromRow({
          'day': day(0),
          'sitemap_urls': 1283,
          'inspected': 307,
          'indexed': 240,
          'by_state': {
            'Submitted and indexed': 240,
            'Discovered - currently not indexed': 50,
            'Crawled - currently not indexed': 12,
            'Page with redirect': 5,
          },
          'sitemap_submitted': 1283,
          'sitemap_last_read': '2026-10-13T16:10:42Z',
        }),
      ];

  @override
  Future<List<TrafficRow>> traffic(
          String tenantId, PresenceScope scope, DateTime from) =>
      _maybeHang('traffic', () async => _traffic());

  List<TrafficRow> _traffic() {
    if (!withTraffic) return const [];
    return [
      for (var back = 55; back >= 0; back--) ...[
        TrafficRow.fromRow({
          'day': day(back),
          'channel': 'Organic Search',
          'sessions': back < 28 ? 6 : 3,
          'engaged_sessions': back < 28 ? 5 : 2,
          'users': 4,
          'key_events': 0,
        }),
        TrafficRow.fromRow({
          'day': day(back),
          'channel': 'Direct',
          'sessions': 2,
          'engaged_sessions': 1,
          'users': 2,
          'key_events': 0,
        }),
      ],
    ];
  }

  @override
  Future<List<FunnelCount>> funnel(String tenantId, PresenceScope scope) async {
    if (!withTraffic) return const [];
    FunnelCount row(String event, int users, bool current) =>
        FunnelCount.fromRow({
          'period_days': 28,
          'window_kind': current ? 'actual' : 'anterior',
          'event_name': event,
          'users': users,
          'events': users + users ~/ 2,
          'from_day': day(current ? 27 : 55),
          'to_day': day(current ? 0 : 28),
        });
    return [
      for (final (event, now, before) in [
        ('session_start', 490, 277),
        ('view_item_list', 399, 249),
        ('view_item', 246, 172),
        ('add_to_cart', 14, 6),
        ('view_cart', 8, 3),
        ('begin_checkout', 7, 2),
        ('add_shipping_info', 4, 2),
        ('add_payment_info', 3, 1),
        ('purchase', 0, 1),
        ('contact', 24, 17),
      ]) ...[
        row(event, now, true),
        row(event, before, false),
      ],
    ];
  }

  @override
  Future<List<LandingRow>> landing(
      String tenantId, PresenceScope scope, DateTime from) async {
    if (!withTraffic) return const [];
    return [
      LandingRow.fromRow({
        'day': day(2),
        'channel': 'Organic Search',
        'landing_page': '/guias/en-bici-a-lo-vasquez',
        'sessions': 5,
      }),
      LandingRow.fromRow({
        'day': day(3),
        'channel': 'Organic Search',
        'landing_page': '/',
        'sessions': 3,
      }),
      LandingRow.fromRow({
        'day': day(3),
        'channel': 'Direct',
        'landing_page': '/servicios',
        'sessions': 2,
      }),
    ];
  }

  @override
  Future<List<PresenceReading>> readings(String tenantId) async => [
        PresenceReading.fromRow({
          'day': day(0),
          'source': 'search_console',
          'key': 'velocidad',
          'label': 'Velocidad en celular',
          'detail': '120 rápidas · 0 lentas',
          'tone': 'ok',
          'sort': 1,
        }),
        PresenceReading.fromRow({
          'day': day(0),
          'source': 'merchant',
          'key': 'estado',
          'label': 'Cuenta suspendida por «Información engañosa»',
          'detail': 'Google no acepta más revisiones.',
          'tone': 'danger',
          'sort': 1,
        }),
        PresenceReading.fromRow({
          'day': day(0),
          'source': 'merchant',
          'key': 'clics_tienda',
          'label': 'Clics a la tienda online',
          'figure': '248',
          'change_pct': 52.1,
          'tone': 'neutral',
          'sort': 2,
        }),
        // An older reading of the same console stays out of the page.
        PresenceReading.fromRow({
          'day': day(9),
          'source': 'merchant',
          'key': 'clics_tienda',
          'label': 'Clics a la tienda online',
          'figure': '190',
          'tone': 'neutral',
          'sort': 2,
        }),
      ];

  @override
  Future<List<DateTime>> paidOrders(String tenantId) async =>
      [DateTime.parse('${day(20)}T15:00:00')];

  @override
  Future<List<PresenceTerm>> terms(
    String tenantId, {
    required String kind,
    required DateTime from,
    required DateTime to,
    int limit = 50,
  }) async {
    termCalls.add((from, to));
    return kind == 'query'
        ? [
            PresenceTerm.fromRow({
              'term': 'taller de bicicletas',
              'clicks': 12,
              'impressions': 300,
              'avg_position': 6.2,
              'previous_clicks': 4,
              'previous_impressions': 210,
              'previous_avg_position': 11.0,
            }),
            PresenceTerm.fromRow({
              'term': 'cambio de pastillas de freno',
              'clicks': 0,
              'impressions': 14,
              'avg_position': 31.0,
              'previous_clicks': 0,
              'previous_impressions': 0,
              'previous_avg_position': null,
            }),
          ]
        : pages != null
            ? [
                for (final page in pages!)
                  PresenceTerm.fromRow({
                    'term': page,
                    'clicks': 1,
                    'impressions': 10,
                    'avg_position': 5.0,
                    'previous_clicks': 1,
                    'previous_impressions': 10,
                    'previous_avg_position': 5.0,
                  }),
              ]
            : [
                PresenceTerm.fromRow({
                  'term': 'https://tienda.example/servicios',
                  'clicks': 9,
                  'impressions': 120,
                  'avg_position': 7.5,
                  'previous_clicks': 1,
                  'previous_impressions': 30,
                  'previous_avg_position': 15.0,
                }),
              ];
  }

  @override
  Future<List<PresenceNote>> notes(String tenantId) async => [
        PresenceNote.fromRow({
          'id': 'n1',
          'kind': 'cambio',
          'day': day(10),
          'title': 'La ficha muestra la marca en el nombre',
          'body': 'catalogo: la ficha muestra la marca en el nombre.',
          'source': 'wiki',
        }),
        PresenceNote.fromRow({
          'id': 'n2',
          'kind': 'analisis',
          'day': day(2),
          'title': 'Las búsquedas del taller suben',
          'body': 'Análisis semanal.',
          'source': 'analisis',
        }),
        if (review)
          PresenceNote.fromRow({
            'id': 'n3',
            'kind': 'analisis',
            'day': day(1),
            'title': 'Google trae más gente, pero nadie paga',
            'body': '• 227 clics desde Google en 4 semanas.\n'
                '• Nadie pagó.\n'
                '→ Revisar el último paso del pago.',
            'source': 'analisis-google',
          }),
      ];

  @override
  Future<List<PresenceRun>> runs(String tenantId, {int limit = 12}) =>
      _maybeHang('runs', () async => _runs());

  List<PresenceRun> _runs() => [
        PresenceRun.fromRow({
          'task': 'collect',
          'status': 'ok',
          'started_at': '2026-10-14T09:23:00Z',
          'finished_at': '2026-10-14T09:24:00Z',
          'detail': {
            'errors': <String>[],
            if (noAccess)
              'traffic': {
                'noAccess': true,
                'property': '123456789',
                'account': 'cuenta@proyecto.iam.gserviceaccount.com',
              },
          },
        }),
      ];

  @override
  Future<PresenceSettings> settings(String tenantId) async =>
      PresenceSettings.fromRow({
        'enabled': true,
        'ga4_property_id': '123456789',
        'gsc_site': 'sc-domain:tienda.example',
      });

  @override
  Future<List<PresenceUrl>> urlsInState(String tenantId, String state,
      {int limit = 200}) async {
    stateCalls.add(state);
    return [
      PresenceUrl.fromRow({
        'url': 'https://tienda.example/producto/bolso-de-cuadro',
        'coverage_state': state,
        'verdict': 'NEUTRAL',
        'last_crawl_at': null,
        'inspected_at': '2026-10-14T09:00:00Z',
        'google_canonical': null,
      }),
    ];
  }
}
