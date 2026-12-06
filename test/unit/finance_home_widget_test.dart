import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/accounting/home_widget/finance_home_widget.dart';
import 'package:vinabike_erp/modules/accounting/models/dashboard_metrics.dart';

MonthlyIncomeExpensePoint _month(
        int year, int month, double income, double expense) =>
    MonthlyIncomeExpensePoint(
      periodStart: DateTime(year, month),
      periodEnd: DateTime(year, month + 1, 0),
      income: income,
      expense: expense,
    );

MonthlyIncomeExpensePoint _day(DateTime day, double income, double expense) =>
    MonthlyIncomeExpensePoint(
      periodStart: day,
      periodEnd: day,
      income: income,
      expense: expense,
    );

class _FakeHomeWidget implements FinanceHomeWidget {
  final shown = <String?>[];

  @override
  Future<bool> canPin() async => false;

  @override
  Future<bool> pin() async => false;

  @override
  Future<void> show(String? snapshot) async => shown.add(snapshot);
}

void main() {
  group('compactClp', () {
    test('escribe los montos cortos, como en el widget', () {
      expect(compactClp(31470000), r'$31,5 M');
      expect(compactClp(4120000), r'$4,1 M');
      expect(compactClp(1000000), r'$1 M');
      expect(compactClp(999600), r'$1 M');
      expect(compactClp(850000), r'$850 mil');
      expect(compactClp(4500), r'$5 mil');
      expect(compactClp(950), r'$950');
      expect(compactClp(-1200000), r'−$1,2 M');
      expect(compactClp(123456789), r'$123 M');
    });
  });

  group('fullClp', () {
    test('escribe los pesos completos, como el ERP', () {
      expect(fullClp(777500), r'$777.500');
      expect(fullClp(1234567), r'$1.234.567');
      expect(fullClp(0), r'$0');
      expect(fullClp(950.4), r'$950');
      expect(fullClp(-12300), r'−$12.300');
    });
  });

  group('financeWidgetSnapshot', () {
    final series = [
      _month(2026, 12, 840000, 120000),
      _month(2026, 1, 2600000, 1900000),
      _month(2026, 2, 2300000, 2100000),
    ];
    // Lunes 30 de noviembre al domingo 6 de diciembre de 2026.
    final days = [
      _day(DateTime(2026, 11, 30), 60000, 10000),
      _day(DateTime(2026, 12, 3), 110000, 50000),
      _day(DateTime(2026, 12, 5), 400000, 15000),
      _day(DateTime(2026, 12, 6), 25000, 0),
    ];

    Map<String, Object?> periodOf(Map<String, Object?> snapshot, String key) =>
        (snapshot['periods']! as List)
            .cast<Map<String, Object?>>()
            .firstWhere((p) => p['key'] == key);

    test('arriba lo que entró en el mes, abajo los meses en orden', () {
      final snapshot = financeWidgetSnapshot(
        series,
        days: days,
        now: DateTime(2026, 12, 6, 16, 42),
      );
      final months = snapshot['months']! as List;
      expect(months.map((m) => (m as Map)['s']), ['E', 'F', 'D']);
      expect((months.first as Map)['i'], 2600000);
      expect(snapshot['v'], 3);
      expect(snapshot['label'], 'Entró en diciembre');
      expect(snapshot['hero'], r'$840.000');
      expect(snapshot['sub'], r'Salió $120.000');
      expect(snapshot['at'], startsWith('2026-12-06T16:42:00'));
      expect(snapshot['day'], '2026-12-06');
      expect(snapshot['week'], '2026-11-30');
      expect(snapshot['described'],
          r'Entró en diciembre $840.000 y salió $120.000.');
    });

    test('el pie trae hoy, la semana y los 12 meses; de partida, 12 meses', () {
      final snapshot = financeWidgetSnapshot(
        series,
        days: days,
        now: DateTime(2026, 12, 6, 16, 42),
      );
      expect(snapshot['period'], 'year');
      expect((snapshot['periods']! as List).map((p) => (p as Map)['key']),
          ['today', 'week', 'year']);

      final today = periodOf(snapshot, 'today');
      expect(today['tab'], 'Hoy');
      expect(today['in'], r'$25.000');
      expect(today['out'], r'$0');
      expect(today['net'], r'+$25.000');

      final week = periodOf(snapshot, 'week');
      expect(week['tab'], 'Semana');
      expect(week['in'], r'$595.000');
      expect(week['out'], r'$75.000');
      expect(week['net'], r'+$520.000');
      expect(week['net_word'], 'Quedó');
      expect(week['in_short'], r'$595 mil');

      final year = periodOf(snapshot, 'year');
      expect(year['tab'], '3 meses');
      expect(year['in'], r'$5.740.000');
      expect(year['in_short'], r'$5,7 M');
      expect(year['out_short'], r'$4,1 M');
      expect(year['net_short'], r'+$1,6 M');
      expect(year['said'], startsWith('3 meses: entró'));
    });

    test('la semana parte el lunes: un domingo de otra semana no cuenta', () {
      final snapshot = financeWidgetSnapshot(
        series,
        days: [
          _day(DateTime(2026, 11, 29), 999000, 0),
          _day(DateTime(2026, 11, 30), 63000, 13000),
        ],
        now: DateTime(2026, 11, 30, 9),
      );
      expect(snapshot['week'], '2026-11-30');
      expect(periodOf(snapshot, 'week')['in'], r'$63.000');
      expect(periodOf(snapshot, 'today')['in'], r'$63.000');
    });

    test('un día sin movimiento queda en \$0, sin signo', () {
      final snapshot = financeWidgetSnapshot(
        series,
        days: [_day(DateTime(2026, 12, 6), 0, 0)],
        now: DateTime(2026, 12, 6, 19),
      );
      final today = periodOf(snapshot, 'today');
      expect(today['in'], r'$0');
      expect(today['net'], r'$0');
      expect(today['net_short'], r'$0');
      expect(today['net_word'], 'Quedó');
    });

    test('sin los días, hoy y la semana van sin cifra', () {
      final snapshot = financeWidgetSnapshot(
        series,
        now: DateTime(2026, 12, 6, 16, 42),
      );
      expect(periodOf(snapshot, 'today')['in'], '—');
      expect(periodOf(snapshot, 'week')['net'], '—');
      expect(periodOf(snapshot, 'week')['said'],
          'Semana: abre el ERP para verlo.');
      expect(periodOf(snapshot, 'year')['in'], r'$5.740.000');
    });

    test('lo que falta se escribe como «Faltó», sin signo', () {
      final snapshot = financeWidgetSnapshot(
        [_month(2026, 4, 1900000, 2010000)],
        now: DateTime(2026, 4, 30),
      );
      expect(snapshot['label'], 'Entró en abril');
      final year = periodOf(snapshot, 'year');
      expect(year['tab'], '1 mes');
      expect(year['net'], r'$110.000');
      expect(year['net_short'], r'$110 mil');
      expect(year['net_word'], 'Faltó');
    });

    test('lo que lee FinanceWidget.kt es lo que arma Dart', () {
      final kotlin = File(
        'android/app/src/main/kotlin/com/vinabike/erp/FinanceWidget.kt',
      ).readAsStringSync();
      final snapshot = jsonDecode(jsonEncode(financeWidgetSnapshot(
        series,
        days: days,
        now: DateTime(2026, 12, 6),
      ))) as Map<String, dynamic>;
      final words = snapshot['words'] as Map<String, dynamic>;
      final month = (snapshot['months'] as List).first as Map<String, dynamic>;
      final period =
          (snapshot['periods'] as List).first as Map<String, dynamic>;
      final keys =
          RegExp(r'opt(?:String|Double|Int|JSONObject|JSONArray)\("([a-z_]+)"')
              .allMatches(kotlin)
              .map((m) => m.group(1)!)
              .toSet();
      expect(
        keys,
        containsAll(['label', 'hero', 'sub', 'periods', 'months', 'day']),
      );
      for (final key in keys) {
        expect(
          snapshot.containsKey(key) ||
              words.containsKey(key) ||
              month.containsKey(key) ||
              period.containsKey(key),
          isTrue,
          reason: 'FinanceWidget.kt lee «$key» y la app no lo manda',
        );
      }
      expect(kotlin, contains('optInt("v") != ${snapshot['v']}'));
      // Las opciones que el widget sabe tocar son las que manda la app.
      for (final key in ['today', 'week', 'year']) {
        expect(kotlin, contains('"$key" to R.id.finance_widget_tab_$key'));
      }
    });
  });

  test('el canal, el manifiesto y el widget calzan', () {
    final activity = File(
      'android/app/src/main/kotlin/com/vinabike/erp/MainActivity.kt',
    ).readAsStringSync();
    expect(activity, contains('"${PlatformFinanceHomeWidget.channelName}"'));
    for (final method in ['"show"', '"canPin"', '"pin"']) {
      expect(activity, contains(method));
    }
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('android:name=".FinanceWidget"'));
    expect(manifest, contains('@xml/finance_widget_info'));
    expect(
      File('android/app/src/main/res/xml/finance_widget_info.xml').existsSync(),
      isTrue,
    );
    // Los colores del widget tienen un solo dueño (values/ y values-night/):
    // el gráfico los lee de ahí, y cada uno tiene su versión oscura.
    final widget = File(
      'android/app/src/main/kotlin/com/vinabike/erp/FinanceWidget.kt',
    ).readAsStringSync();
    expect(widget, isNot(contains('0xFF')));
    // Dibuja con la Barlow que la app ya trae (pubspec.yaml), sin copias.
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final fonts = RegExp(r'"(Barlow-[A-Za-z]+\.ttf)"')
        .allMatches(widget)
        .map((m) => m.group(1)!)
        .toSet();
    expect(fonts, isNotEmpty);
    expect(widget, contains('flutter_assets/assets/fonts/'));
    // La marca de la esquina es la misma imagen de la app, sin copia.
    expect(widget, contains('flutter_assets/assets/images/loading_logo.png'));
    expect(File('assets/images/loading_logo.png').existsSync(), isTrue);
    expect(pubspec, contains('- assets/images/'));
    for (final font in fonts) {
      expect(pubspec, contains('assets/fonts/$font'));
    }
    Set<String> colors(String path) => RegExp(r'<color name="([a-z_0-9]+)"')
        .allMatches(File(path).readAsStringSync())
        .map((m) => m.group(1)!)
        .toSet();
    final light = colors('android/app/src/main/res/values/finance_widget.xml');
    final dark =
        colors('android/app/src/main/res/values-night/finance_widget.xml');
    expect(light, isNotEmpty);
    expect(dark, light);
    // El selector dibujado queda bajo sus opciones: las vistas que se tocan
    // miden 48 y el dibujo centra el selector 24 dp sobre su borde de abajo,
    // con las mismas medidas de values/finance_widget.xml.
    final values = File('android/app/src/main/res/values/finance_widget.xml')
        .readAsStringSync();
    double dimen(String name) => double.parse(
          RegExp('<dimen name="$name">([0-9.]+)dp</dimen>')
              .firstMatch(values)!
              .group(1)!,
        );
    final layout = File('android/app/src/main/res/layout/finance_widget.xml')
        .readAsStringSync();
    for (final name in [
      'finance_widget_tabs_bottom',
      'finance_widget_tab_today',
      'finance_widget_tab_week',
      'finance_widget_tab_year',
    ]) {
      expect(layout, contains('@dimen/$name'));
      expect(widget, contains('R.dimen.$name'));
    }
    expect(layout, contains('android:layout_height="48dp"'));
    expect(widget, contains('footer.tabsBottom - dp(24f)'));
    expect(widget, contains('R.dimen.finance_widget_footer'));
    // Pie: regla, selector de 28 centrado 24 sobre las vistas, y dos filas
    // de cifras (18 + 14) bajo el selector con 6 de aire: tiene que caber.
    final footer = dimen('finance_widget_footer');
    final pillTop = dimen('finance_widget_tabs_bottom') + 24 + 14;
    expect(pillTop + 8, lessThanOrEqualTo(footer));
    expect(dimen('finance_widget_tabs_bottom') + 24 - 14,
        greaterThanOrEqualTo(6 + 18 + 14));
  });

  testWidgets('sin sesión, el widget se vacía', (tester) async {
    final home = _FakeHomeWidget();
    await tester.pumpWidget(
      FinanceHomeWidgetSync(
        homeWidget: home,
        child: const SizedBox.shrink(),
      ),
    );
    await tester.pump(const Duration(seconds: 7));
    expect(home.shown, [null]);
  });
}
