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

  group('financeWidgetSnapshot', () {
    final series = [
      _month(2026, 12, 840000, 120000),
      _month(2026, 1, 2600000, 1900000),
      _month(2026, 2, 2300000, 2100000),
    ];

    test('arriba el mes en curso, abajo los meses en orden', () {
      final snapshot = financeWidgetSnapshot(
        series,
        now: DateTime(2026, 12, 6, 16, 42),
      );
      final months = snapshot['months']! as List;
      expect(months.map((m) => (m as Map)['s']), ['E', 'F', 'D']);
      expect((months.first as Map)['i'], 2600000);
      expect(snapshot['v'], 2);
      expect(snapshot['label'], 'Diciembre');
      expect(snapshot['net_text'], r'+$720 mil');
      expect(snapshot['sub'], r'Entró $840 mil · Salió $120 mil');
      expect(snapshot['year_label'], 'Últimos 3 meses');
      expect(snapshot['year'], [
        {'v': r'$5,7 M', 'l': 'Entró'},
        {'v': r'$4,1 M', 'l': 'Salió'},
        {'v': r'+$1,6 M', 'l': 'Quedó'},
      ]);
      expect(snapshot['at'], startsWith('2026-12-06T16:42:00'));
      expect(snapshot['described'], startsWith('Diciembre: entró'));
    });

    test('un mes y un año con pérdida se escriben con su signo', () {
      final snapshot = financeWidgetSnapshot(
        [_month(2026, 4, 1900000, 2010000)],
        now: DateTime(2026, 4, 30),
      );
      expect(snapshot['label'], 'Abril');
      expect(snapshot['net_text'], r'−$110 mil');
      expect(
          (snapshot['year']! as List).last, {'v': r'$110 mil', 'l': 'Faltó'});
    });

    test('lo que lee FinanceWidget.kt es lo que arma Dart', () {
      final kotlin = File(
        'android/app/src/main/kotlin/com/vinabike/erp/FinanceWidget.kt',
      ).readAsStringSync();
      final snapshot = jsonDecode(jsonEncode(financeWidgetSnapshot(
        series,
        now: DateTime(2026, 12, 6),
      ))) as Map<String, dynamic>;
      final words = snapshot['words'] as Map<String, dynamic>;
      final month = (snapshot['months'] as List).first as Map<String, dynamic>;
      final figure = (snapshot['year'] as List).first as Map<String, dynamic>;
      final keys =
          RegExp(r'opt(?:String|Double|Int|JSONObject|JSONArray)\("([a-z_]+)"')
              .allMatches(kotlin)
              .map((m) => m.group(1)!)
              .toSet();
      expect(keys, containsAll(['label', 'net_text', 'sub', 'year', 'months']));
      for (final key in keys) {
        expect(
          snapshot.containsKey(key) ||
              words.containsKey(key) ||
              month.containsKey(key) ||
              figure.containsKey(key),
          isTrue,
          reason: 'FinanceWidget.kt lee «$key» y la app no lo manda',
        );
      }
      expect(kotlin, contains('optInt("v") != ${snapshot['v']}'));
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
