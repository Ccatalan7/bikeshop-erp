import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/settings/pages/business_hours_settings_page.dart';
import 'package:vinabike_erp/modules/settings/services/business_hours_service.dart';
import 'package:vinabike_erp/modules/settings/services/workshop_calendar_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/vb_edit_dock.dart';

import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// Lo que devuelve `business_hours_board_v1` con la semana del taller, Google
/// Maps sin conectar, Instagram con otro horario y el WhatsApp del local por
/// confirmar.
Map<String, dynamic> _boardJson({
  bool canEdit = true,
  bool enabled = true,
  bool working = false,
  String? googleAccount,
  Map<String, dynamic> google = const {'state': 'same'},
}) =>
    {
      'week': {
        for (var day = 1; day <= 5; day++)
          '$day': [
            ['10:30', '19:00'],
          ],
        '6': [
          ['10:30', '15:30'],
        ],
        '7': [],
      },
      'words': 'Lunes a viernes 10:30 a 19:00 · Sábado 10:30 a 15:30',
      'can_edit': canEdit,
      'enabled': enabled,
      'working': working,
      'google_account': googleAccount,
      'places': [
        {'place': 'google', ...google},
        {'place': 'facebook', 'state': 'same', 'whole_week': true},
        {
          'place': 'instagram',
          'state': 'different',
          'shown': 'Lunes a viernes 10:00 a 18:30',
          'suggested': 'Lunes a viernes de 10:30 a 19:00',
        },
        {'place': 'whatsapp', 'state': 'silent'},
        {'place': 'whatsapp_shop', 'state': 'to_confirm'},
        {'place': 'una_futura', 'state': 'same'},
      ],
    };

class _FakeHours extends BusinessHoursService {
  _FakeHours(this.json);

  Map<String, dynamic> json;
  int loads = 0;
  final saved = <Map<String, dynamic>>[];
  final commands = <String>[];

  @override
  Future<BusinessHoursBoard> load() async {
    loads++;
    return BusinessHoursBoard.fromJson(json);
  }

  @override
  Future<BusinessHoursBoard> save(BusinessHoursWeek week) async {
    saved.add(BusinessHoursService.hoursPayload(week));
    json = {
      ...json,
      'week': {
        for (var day = 1; day <= 7; day++)
          '$day': [
            for (final span in week[day]!)
              [_clock(span.opens), _clock(span.closes)],
          ],
      },
    };
    return BusinessHoursBoard.fromJson(json);
  }

  @override
  Future<BusinessHoursBoard> command(String command,
      {BusinessHoursPlaceKind? place}) async {
    commands.add('$command ${place?.key ?? ''}'.trim());
    return BusinessHoursBoard.fromJson(json);
  }

  @override
  Future<Uri> googleConnectionUrl() async =>
      Uri.parse('https://example.invalid/permiso');

  static String _clock(int minutes) =>
      '${'${minutes ~/ 60}'.padLeft(2, '0')}:${'${minutes % 60}'.padLeft(2, '0')}';
}

class _BrokenHours extends _FakeHours {
  _BrokenHours() : super(_boardJson());

  bool broken = true;

  @override
  Future<BusinessHoursBoard> load() async =>
      broken ? throw Exception('sin red') : super.load();
}

class _EmptyCalendar extends WorkshopCalendarService {
  @override
  Future<List<WorkshopCalendarDay>> load(
          {DateTime? from, DateTime? to}) async =>
      const [];
}

Future<void> _open(
  WidgetTester tester,
  BusinessHoursService service, {
  Size size = const Size(1440, 1000),
  Brightness brightness = Brightness.light,
  Future<bool> Function(Uri url)? openLink,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.resolve(
        preset: AppearancePresets.vinabike, brightness: brightness),
    home: BusinessHoursSettingsPage(
      service: service,
      calendarService: _EmptyCalendar(),
      openLink: openLink,
    ),
  ));
  await tester.pumpAndSettle();
}

Finder _button(String label) => find.ancestor(
      of: find.text(label),
      matching: find.byWidgetPredicate(
          (widget) => widget.runtimeType.toString().startsWith('VbButton')),
    );

void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
  });

  test('la semana viaja en la forma que guarda la base', () {
    final board = BusinessHoursBoard.fromJson(_boardJson());
    final periods =
        BusinessHoursService.hoursPayload(board.week!)['periods'] as List;
    expect(periods, hasLength(6));
    expect(periods.first, {
      'open': {'day': 1, 'time': '1030'},
      'close': {'day': 1, 'time': '1900'},
    });
    expect(periods.last['close'], {'day': 6, 'time': '1530'});
    expect(board.places, hasLength(5), reason: 'un lugar nuevo no la rompe');
  });

  testWidgets('dice qué muestra cada lugar y qué se puede hacer',
      (tester) async {
    await _open(tester, _FakeHours(_boardJson()));

    expect(find.text('Página web'), findsOneWidget);
    expect(find.text('Igual'), findsNWidgets(3));
    expect(find.text('Distinto'), findsOneWidget);
    expect(find.text('Lunes a viernes 10:00 a 18:30'), findsOneWidget);
    expect(find.text('Sin horario'), findsOneWidget);
    expect(find.text('Por confirmar'), findsOneWidget);
    expect(find.text('47,5 h'), findsOneWidget);
    expect(find.text('Conectar'), findsOneWidget);
    expect(find.text('Copiar texto'), findsOneWidget);
    expect(find.text('Confirmar'), findsOneWidget);
    expect(find.text('Volver al del ERP'), findsNothing);
  });

  testWidgets('un texto del sitio con otra hora se ve con su página',
      (tester) async {
    final json = _boardJson();
    json['places'] = [
      {
        'place': 'website',
        'state': 'different',
        'shown': 'Sábado 10:30 a 14:00',
        'text': '/ · Sábado de 10:30 a 14:00.',
      },
      ...json['places'] as List,
    ];
    await _open(tester, _FakeHours(json));

    expect(find.text('Página web'), findsOneWidget);
    expect(find.text('/ · Sábado de 10:30 a 14:00.'), findsOneWidget);
    expect(find.text('Abrir páginas'), findsOneWidget);
  });

  testWidgets('los botones van del mismo ancho y en la misma línea',
      (tester) async {
    await _open(tester, _FakeHours(_boardJson()));

    final rects = [
      for (final label in ['Conectar', 'Copiar texto', 'Confirmar'])
        tester.getRect(_button(label).first),
    ];
    expect({for (final rect in rects) rect.left}, hasLength(1));
    expect({for (final rect in rects) rect.width}, hasLength(1));
  });

  testWidgets('un cambio se puede cancelar o guardar, con la semana entera',
      (tester) async {
    final service = _FakeHours(_boardJson());
    await _open(tester, service);

    expect(find.byType(VbEditDock), findsNothing);
    await tester.tap(find.byType(Switch).last);
    await tester.pumpAndSettle();
    expect(find.text('Cerrado'), findsNothing);
    expect(find.text('1 cambio sin guardar'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(find.text('Cerrado'), findsOneWidget);

    await tester.tap(find.byType(Switch).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar horario'));
    await tester.pumpAndSettle();
    final periods = service.saved.single['periods'] as List;
    expect(periods, hasLength(7));
    expect(
        periods.last,
        {
          'open': {'day': 0, 'time': '1030'},
          'close': {'day': 0, 'time': '1530'},
        },
        reason: 'el domingo parte con las horas del sábado');

    expect(find.byType(VbEditDock), findsNothing, reason: 'ya se guardó');
  });

  testWidgets('un día con dos tramos se muestra y se guarda con los dos',
      (tester) async {
    final json = _boardJson();
    (json['week'] as Map)['1'] = [
      ['10:00', '14:00'],
      ['15:00', '19:00'],
    ];
    final service = _FakeHours(json);
    await _open(tester, service);

    expect(find.text('15:00'), findsOneWidget);
    expect(find.text('8 h'), findsOneWidget);
    await tester.tap(find.text('Igualar lunes a viernes'));
    await tester.pumpAndSettle();
    expect(find.text('Igualar lunes a viernes'), findsNothing);
    await tester.tap(find.text('Guardar horario'));
    await tester.pumpAndSettle();
    expect(service.saved.single['periods'], hasLength(11));
  });

  testWidgets('un horario que cierra antes de abrir no se guarda',
      (tester) async {
    final json = _boardJson();
    (json['week'] as Map)['1'] = [
      ['10:30', '09:00'],
    ];
    final service = _FakeHours(json);
    await _open(tester, service);

    expect(find.text('Cierra antes de abrir'), findsOneWidget);
    await tester.tap(find.byType(Switch).last);
    await tester.pumpAndSettle();
    expect(find.text('Cierra antes de abrir'), findsNWidgets(2));
    await tester.tap(find.text('Guardar horario'));
    await tester.pumpAndSettle();
    expect(service.saved, isEmpty);
  });

  testWidgets('si Google cambia por su cuenta hay dos salidas', (tester) async {
    final service = _FakeHours(_boardJson(
      googleAccount: 'cuenta@example.invalid',
      google: {
        'state': 'different',
        'whole_week': true,
        'shown': 'Lunes a viernes 10:00 a 18:00',
      },
    ));
    await _open(tester, service);

    expect(find.text('Conectar'), findsNothing);
    await tester.tap(find.text('Volver al del ERP'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Usar este en todos'));
    await tester.pumpAndSettle();
    expect(service.commands, ['use_erp google', 'use_place google']);
  });

  testWidgets('Conectar abre Google, y al volver se lee de nuevo',
      (tester) async {
    final service = _FakeHours(_boardJson());
    final opened = <Uri>[];
    await _open(tester, service, openLink: (url) async {
      opened.add(url);
      return true;
    });

    await tester.tap(find.text('Conectar'));
    await tester.pumpAndSettle();
    expect(opened.single.host, 'example.invalid');
    final before = service.loads;
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
    expect(service.loads, before + 1);
  });

  testWidgets('copia el texto de Instagram y confirma el WhatsApp del local',
      (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    final service = _FakeHours(_boardJson());
    await _open(tester, service);

    await tester.tap(find.text('Copiar texto'));
    await tester.pumpAndSettle();
    expect(copied, 'Lunes a viernes de 10:30 a 19:00');
    await tester.tap(find.text('Confirmar'));
    await tester.pumpAndSettle();
    expect(service.commands, ['confirm whatsapp_shop']);
  });

  testWidgets('mientras publica, mira hasta que termina', (tester) async {
    final service = _FakeHours(_boardJson(working: true));
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.resolve(
          preset: AppearancePresets.vinabike, brightness: Brightness.light),
      home: BusinessHoursSettingsPage(
        service: service,
        calendarService: _EmptyCalendar(),
      ),
    ));
    await tester.pump();
    await tester.pump();
    expect(find.text('Actualizando'), findsOneWidget);

    // Lo que la persona escribe mientras tanto no se pierde.
    await tester.tap(find.byType(Switch).last);
    await tester.pump(const Duration(milliseconds: 400));
    service.json = _boardJson();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Actualizando'), findsNothing);
    expect(find.text('Cerrado'), findsNothing);
  });

  testWidgets('sin permiso se mira y no se toca', (tester) async {
    final service = _FakeHours(_boardJson(canEdit: false));
    await _open(tester, service);

    expect(find.text('Conectar'), findsNothing);
    expect(find.text('Leer ahora'), findsNothing);
    expect(tester.widget<Switch>(find.byType(Switch).first).onChanged, isNull);
  });

  testWidgets('con el interruptor apagado sólo está el horario',
      (tester) async {
    await _open(tester, _FakeHours(_boardJson(enabled: false)));
    expect(find.text('Dónde se muestra'), findsNothing);
    expect(find.text('Semana'), findsOneWidget);
  });

  testWidgets('si no se pudo leer, no inventa un horario', (tester) async {
    final service = _BrokenHours();
    await _open(tester, service);
    expect(find.text('No se pudo leer el horario'), findsOneWidget);
    expect(find.byType(Switch), findsNothing);
    service.broken = false;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.byType(Switch), findsNWidgets(7));
  });

  for (final brightness in Brightness.values) {
    for (final size in const [
      Size(360, 1700),
      Size(820, 1500),
      Size(1920, 1000)
    ]) {
      testWidgets('cabe a ${size.width.toInt()} de ancho en ${brightness.name}',
          (tester) async {
        await _open(
          tester,
          _FakeHours(_boardJson(google: {
            'state': 'different',
            'whole_week': true,
            'shown': 'Lunes a viernes 10:00 a 18:00 · Sábado 10:00 a 14:00',
          })),
          size: size,
          brightness: brightness,
        );
        expect(tester.takeException(), isNull);
        expect(find.text('Lunes'), findsOneWidget);
        await tester.tap(find.byType(Switch).last);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(VbEditDock), findsOneWidget);
        await captureFrame('horario_${size.width.toInt()}_${brightness.name}');
        if (size.width < 900) {
          for (final time in ['10:30', '19:00']) {
            expect(
              tester
                  .getSize(find
                      .ancestor(
                          of: find.text(time).first,
                          matching: find.byType(InkWell))
                      .first)
                  .height,
              greaterThanOrEqualTo(48),
            );
          }
        }
      });
    }
  }
}
