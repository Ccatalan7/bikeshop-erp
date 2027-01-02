import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bike_fit_board.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_spec_draft.dart'
    show BikeSpecOption;
import 'package:vinabike_erp/modules/bikeshop/widgets/bike_fit_tab.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

Map<String, dynamic> _part(String family, String name, String system,
        {String? side,
        String? takes,
        int matches = 0,
        int inStock = 0,
        List<String> missing = const []}) =>
    {
      'family': family,
      'name': name,
      'system': system,
      if (side != null) 'side': side,
      if (takes != null) 'takes': takes,
      'matches': matches,
      'in_stock': inStock,
      if (missing.isNotEmpty) 'missing': missing,
    };

final _board = {
  'parts': [
    _part('tube', 'Cámara', 'wheels',
        takes: 'Aro 29 o 700C (622) · 50 a 60 mm · Auto', matches: 12),
    _part('hub', 'Maza', 'wheels',
        side: 'rear', takes: '32 hoyos · HG', matches: 7),
    _part('bottom_bracket', 'Motor', 'bottom_bracket',
        takes: '73 mm · Cuadrado JIS',
        matches: 4,
        inStock: 3,
        missing: ['Caja del motor', 'Largo del eje']),
    _part('rotor', 'Disco de freno', 'brakes',
        side: 'front', takes: '160 mm', matches: 2, inStock: 1),
    _part('brake_pad', 'Pastillas o patines', 'brakes',
        missing: ['Forma de la pastilla']),
  ],
};

Map<String, dynamic> _motor(String id, String name, int stock, String length,
        {int used = 0, String verdict = 'matches'}) =>
    {
      'product_id': id,
      'name': name,
      'price': 18000,
      'stock': stock,
      'used': used,
      'verdict': verdict,
      'marks': [
        {
          'label': 'Caja del motor',
          'says': 'missing',
          'who': 'bike',
          'has': 'Caja BSA'
        },
        {'label': 'Ancho de la caja', 'says': 'yes'},
        {
          'label': 'Largo del eje',
          'says': 'missing',
          'who': 'bike',
          'has': length
        },
      ],
    };

final _families = {
  'bottom_bracket': {
    'parts': [
      {
        ..._part('bottom_bracket', 'Motor', 'bottom_bracket',
            takes: '73 mm · Cuadrado JIS',
            matches: 4,
            inStock: 3,
            missing: ['Caja del motor', 'Largo del eje']),
        'missing_facts': [
          {
            'label': 'Caja del motor',
            'keys': ['bottomBracketFamily']
          },
          {
            'label': 'Largo del eje',
            'keys': ['spindleLengthMm']
          },
        ],
        'knows': [
          {'label': 'Ancho de la caja', 'says': '73 mm', 'from': 'Modelo'},
          {
            'label': 'Eje de las bielas',
            'says': 'Cuadrado JIS',
            'from': 'Lo que lleva',
            'job': 'PG-09001'
          },
        ],
        'products': [
          _motor('m1', 'Motor sellado 73 x 122,5', 1, '122,5 mm', used: 1),
          _motor('m2', 'Motor sellado 73 x 127,5', 1, '127,5 mm'),
          _motor('m3', 'Motor sellado 73 x 118', 2, '118 mm'),
          _motor('m4', 'Motor sellado 73 x 113', 0, '113 mm'),
          _motor('m5', 'Motor sin largo', 0, '110 mm', verdict: 'unknown'),
        ],
      },
    ],
  },
  'tube': {
    'parts': [
      {
        ..._part('tube', 'Cámara', 'wheels',
            takes: 'Aro 29 o 700C (622) · 50 a 60 mm · Auto', matches: 12),
        'products': [
          for (var i = 0; i < 15; i++)
            {
              'product_id': 't$i',
              'name': 'Cámara 29 número $i',
              'price': 7000,
              'stock': 0,
              'verdict': 'matches',
              'marks': [
                if (i == 1)
                  {'label': 'Válvula', 'says': 'with', 'has': 'Francesa'}
                else
                  {'label': 'Válvula', 'says': 'yes'},
              ],
            },
        ],
      },
    ],
  },
};

class _Host {
  final asked = <String?>[];
  final opened = <String>[];
  final noted = <String>[];
  bool fail = false;

  Future<BikeFitBoard> load({String? family}) async {
    asked.add(family);
    if (fail) throw StateError('sin red');
    return BikeFitBoard.fromJson(Map<String, dynamic>.from(
        family == null ? _board : _families[family] ?? {'parts': const []}));
  }

  Future<void> pump(WidgetTester tester, Size size,
      {Brightness brightness = Brightness.light,
      double letters = 1,
      int version = 1}) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.resolve(
          preset: AppearancePresets.pacific, brightness: brightness),
      home: MediaQuery(
        data:
            MediaQueryData(size: size, textScaler: TextScaler.linear(letters)),
        child: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: BikeFitTab(
              width: size.width - 32,
              load: load,
              onOpenProduct: opened.add,
              version: version,
              optionsFor: (keys) => [
                if (keys.first == 'spindleLengthMm')
                  for (final length in ['118', '122.5'])
                    BikeSpecOption(length, '$length mm'),
              ],
              onNote: (keys, value) async => noted.add('$keys $value'),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }
}

Finder _row(String key) => find.byKey(ValueKey('bike-fit-part-$key'));
Finder _product(String id) => find.byKey(ValueKey('bike-fit-product-$id'));

String _under(WidgetTester tester, String id) => tester
    .widgetList<Text>(
        find.descendant(of: _product(id), matching: find.byType(Text)))
    .map((text) => text.data ?? text.textSpan?.toPlainText() ?? '')
    .join(' | ');

void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
  });

  testWidgets('abre la primera pieza que hay y dice en qué se diferencian',
      (tester) async {
    final host = _Host();
    await host.pump(tester, const Size(1040, 900));

    expect(host.asked, [null, 'bottom_bracket']);
    expect(find.text('Maza trasera'), findsOneWidget);
    expect(find.text('Disco de freno delantero'), findsOneWidget);
    expect(find.text('Lo que lleva · PG-09001'), findsOneWidget);
    expect(find.text('Falta'), findsNWidgets(2));
    expect(find.byKey(const ValueKey('bike-fit-note-spindleLengthMm')),
        findsOneWidget);
    // Sólo los que hay, con el largo de cada uno. Lo que dicen todos sobra.
    expect(_product('m4'), findsNothing);
    expect(_under(tester, 'm1'), contains('Largo del eje 122,5 mm'));
    expect(_under(tester, 'm1'), contains('1 trabajo al año'));
    expect(_under(tester, 'm1'), isNot(contains('Caja BSA')));
    await captureFrame('repuestos-bici-computador-light');

    await tester.tap(find.text('Todos 5'));
    await tester.pumpAndSettle();
    expect(_product('m4'), findsOneWidget);
    expect(find.text('Por confirmar'), findsOneWidget);

    await tester.tap(_product('m2'));
    expect(host.opened, ['m2']);
  });

  testWidgets('lo que falta se elige ahí mismo y la pieza sigue abierta',
      (tester) async {
    final host = _Host();
    await host.pump(tester, const Size(384, 1200));
    await tester.tap(_row('bottom_bracket/'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
        of: find.byKey(const ValueKey('bike-fit-note-spindleLengthMm')),
        matching: find.text('Falta')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('118 mm').last);
    await tester.pumpAndSettle();
    expect(host.noted, ['[spindleLengthMm] 118']);

    // La ficha cambió: se vuelve a leer, sin cerrar lo que estaba abierto.
    await host.pump(tester, const Size(384, 1200), version: 2);
    expect(host.asked, [null, 'bottom_bracket', null, 'bottom_bracket']);
    expect(_product('m1'), findsOneWidget);
  });

  testWidgets('en el teléfono se abre en la misma fila y se vuelve a cerrar',
      (tester) async {
    final host = _Host();
    await host.pump(tester, const Size(384, 900));
    expect(host.asked, [null]);

    await tester.tap(_row('bottom_bracket/'));
    await tester.pumpAndSettle();
    expect(_product('m1'), findsOneWidget);
    expect(tester.getTopLeft(_product('m1')).dy,
        greaterThan(tester.getBottomLeft(_row('bottom_bracket/')).dy));
    await captureFrame('repuestos-bici-telefono-light');

    await tester.tap(_row('bottom_bracket/'));
    await tester.pumpAndSettle();
    expect(_product('m1'), findsNothing);
    // Ya se leyó: abrirla otra vez no vuelve a preguntar.
    await tester.tap(_row('bottom_bracket/'));
    await tester.pumpAndSettle();
    expect(host.asked, [null, 'bottom_bracket']);
  });

  testWidgets('lo que falta medir queda al final, con su nombre a la vista',
      (tester) async {
    final host = _Host();
    await host.pump(tester, const Size(384, 900));
    expect(find.text('Pastillas o patines'), findsOneWidget);
    expect(_row('brake_pad/'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('bike-fit-missing')));
    await tester.pumpAndSettle();
    expect(_row('brake_pad/'), findsOneWidget);
    expect(find.text('Falta forma de la pastilla'), findsOneWidget);
  });

  testWidgets('sin ninguno en stock muestra todos, de a doce', (tester) async {
    final host = _Host();
    await host.pump(tester, const Size(384, 2400));
    await tester.tap(_row('tube/'));
    await tester.pumpAndSettle();
    expect(find.text('En stock 0'), findsNothing);
    expect(_under(tester, 't1'), contains('Válvula Francesa, con reductor'));
    expect(_product('t12'), findsNothing);
    await tester.tap(find.text('Ver 3 más'));
    await tester.pumpAndSettle();
    expect(_product('t14'), findsOneWidget);
  });

  testWidgets('si no se pudo leer, se reintenta ahí mismo', (tester) async {
    final host = _Host()..fail = true;
    await host.pump(tester, const Size(384, 900));
    expect(find.text('No se pudieron leer los repuestos'), findsOneWidget);
    host.fail = false;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(_row('tube/'), findsOneWidget);
  });

  for (final (name, size, brightness, letters) in [
    ('computador-dark', const Size(1040, 900), Brightness.dark, 1.0),
    ('telefono-dark', const Size(384, 900), Brightness.dark, 1.0),
    ('letra-grande', const Size(384, 1400), Brightness.light, 1.8),
  ]) {
    testWidgets('cabe: $name', (tester) async {
      final host = _Host();
      await host.pump(tester, size, brightness: brightness, letters: letters);
      if (size.width < 600) {
        await tester.tap(_row('bottom_bracket/'));
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
      await captureFrame('repuestos-bici-$name');
    });
  }
}
