import 'dart:async';
import 'dart:ui' show SemanticsRole;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/models/quick_review_sheet.dart';
import 'package:vinabike_erp/modules/bikeshop/pages/quick_review_page.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_diagnosis_gaps.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_line_save.dart';
import 'package:vinabike_erp/modules/bikeshop/services/quick_review_service.dart';
import 'package:vinabike_erp/shared/routes/route_exit_guard.dart';
import 'package:vinabike_erp/shared/services/unsaved_work.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/real_fonts.dart';

// Tres presupuestos desde la misma hoja, como los manda la base.
Map<String, dynamic> _three(String kind) {
  Map<String, dynamic> service(String id, String name, int price) =>
      {'service_product_id': id, 'service_name': name, 'unit_price': price};
  final tune = service('regular', 'Regulación de frenos', 4000);
  final serve = service('mantener', 'Mantención de freno', 9000);
  final wash = service('limpiar', 'Limpieza de transmisión', 5000);
  final hub = service('maza', 'Mantención de maza', 8000);
  const brake = 'brake:brakes:rear', dirt = 'dirt:cleaning:none';
  const front = 'bearing:hubs:front', tire = 'tire:tires:rear';
  const waits = {'out': true};
  final lines = {
    'essential': {
      brake: tune,
      dirt: {...wash, ...waits},
      front: {...hub, ...waits},
      tire: waits,
    },
    'recommended': {
      brake: tune,
      dirt: wash,
      front: {...hub, ...waits},
      tire: <String, dynamic>{},
    },
    'complete': {
      brake: serve,
      dirt: wash,
      front: hub,
      tire: <String, dynamic>{},
    },
  };
  return {
    'kind': kind,
    'kinds': [
      {'kind': 'essential', 'total': 4000, 'about': false},
      {'kind': 'recommended', 'total': 27000, 'about': true},
      {'kind': 'complete', 'total': 40000, 'about': true},
    ].map((row) => {...row, 'lines': lines[row['kind']]}).toList(),
    'items': [
      {
        'slot': dirt,
        'source': 'sheet',
        'key': 'dirt:cleaning',
        'reason': 'Transmisión sucia',
        'kinds': ['recommended', 'complete'],
        ...lines[kind]![dirt]!,
      },
      {
        'slot': tire,
        'source': 'sheet',
        'key': 'tire:tires',
        'side': 'rear',
        'reason': 'Para cambiar',
        'safety': true,
        'required_part': {'name': 'Neumático', 'search': 'neumatico'},
        'estimate': 18000,
        'kinds': ['recommended', 'complete'],
        ...lines[kind]![tire]!,
      },
      {
        'slot': front,
        'source': 'sheet',
        'key': 'bearing:hubs',
        'side': 'front',
        'reason': 'Gira áspero',
        'kinds': ['complete'],
        ...lines[kind]![front]!,
      },
      {
        'slot': brake,
        'source': 'sheet',
        'key': 'brake:brakes',
        'side': 'rear',
        'reason': 'Frena poco',
        'safety': true,
        'asked': true,
        'kinds': ['essential', 'recommended', 'complete'],
        'works': [
          {'id': 'regular', 'name': 'Regulación de frenos', 'price': 4000},
          {'id': 'mantener', 'name': 'Mantención de freno', 'price': 9000},
        ],
        ...lines[kind]![brake]!,
      },
    ],
  };
}

const _full = ['drive', 'brake', 'wheel', 'tire', 'chain', 'gears', 'shift'];
const _slot = 'cables:shifting:none';

class _Store implements QuickReviewStore {
  _Store({this.keys = _full});
  final List<String> keys;
  QuickReviewSheet saved = QuickReviewSheet({});
  bool linked = false, out = false, sent = false, fail = false;
  bool off = false, chainOpen = false, chooses = false, sayFails = false;
  String? drivetrain, chain;

  /// Lo que la base suma por poner la cadena.
  num? installed;
  int partsRead = 0;
  List<String> covered = const [];
  int passes = 0;

  /// Con cuál abre; nulo con los tres presupuestos apagados.
  String? kind;
  final asked = <(String?, String?, String?, Map<String, String?>?)>[];
  Completer<void>? write, pass;
  final writes = <String>[];
  final backups = <Map<String, dynamic>>[];

  @override
  Future<void> backUp(String key, QuickReviewData seen,
      {required (QuickReviewSheet, DateTime) sent,
      required QuickReviewSheet sheet}) async {
    if (off) throw StateError('Bandeja sin espacio');
    backups.add({'sent': sent.$1.json, 'sheet': sheet.json});
  }

  @override
  Future<QuickReviewData> read(String jobBikeId) async => QuickReviewData({
        'job_id': 'trabajo',
        'job_bike_id': jobBikeId,
        'bike_id': 'bici',
        'bike_name': 'Bianchi XC 270',
        'request': 'Diagnóstico completo',
        'progress': {
          'parts': [
            for (final k in keys) {'key': k}
          ]
        },
        'diagnosis_sheet_data': saved.json,
        'status': off
            ? 'off'
            : sent
                ? 'sent'
                : 'preview',
        'linked': linked,
        'items': [
          if (saved.marks('shift').contains('attention'))
            {
              'slot': _slot,
              'source': 'sheet',
              'key': 'cables:shifting',
              'service_name': 'Regulación del catálogo',
              'unit_price': 4321,
              'reason': 'Cambio trasero desajustado'
            },
          if (chainOpen)
            {
              'slot': 'chain:chain:none',
              'source': 'sheet',
              'key': 'chain:chain',
              'reason': 'Cadena gastada',
              'labor_required': true,
              'required_part': {'name': 'Cadena', 'search': 'cadena'},
              if (installed != null) 'installed': installed,
              if (chain != null) ...{
                'product_id': chain,
                'product_name': _chains[chain]!.name,
                'unit_price': _chains[chain]!.price + (installed ?? 0),
                'stock': _chains[chain]!.stock,
              },
            },
        ],
        'chooses': chooses,
        'covered': covered,
        'removed': [if (out) _slot],
        'lines': {if (linked && !out) _slot: 'linea'},
        if (kind != null) ..._three(kind!),
      });

  @override
  Future<Map<String, dynamic>> save(String key, QuickReviewData seen,
      QuickReviewSheet sheet, DateTime editedAt) async {
    writes.add(key);
    await write?.future;
    if (off) throw StateError('Diagnóstico rápido desactivado');
    if (fail) throw const JobLineSavePendingException();
    if (seen.sheet.json.toString() != saved.json.toString()) {
      throw const JobBikesChangedException();
    }
    saved = sheet;
    return {'diagnosis_sheet_data': sheet.json};
  }

  @override
  Future<QuickReviewData> quote(QuickReviewData seen,
      {String? remove,
      String? restore,
      Map<String, String?>? choose,
      String? kind}) async {
    passes++;
    await pass?.future;
    linked = true;
    out = remove != null;
    asked.add((kind, remove, restore, choose));
    if (kind != null) this.kind = kind;
    if (choose != null) chain = choose['chain:chain:none'];
    return read(seen.jobBikeId);
  }

  @override
  Future<ReviewParts> parts(
      QuickReviewData seen, ReviewProposalItem item) async {
    partsRead++;
    return ReviewParts.fromJson({
      'drivetrain': drivetrain,
      if (drivetrain == null) 'ask': 'drivetrain',
      'options': [
        for (final option in _chains.values)
          {
            'product_id': option.productId,
            'name': option.name,
            'price': option.price,
            'stock': option.stock,
            'offer': drivetrain == '3x7' && option.productId == 'ocho',
          }
      ],
    });
  }

  @override
  Future<void> sayDrivetrain(QuickReviewData seen, String config) async {
    if (sayFails) throw StateError('sin red');
    drivetrain = config;
  }
}

const _chains = {
  'ocho': JobDiagnosisOption(
      productId: 'ocho', name: 'Cadena plateada', price: 9100, stock: 3),
  'nueve': JobDiagnosisOption(
      productId: 'nueve', name: 'Cadena dorada', price: 12000, stock: 1),
};

Finder _by(String key) => find.byKey(ValueKey('quick-$key'));

Future<void> _open(WidgetTester t, _Store store,
    {double width = 1024,
    Brightness brightness = Brightness.light,
    double scale = 1}) async {
  await t.binding.setSurfaceSize(Size(width, 768));
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(MaterialApp(
    theme: AppTheme.resolve(
        preset: AppearancePresets.all.first, brightness: brightness),
    home: MediaQuery(
        data: MediaQueryData(
            size: Size(width, 768), textScaler: TextScaler.linear(scale)),
        child: QuickReviewPage(
            jobBikeId: 'jb', store: store, includeWorkspaceShell: false)),
  ));
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, String key, {bool settle = true}) async {
  final finder = _by(key);
  await t.ensureVisible(finder);
  await t.tap(finder);
  await t.pump();
  if (settle) {
    await t.pump(const Duration(milliseconds: 350));
    await t.pumpAndSettle();
  }
}

void main() {
  for (final width in [1024.0, 1440.0]) {
    testWidgets('Mesón a $width · pestañas, sólo un detalle, flechas y avance',
        (t) async {
      final store = _Store();
      await _open(t, store,
          width: width,
          brightness: width == 1024 ? Brightness.dark : Brightness.light);
      final tabs = find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.role == SemanticsRole.tab);
      expect(tabs, findsNWidgets(_full.length));
      for (final key in _full) {
        final semantic = t.getSemantics(_by('tab-$key')).getSemanticsData();
        expect(semantic.role, SemanticsRole.tab);
        expect(
            semantic.flagsCollection.isSelected.toBoolOrNull(), key == 'drive');
        expect(t.getSize(_by('tab-$key')).height, greaterThanOrEqualTo(48));
        expect(t.widget<Semantics>(_by('tab-$key')).properties.selected,
            key == 'drive');
      }
      expect(t.getTopLeft(_by('tab-brake')).dy,
          greaterThan(t.getTopLeft(_by('tab-drive')).dy));
      expect(t.getTopLeft(find.text('PROPUESTA DEL ERP')).dx,
          greaterThan(t.getTopRight(_by('answer-drive--dry')).dx));
      expect(find.text('Limpia y lubricada'), findsOneWidget);
      expect(find.text('Ambos bien'), findsNothing);
      expect(find.text('Gastados'), findsNothing);
      await _tap(t, 'tab-drive');
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pumpAndSettle();
      expect(t.widget<Semantics>(_by('tab-brake')).properties.selected, isTrue);
      expect(t.widget<Semantics>(_by('tab-brake')).properties.focused, isTrue);
      expect(find.text('Limpia y lubricada'), findsNothing);
      expect(find.text('Ambos bien'), findsOneWidget);
      expect(t.getTopLeft(_by('answer-brake-front-clear')).dy,
          t.getTopLeft(_by('answer-brake-rear-clear')).dy);
      expect(t.getTopRight(_by('answer-brake-front-clear')).dx,
          lessThan(t.getTopLeft(_by('answer-brake-rear-clear')).dx));
      await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await t.pumpAndSettle();
      expect(find.text('Seca'), findsOneWidget);
      await _tap(t, 'answer-drive--dirty');
      expect(find.text('Ambos bien'), findsOneWidget);
      await _tap(t, 'answer-brake-front-clear');
      expect(find.text('Falta trasero'), findsOneWidget);
      expect(find.text('Faltan 6 de 7'), findsOneWidget);
      // Una falla no salta de parte: puede venir otra del mismo freno.
      await _tap(t, 'answer-brake-rear-low_power');
      expect(find.text('Atrás · frena poco'), findsOneWidget);
      expect(find.text('Faltan 5 de 7'), findsOneWidget);
      expect(find.text('Ambos bien'), findsOneWidget);
      await _tap(t, 'answer-brake-rear-rubbing');
      expect(find.text('Atrás · frena poco, roza'), findsOneWidget);
      expect(store.saved.marks('brake', 'rear'), ['low_power', 'rubbing']);
      await _tap(t, 'tab-wheel');
      await _tap(t, 'answer-wheel-front-ok');
      await _tap(t, 'answer-wheel-rear-uneven');
      // Después de la rueda, su neumático.
      expect(find.text('Ambos buenos'), findsOneWidget);
      await _tap(t, 'answer-tire-front-ok');
      await _tap(t, 'answer-tire-rear-worn');
      expect(find.text('Atrás · gastado'), findsOneWidget);
      expect(store.saved.json['rear_wheel'],
          {'spoke_condition': 'uneven', 'tire_condition': 'worn'});
      // Tampoco salta: el mismo neumático puede estar pinchado.
      await _tap(t, 'answer-tire-rear-flat');
      expect(find.text('Atrás · gastado, pinchado'), findsOneWidget);
      expect(store.saved.json['rear_wheel'], {
        'spoke_condition': 'uneven',
        'tire_condition': 'worn',
        'tube_condition': 'flat'
      });
      await _tap(t, 'tab-chain');
      expect(find.text('Menos de 0,50'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('Salta lo ya visto, resumen completo y vuelta a cada parte',
      (t) async {
    final store = _Store()
      ..saved = QuickReviewSheet({})
          .toggle('brake', 'clear', 'both')
          .toggle('wheel', 'ok', 'both')
          .toggle('tire', 'ok', 'both')
          .toggle('chain', 'below')
          .toggle('gears', 'ok');
    await _open(t, store);
    expect(find.text('Faltan 2 de 7'), findsOneWidget);
    await _tap(t, 'answer-drive--ok');
    expect(find.text('Pasan bien'), findsOneWidget);
    await _tap(t, 'answer-shift--smooth');
    for (final key in _full) {
      expect(_by('recap-$key'), findsOneWidget);
    }
    await _tap(t, 'recap-gears');
    expect(find.text('Gastados'), findsOneWidget);
    await _tap(t, 'answer-gears--ok');
    expect(find.text('Falta 1 de 7'), findsOneWidget);
    expect(
        store.saved.json['drivetrain'], isNot(contains('cassette_condition')));
  });

  testWidgets(
      'Teléfono · un lado no cuenta, Ambos bien avanza y Deshacer recupera lo parcial',
      (t) async {
    final store = _Store();
    await _open(t, store, width: 390);
    await _tap(t, 'answer-drive--dry');
    expect(find.text('Ambos bien'), findsOneWidget);
    expect(find.text('Delantero'), findsOneWidget);
    expect(find.text('Trasero'), findsOneWidget);
    expect(find.text('Ambas centradas'), findsNothing);
    await _tap(t, 'answer-brake-front-rubbing');
    expect(find.text('Falta trasero'), findsOneWidget);
    expect(store.saved.json.containsKey('rear_brake'), isFalse);
    await _tap(t, 'answer-brake-both-clear');
    expect(find.text('Ambas centradas'), findsOneWidget);
    expect(store.saved.bothGood('brake'), isTrue);
    await t.ensureVisible(find.text('Deshacer'));
    await t.tap(find.text('Deshacer'));
    await t.pumpAndSettle();
    expect(find.text('Falta trasero'), findsOneWidget);
    expect(store.saved.marks('brake', 'front'), ['rubbing']);
    expect(store.saved.marks('brake', 'rear'), isEmpty);
  });

  testWidgets(
      'Dos partes del pedido puntual caben con letra grande y sólo su maza muestra los dos lados',
      (t) async {
    final store = _Store(keys: ['hub', 'brake']);
    await _open(t, store, width: 1024, scale: 1.5);
    expect(_by('tab-gears'), findsNothing);
    expect(find.text('Ambas giran suave'), findsOneWidget);
    await _tap(t, 'answer-hub-front-play');
    expect(find.text('Falta trasera'), findsOneWidget);
    await _tap(t, 'answer-hub-both-ok');
    expect(find.text('Ambos bien'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets(
      'Guardar lo parcial, conservar el toque posterior y recuperar con la misma llave',
      (t) async {
    final store = _Store()
      ..write = Completer<void>()
      ..fail = true;
    await _open(t, store);
    await _tap(t, 'answer-drive--dirty', settle: false);
    expect(UnsavedWork.any, isTrue);
    await t.pump(const Duration(milliseconds: 330));
    await _tap(t, 'answer-brake-front-clear', settle: false);
    expect(store.writes, hasLength(1));
    store.write!.complete();
    await t.pumpAndSettle();
    expect(find.text('Guardado pendiente'), findsOneWidget);
    expect(find.text('Falta trasero'), findsOneWidget);
    store.fail = false;
    await t.tap(find.text('Reintentar'));
    await t.pumpAndSettle();
    expect(store.writes, hasLength(3));
    expect(store.writes[0], store.writes[1]);
    expect(store.writes[2], isNot(store.writes[0]));
    expect(UnsavedWork.any, isFalse);
    final tab = MechanicJobDiagnosisSheet.fromJson(store.saved.json);
    expect(tab.drivetrain.chainLubricationStatus, 'dirty');
    expect(tab.frontBrake.noSymptoms, isTrue);
    expect(tab.rearBrake.hasMeaningfulData, isFalse);
  });

  testWidgets('Al apagar la revisión, sólo la persona descarta lo rechazado',
      (t) async {
    final store = _Store();
    await _open(t, store);
    store.off = true;
    await _tap(t, 'answer-drive--dirty');
    expect(find.text('Sin guardar'), findsOneWidget);
    expect(find.text('Sucia'), findsOneWidget);
    expect(UnsavedWork.any, isTrue);
    await t.tap(find.text('Usar hoja del taller'));
    await t.pumpAndSettle();
    expect(find.text('Revisión no disponible'), findsOneWidget);
    expect(UnsavedWork.any, isFalse);
    expect(store.writes, hasLength(1));
    expect(store.saved.json, isEmpty);
  });

  testWidgets(
      'Una corrección simultánea de la ficha exige decisión y conserva lo ajeno',
      (t) async {
    final store = _Store();
    await _open(t, store);
    store.saved = QuickReviewSheet({
      'drivetrain': {'notes': 'Revisar soporte'},
      'front_wheel': {'tire_condition': 'ok'}
    });
    await _tap(t, 'answer-drive--dry');
    expect(find.text('La hoja cambió en otro equipo'), findsOneWidget);
    expect(find.text('Seca'), findsOneWidget);
    expect(store.saved.done('drive'), isFalse);
    await t.tap(find.text('Conservar mis marcas'));
    await t.pumpAndSettle();
    expect(store.saved.json, {
      'drivetrain': {
        'notes': 'Revisar soporte',
        'chain_lubrication_status': 'dry'
      },
      'front_wheel': {'tire_condition': 'ok'}
    });
  });

  test(
      'El comando parcial sólo manda la hoja de la bici elegida con la versión leída',
      () {
    final marks = QuickReviewSheet({}).toggle('brake', 'clear', 'front');
    const date = '2026-12-20T12:10:10.123456Z';
    const seen = {
      'diagnosis_sheet_data': <String, dynamic>{},
      'diagnosis_sheet_key': null,
      'diagnosis_sheet_updated_at': date
    };
    final params = jobLineSaveParams(
        jobId: 'job',
        seenLines: null,
        lines: null,
        bikeFacts: const {},
        jobBikes: [
          JobBikeToSave.diagnosis(
              jobBikeId: 'link',
              bikeId: 'bike',
              seen: seen,
              sheet: marks.json,
              editedAt: DateTime.utc(2026, 12, 20, 13)),
        ]);
    final delta = (params['p_job_bikes'] as List).single;
    expect(delta['expected'], seen);
    expect(delta['diagnosis_sheet_data'], {
      'front_brake': {
        'symptom_keys': ['none']
      }
    });
    expect(delta['id'], 'link');
    expect(params['p_lines'], isNull);
    expect(params['p_invoice'], isNot(true));
  });

  testWidgets(
      'Pasar dos veces durante el mismo envío usa un comando, quitar y reponer por respuesta',
      (t) async {
    final store = _Store()..pass = Completer<void>();
    await _open(t, store);
    await _tap(t, 'tab-shift');
    await _tap(t, 'answer-shift--attention');
    expect(find.text('Regulación del catálogo'), findsOneWidget);
    expect(find.textContaining('4.321'), findsOneWidget);
    await t.tap(_by('pass'));
    await t.tap(_by('pass'));
    expect(store.passes, 1);
    store.pass!.complete();
    await t.pumpAndSettle();
    expect(_by('pass'), findsNothing);
    await _tap(t, 'remove-$_slot');
    expect(store.out, isTrue);
    await _tap(t, 'restore-$_slot');
    expect(store.out, isFalse);
    expect(store.passes, 3);
  });

  testWidgets('Enviado sólo muestra la propuesta', (t) async {
    final store = _Store()
      ..sent = true
      ..linked = true
      ..saved = QuickReviewSheet({}).toggle('shift', 'attention');
    await _open(t, store, width: 384);
    expect(find.text('Enviado'), findsOneWidget);
    expect(find.text('Regulación del catálogo'), findsOneWidget);
    expect(_by('pass'), findsNothing);
    expect(_by('remove-$_slot'), findsNothing);
    expect(store.passes, 0);
  });

  testWidgets('Lo que ya está en el trabajo se dice y no se pasa dos veces',
      (t) async {
    final store = _Store()
      ..covered = [_slot]
      ..saved = QuickReviewSheet({}).toggle('shift', 'attention');
    await _open(t, store);
    expect(find.text('En el presupuesto'), findsOneWidget);
    expect(find.textContaining('4.321'), findsNothing);
    expect(_by('pass'), findsNothing);
    expect(_by('open-job'), findsOneWidget);
  });

  for (final width in [1024.0, 1440.0]) {
    testWidgets('A $width el total cae en la columna de los montos', (t) async {
      final store = _Store()
        ..linked = true
        ..chainOpen = true
        ..saved = QuickReviewSheet({}).toggle('shift', 'attention');
      await _open(t, store, width: width);
      final amounts = find.textContaining('4.321');
      expect(amounts, findsNWidgets(2));
      expect(t.getTopRight(amounts.last).dx,
          moreOrLessEquals(t.getTopRight(amounts.first).dx, epsilon: .5));
      expect(find.text('+ 1 por cotizar'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets(
      'Teléfono · la propuesta espera abajo y sube al terminar, sin mover las respuestas',
      (t) async {
    final store = _Store(keys: ['drive', 'shift']);
    await _open(t, store, width: 390);
    expect(find.text('PROPUESTA DEL ERP'), findsNothing);
    await _tap(t, 'section-shift');
    await _tap(t, 'answer-shift--attention');
    expect(find.text('Limpia y lubricada'), findsOneWidget);
    expect(t.getTopLeft(find.text('PROPUESTA DEL ERP')).dy,
        greaterThan(t.getTopLeft(_by('section-shift')).dy));
    await _tap(t, 'answer-drive--ok');
    expect(find.text('Revisión lista'), findsOneWidget);
    expect(t.getTopLeft(find.text('PROPUESTA DEL ERP')).dy,
        lessThan(t.getTopLeft(_by('section-drive')).dy));
    expect(t.takeException(), isNull);
  });

  Future<void> fromOrigin(WidgetTester t, _Store store) async {
    final scope = Object();
    final router = GoRouter(routes: [
      GoRoute(
          path: '/',
          builder: (context, _) => TextButton(
              onPressed: () => openQuickReview(context, 'jb', fromIntake: true),
              child: const Text('Origen'))),
      GoRoute(
          path: '/taller/pegas/revision/:jobBikeId',
          onExit: (_, __) => RouteExitGuard.canExit(scope),
          builder: (_, state) => QuickReviewPage(
              jobBikeId: state.pathParameters['jobBikeId']!,
              exitGuardScope: scope,
              store: store,
              includeWorkspaceShell: false)),
    ]);
    addTearDown(router.dispose);
    await t.pumpWidget(MaterialApp.router(
        routerConfig: router,
        theme: AppTheme.resolve(
            preset: AppearancePresets.all.first,
            brightness: Brightness.light)));
    await t.tap(find.text('Origen'));
    await t.pumpAndSettle();
  }

  testWidgets('Sin internet se puede salir: lo respaldado se envía solo',
      (t) async {
    final store = _Store()..fail = true;
    await fromOrigin(t, store);
    await _tap(t, 'answer-drive--dirty');
    expect(find.text('Guardado pendiente'), findsOneWidget);
    await _tap(t, 'back');
    expect(find.text('Hay marcas sin guardar'), findsNothing);
    expect(find.text('Origen'), findsOneWidget);
  });

  testWidgets(
      'Con el guardado sin respuesta no se espera: lo que sigue queda detrás',
      (t) async {
    final store = _Store()..write = Completer<void>();
    await fromOrigin(t, store);
    await _tap(t, 'answer-drive--dirty', settle: false);
    await t.pump(const Duration(milliseconds: 330));
    expect(store.writes, hasLength(1));
    await _tap(t, 'answer-brake-front-clear', settle: false);
    await _tap(t, 'back', settle: false);
    await t.pump(const Duration(milliseconds: 1300));
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Hay marcas sin guardar'), findsNothing);
    expect(find.text('Origen'), findsOneWidget);
    expect(store.backups.single, {
      'sent': {
        'drivetrain': {'chain_lubrication_status': 'dirty'}
      },
      'sheet': {
        'drivetrain': {'chain_lubrication_status': 'dirty'},
        'front_brake': {
          'symptom_keys': ['none']
        }
      },
    });
    store.write!.complete();
    await t.pumpAndSettle();
    expect(store.writes, hasLength(1));
    expect(UnsavedWork.any, isFalse);
  });

  test('Lo que se respalda detrás espera la hoja que dejará el anterior', () {
    const seen = {
      'diagnosis_sheet_data': <String, dynamic>{},
      'diagnosis_sheet_key': null,
      'diagnosis_sheet_updated_at': null,
      'work_requested': 'Revisar frenos',
    };
    final first = JobBikeToSave.diagnosis(
        jobBikeId: 'link',
        bikeId: 'bike',
        seen: seen,
        sheet: QuickReviewSheet({}).toggle('drive', 'dirty').json,
        editedAt: DateTime.utc(2026, 12, 21, 23, 15));
    final row = first.after(seen);
    expect(row['diagnosis_sheet_data'], {
      'drivetrain': {'chain_lubrication_status': 'dirty'}
    });
    expect(row['diagnosis_sheet_updated_at'], '2026-12-21T23:15:00.000Z');
    expect(row['diagnosis_sheet_key'], isNotNull);
    expect(row['work_requested'], 'Revisar frenos');
  });

  testWidgets('Lo que se perdería al salir se pregunta una sola vez',
      (t) async {
    final store = _Store();
    await fromOrigin(t, store);
    store.off = true;
    await _tap(t, 'answer-drive--dirty');
    expect(find.text('Sin guardar'), findsOneWidget);
    await _tap(t, 'back');
    await t.tap(find.text('Seguir revisando'));
    await t.pumpAndSettle();
    expect(find.text('Sucia'), findsOneWidget);
    await _tap(t, 'back');
    await _tap(t, 'leave');
    expect(find.text('Hay marcas sin guardar'), findsNothing);
    expect(find.text('Origen'), findsOneWidget);
  });

  testWidgets('Abrir el trabajo con marcas sin guardar también pregunta',
      (t) async {
    final store = _Store()
      ..linked = true
      ..saved = QuickReviewSheet({}).toggle('shift', 'attention');
    await _open(t, store);
    store.off = true;
    await _tap(t, 'answer-drive--dirty');
    expect(find.text('Sin guardar'), findsOneWidget);
    await _tap(t, 'open-job');
    expect(find.text('Hay marcas sin guardar'), findsOneWidget);
    await t.tap(find.text('Seguir revisando'));
    await t.pumpAndSettle();
    expect(find.text('Sucia'), findsWidgets);
  });

  testWidgets('Volver antes del guardado conserva la primera marca y el origen',
      (t) async {
    final store = _Store();
    await fromOrigin(t, store);
    await _tap(t, 'answer-drive--ok', settle: false);
    await _tap(t, 'back');
    expect(find.text('Origen'), findsOneWidget);
    expect(store.writes, hasLength(1));
    expect(store.saved.done('drive'), isTrue);
  });

  group('El repuesto que pide la hoja', () {
    testWidgets('con la transmisión anotada, el que calza va a un toque',
        (t) async {
      final store = _Store()
        ..chooses = true
        ..chainOpen = true
        ..drivetrain = '3x7';
      await _open(t, store);
      await t.pumpAndSettle();
      expect(find.text('Cadena plateada'), findsOneWidget);
      expect(find.text('7 piñones · Quedan 3'), findsOneWidget);
      expect(find.text('Cadena dorada'), findsNothing);
      expect(_by('front-3'), findsNothing);

      await t.tap(_by('parts-open'));
      await t.pumpAndSettle();
      expect(find.text('Cadena dorada'), findsOneWidget);
      expect(find.text('Sin confirmar · Queda 1'), findsOneWidget);
      expect(find.text('Transmisión 3×7'), findsOneWidget);
      expect(find.text('Quedan 3'), findsOneWidget);

      await t.tap(_by('choose-ocho'));
      await t.pumpAndSettle();
      expect(store.chain, 'ocho');
      expect(store.linked, isTrue);
      expect(find.text('Cadena plateada'), findsOneWidget);
      expect(find.textContaining('Quedan 3'), findsOneWidget);
      expect(find.text('Presupuesto'), findsWidgets);
      expect(_by('parts-open'), findsNothing);

      // Soltarla la deja otra vez por elegir, no quitada.
      await t.tap(_by('remove-chain:chain:none'));
      await t.pumpAndSettle();
      expect(store.chain, isNull);
      expect(store.out, isFalse);
      expect(find.text('Cambio de cadena'), findsOneWidget);
      expect(_by('choose-ocho'), findsOneWidget);
    });

    for (final width in [1280.0, 390.0]) {
      testWidgets(
          'la opción ya dice el precio con que queda la línea · ${width.toInt()}',
          (t) async {
        final store = _Store()
          ..chooses = true
          ..chainOpen = true
          ..installed = 4000
          ..drivetrain = '3x7';
        await _open(t, store, width: width);
        await t.pumpAndSettle();
        expect(find.text('7 piñones · Quedan 3'), findsOneWidget);
        expect(find.textContaining('Con instalación'), findsOneWidget);
        expect(find.text(r'$13.100'), findsOneWidget);
        await t.ensureVisible(_by('choose-ocho'));
        await t.tap(_by('choose-ocho'));
        await t.pumpAndSettle();
        // La línea y el total.
        expect(find.text(r'$13.100'), findsNWidgets(2));
        expect(
            find.textContaining('Quedan 3 · Con instalación'), findsOneWidget);
      });
    }

    test('cada presupuesto dice si el precio lleva la instalación', () {
      const slot = 'pads:brakes:front';
      final data = QuickReviewData({
        'kind': 'recommended',
        'kinds': [
          for (final (kind, line) in [
            ('recommended', {'estimate': 12000, 'installed': 4000}),
            ('complete', {'estimate': 8000}),
          ])
            {
              'kind': kind,
              'total': line['estimate'],
              'lines': {slot: line},
            },
        ],
        'items': [
          {
            'slot': slot,
            'source': 'sheet',
            'key': 'pads:brakes',
            'side': 'front',
            'reason': 'Gastadas',
            'required_part': {'name': 'Pastillas de freno'},
            'estimate': 12000,
            'installed': 4000,
            'kinds': ['recommended', 'complete'],
          },
        ],
      });
      final (alone, serviced) = (
        data.itemsFor('recommended').single,
        data.itemsFor('complete').single,
      );
      expect((alone.estimate, alone.installed), (12000, 4000));
      expect(alone.detail, 'Gastadas · Con instalación');
      expect((serviced.estimate, serviced.installed), (8000, 0));
      expect(serviced.detail, 'Gastadas');
    });

    testWidgets('sin la transmisión, se anota ahí mismo', (t) async {
      final store = _Store()
        ..chooses = true
        ..chainOpen = true;
      await _open(t, store, width: 390);
      await t.pumpAndSettle();
      expect(find.text('Cadena plateada'), findsNothing);
      await t.ensureVisible(_by('front-3'));
      await t.tap(_by('front-3'));
      await t.pumpAndSettle();
      expect(store.drivetrain, isNull);
      await t.tap(_by('rear-7'));
      await t.pumpAndSettle();
      expect(store.drivetrain, '3x7');
      expect(store.partsRead, 2);
      expect(_by('front-3'), findsNothing);
      expect(find.text('7 piñones · Quedan 3'), findsOneWidget);
    });

    testWidgets('si no se guardó, lo dice y se puede repetir', (t) async {
      final store = _Store()
        ..chooses = true
        ..chainOpen = true
        ..sayFails = true;
      await _open(t, store);
      await t.pumpAndSettle();
      await t.tap(_by('front-1'));
      await t.tap(_by('rear-1'));
      await t.pumpAndSettle();
      expect(find.text('Transmisión sin guardar'), findsOneWidget);
      store.sayFails = false;
      await t.tap(_by('rear-1'));
      await t.pumpAndSettle();
      expect(store.drivetrain, 'singlespeed');
    });

    testWidgets('apagado, queda por cotizar como siempre', (t) async {
      await _open(t, _Store()..chainOpen = true);
      await t.pumpAndSettle();
      expect(find.text('Por cotizar'), findsOneWidget);
      expect(find.textContaining('Repuesto y mano de obra'), findsOneWidget);
      expect(_by('parts-open'), findsNothing);
    });

    testWidgets('en el teléfono con letra grande nada se corta', (t) async {
      // La letra de las pruebas es cuadrada: hace cada palabra el doble de ancha.
      await loadRealFonts();
      for (final brightness in Brightness.values) {
        final store = _Store()
          ..chooses = true
          ..chainOpen = true;
        await _open(t, store, width: 384, scale: 1.6, brightness: brightness);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        for (final key in ['front-1', 'rear-12', 'parts-open']) {
          expect(t.getSize(_by(key)).height, greaterThanOrEqualTo(48));
        }
      }
    });
  });

  group('Tres presupuestos desde la misma hoja', () {
    List<double> tops(WidgetTester t, List<String> texts) => [
          for (final text in texts) t.getTopLeft(find.text(text).first).dy,
        ];
    Finder kind(String key) => find.byKey(ValueKey('quote-kind-$key'));

    testWidgets('se miran sin escribir y se pasa el elegido', (t) async {
      final store = _Store()..kind = 'essential';
      await _open(t, store);
      await t.pumpAndSettle();
      expect(find.text(r'$4.000'), findsNWidgets(2));
      expect(find.text(r'≈ $27.000'), findsOneWidget);
      final order = tops(t, [
        'Regulación de freno trasero',
        'Limpieza de transmisión',
        'Neumático · atrás',
        'Puede esperar',
        'Mantención de maza delantera',
      ]);
      expect(order, [...order]..sort());
      expect(find.text('Frena poco · Lo pidió'), findsOneWidget);
      // Dejar para después algo peligroso se ve antes de decidir.
      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);

      await t.tap(kind('complete'));
      await t.pumpAndSettle();
      expect(find.text('Mantención de freno trasero'), findsOneWidget);
      expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
      expect(store.passes, 0);

      await _tap(t, 'pass');
      expect(store.asked.single.$1, 'complete');
      expect(store.linked, isTrue);
    });

    testWidgets('en el borrador se cambia, se agrega y se hace menos',
        (t) async {
      final store = _Store()
        ..kind = 'essential'
        ..linked = true;
      await _open(t, store);
      await t.pumpAndSettle();
      await t.tap(kind('recommended'));
      await t.pumpAndSettle();
      expect(store.asked.last, ('recommended', null, null, null));
      expect(find.text('Limpieza de transmisión'), findsOneWidget);

      await _tap(t, 'restore-bearing:hubs:front');
      expect(store.asked.last, (null, null, 'bearing:hubs:front', null));
      await _tap(t, 'remove-dirt:cleaning:none');
      expect(store.asked.last, (null, 'dirt:cleaning:none', null, null));

      const work = ValueKey('quick-work-brake:brakes:rear');
      expect(t.getSize(find.byKey(work)).height, greaterThanOrEqualTo(48));
      await _tap(t, 'work-brake:brakes:rear');
      expect(find.text('Mantención de freno'), findsOneWidget);
      await t.tap(find.text('Mantención de freno'));
      await t.pumpAndSettle();
      expect(store.asked.last.$4, {'brake:brakes:rear': 'mantener'});
    });

    testWidgets('el lector dice cuál está elegido y cuánto suma', (t) async {
      final handle = t.ensureSemantics();
      await _open(t, _Store()..kind = 'recommended');
      await t.pumpAndSettle();
      expect(
          t.getSemantics(kind('recommended')),
          containsSemantics(
              label: 'Recomendado · ≈ \$27.000',
              isButton: true,
              isSelected: true,
              hasTapAction: true,
              isInMutuallyExclusiveGroup: true));
      handle.dispose();
    });

    testWidgets('con letra grande caben los tres montos', (t) async {
      await loadRealFonts();
      for (final brightness in Brightness.values) {
        await _open(t, _Store()..kind = 'recommended',
            width: 384, scale: 1.6, brightness: brightness);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        for (final key in ['essential', 'recommended', 'complete']) {
          expect(t.getSize(kind(key)).height, greaterThanOrEqualTo(48));
        }
      }
    });

    testWidgets('apagados, la propuesta es la de siempre', (t) async {
      await _open(
          t,
          _Store()
            ..saved = QuickReviewSheet({
              'drivetrain': {'rear_derailleur_condition': 'attention'}
            }));
      await t.pumpAndSettle();
      expect(kind('essential'), findsNothing);
      expect(find.text('Puede esperar'), findsNothing);
      expect(find.text('Regulación del catálogo'), findsOneWidget);
    });
  });
}
