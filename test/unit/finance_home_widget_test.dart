import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/accounting/home_widget/finance_home_widget.dart';
import 'package:vinabike_erp/shared/services/notification_service.dart';

class _FakeHomeWidget implements FinanceHomeWidget {
  _FakeHomeWidget({this.linkedTo});

  String? linkedTo;
  final did = <String>[];

  @override
  Future<bool> isLinked(String user) async => linkedTo == user;

  @override
  Future<void> connect({required String user, required String key}) async {
    linkedTo = user;
    did.add('connect $user $key');
  }

  @override
  Future<void> look() async => did.add('look');

  @override
  Future<void> disconnect() async {
    linkedTo = null;
    did.add('disconnect');
  }

  @override
  Future<bool> canPin() async => false;

  @override
  Future<bool> pin() async => false;
}

String _kotlin(String file) =>
    File('android/app/src/main/kotlin/com/vinabike/erp/$file')
        .readAsStringSync();

String _sql(String file) =>
    File('supabase/migrations/$file').readAsStringSync();

final _snapshotSql =
    _sql('20261223500000_the_phone_widget_looks_by_itself.sql');

/// La lectura de hoy: las cifras con su marca, o sólo la hora.
final _readSql = _sql('20261231370000_the_widget_asks_if_something_moved.sql');

void main() {
  test('lo que lee FinanceWidget.kt es lo que arma el servidor', () {
    final kotlin = _kotlin('FinanceWidget.kt');
    final keys =
        RegExp(r'opt(?:String|Double|Int|JSONObject|JSONArray)\("([a-z_]+)"')
            .allMatches(kotlin)
            .map((m) => m.group(1)!)
            .toSet();
    expect(
      keys,
      containsAll(['label', 'hero', 'sub', 'periods', 'months', 'day', 'zone']),
    );
    for (final key in keys) {
      expect('$_snapshotSql$_readSql', contains("'$key', "),
          reason: 'FinanceWidget.kt lee «$key» y el servidor no lo manda');
    }
    expect(kotlin, contains('optInt("v") != 3'));
    expect(_snapshotSql, contains("'v', 3,"));
    // Las opciones que el widget sabe tocar son las que manda el servidor.
    for (final key in ['today', 'week', 'year']) {
      expect(kotlin, contains('"$key" to R.id.finance_widget_tab_$key'));
      expect(
          _snapshotSql, contains("finance_widget_period_internal_v1('$key', "));
    }
  });

  test('el widget mira solo: con la app cerrada, con su propia llave', () {
    final feed = _kotlin('FinanceWidgetFeed.kt');
    expect(feed, contains('"finance_widget_read_v1"'));
    // La sesión de la app no se lee ni se renueva desde acá: la cerraría.
    expect(feed, isNot(contains('refresh_token')));
    expect(feed, isNot(contains('FlutterSharedPreferences')));
    // Con otra llave pública de la app se conecta de nuevo: la que guardó al
    // conectarse puede haber dejado de servir (2026-12-24).
    expect(feed, contains('it.user == user && it.apiKey == apiKey'));
    final widget = _kotlin('FinanceWidget.kt');
    // No despierta el teléfono, pero mira apenas se enciende.
    expect(widget, contains('AlarmManager.ELAPSED_REALTIME,'));
    expect(widget, isNot(contains('_WAKEUP')));
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    final ping = manifest.substring(
      manifest.indexOf('android:name=".FinanceWidgetPing"'),
    );
    expect(ping, contains('com.google.android.c2dm.permission.SEND'));
    // El aviso del servidor es el que esperan el teléfono y la app.
    final push = File(
      'supabase/functions/push-notification/finance_widget_push.ts',
    ).readAsStringSync();
    expect(push, contains('data: { kind: "finance_widget" }'));
    expect(feed, contains('getStringExtra("kind") != "finance_widget"'));
    expect(isFinanceWidgetSignal({'kind': 'finance_widget'}), isTrue);
    expect(isFinanceWidgetSignal({'kind': 'conversation_read'}), isFalse);
    expect(isFinanceWidgetSignal(const {}), isFalse);
  });

  test('casi en vivo: pregunta si cambió algo, y sólo cuando se ve', () {
    final feed = _kotlin('FinanceWidgetFeed.kt');
    final widget = _kotlin('FinanceWidget.kt');
    // Cada minuto con la pantalla prendida; Android suelta la que se venció
    // apenas se prende (dueño, 2026-12-30: «casi en vivo»).
    expect(widget, contains('LOOK_EVERY_MS = 60 * 1_000L'));
    expect(widget, contains('ACTION_LOOK -> if (isScreenOn(context))'));
    expect(widget, contains('isInteractive'));
    // Pregunta con la marca de lo que muestra, y el servidor contesta la hora
    // sin rehacer los 12 meses.
    expect(feed, contains('put("p_mark", mark)'));
    expect(_readSql, contains('p_mark text default null'));
    expect(feed, contains('optBoolean("same")'));
    expect(_readSql, contains("'same', true"));
    expect(_readSql, contains("jsonb_build_object('mark', v_mark)"));
    // Toda tabla de donde salen las cifras avisa y entra en la marca.
    for (final table in [
      'sales_payments',
      'purchase_payments',
      'supplier_advances',
      'expense_payments',
      'expenses',
      'employee_advances',
    ]) {
      expect(_readSql, contains('from public.$table where tenant_id'));
      expect(
        '$_snapshotSql$_readSql',
        contains('delete on public.$table\n'),
      );
    }
  });

  test('el canal, el manifiesto y el widget calzan', () {
    final activity = File(
      'android/app/src/main/kotlin/com/vinabike/erp/MainActivity.kt',
    ).readAsStringSync();
    expect(activity, contains('"${PlatformFinanceHomeWidget.channelName}"'));
    for (final method in [
      '"isLinked"',
      '"connect"',
      '"look"',
      '"disconnect"',
      '"canPin"',
      '"pin"',
    ]) {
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

  Future<_FakeHomeWidget> open(
    WidgetTester tester, {
    String? user,
    String? linkedTo,
    Future<String> Function()? requestKey,
  }) async {
    final home = _FakeHomeWidget(linkedTo: linkedTo);
    await tester.pumpWidget(
      FinanceHomeWidgetSync(
        homeWidget: home,
        signedInUser: () => user,
        requestKey: requestKey ?? () async => 'llave',
        child: const SizedBox.shrink(),
      ),
    );
    await tester.pump(const Duration(seconds: 7));
    return home;
  }

  testWidgets('sin sesión, el widget se vacía', (tester) async {
    final home = await open(tester, linkedTo: 'ana');
    expect(home.did, ['disconnect']);
  });

  testWidgets('la primera vez recibe su llave; después sólo mira',
      (tester) async {
    final home = await open(tester, user: 'ana');
    expect(home.did, ['connect ana llave']);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 2));
    expect(home.did, ['connect ana llave', 'look']);
  });

  testWidgets('otra persona en el mismo teléfono recibe la suya',
      (tester) async {
    final home = await open(tester, user: 'luis', linkedTo: 'ana');
    expect(home.did, ['connect luis llave']);
  });

  testWidgets('quien no ve la contabilidad no recibe llave', (tester) async {
    final home = await open(
      tester,
      user: 'ana',
      requestKey: () async =>
          throw const PostgrestException(message: 'denied', code: '42501'),
    );
    expect(home.did, ['disconnect']);
  });

  testWidgets('sin conexión no se le quita la llave que ya tiene',
      (tester) async {
    final home = await open(
      tester,
      user: 'ana',
      requestKey: () async => throw Exception('sin señal'),
    );
    expect(home.did, isEmpty);
  });
}
