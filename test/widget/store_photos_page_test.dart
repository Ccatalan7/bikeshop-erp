import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:vinabike_erp/modules/ai_assistant/widgets/ai_row_button.dart';
import 'package:vinabike_erp/modules/inventory/models/store_photos.dart';
import 'package:vinabike_erp/modules/inventory/pages/store_photos_page.dart';
import 'package:vinabike_erp/modules/inventory/services/store_photo_studio.dart';
import 'package:vinabike_erp/modules/inventory/services/store_photos_controller.dart';
import 'package:vinabike_erp/modules/inventory/services/store_photos_service.dart';
import 'package:vinabike_erp/modules/inventory/widgets/store_photo_review.dart';
import 'package:vinabike_erp/modules/inventory/widgets/store_photos_view.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/phone_frame.dart' show ScanCode;
import 'package:vinabike_erp/shared/widgets/vb_button.dart';

import '../support/fake_store_photos_service.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// Inventario › Fotos para la tienda (20261231610000). Todo inventado.
void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
  });

  late FakeStorePhotosService service;
  late StorePhotosController controller;

  /// Una lámina de un color: basta para saber cuál se eligió.
  Uint8List flat(int r, int g, int b) => img.encodeJpg(
      img.Image(width: 60, height: 60)..clear(img.ColorRgb8(r, g, b)));
  final shot = flat(90, 90, 200);
  final plain = flat(120, 90, 60), clean = flat(240, 240, 240);
  var picks = 0;

  setUp(() {
    picks = 0;
    StorePhotosService.debugPick = () async {
      picks++;
      return shot;
    };
    StorePhotoStudio.debugDevelop =
        (photo) async => (plain: plain, clean: clean);
  });
  tearDown(() {
    StorePhotosService.debugPick = null;
    StorePhotoStudio.debugDevelop = null;
  });

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(384, 832),
    Brightness brightness = Brightness.light,
    double textScale = 1,
    FakeStorePhotosService? fake,
    TargetPlatform platform = TargetPlatform.android,
  }) async {
    debugDefaultTargetPlatformOverride = platform;
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    service = fake ?? FakeStorePhotosService();
    controller = StorePhotosController(service: service);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.resolve(
          preset: AppearancePresets.vinabike,
          brightness: brightness,
        ),
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: StorePhotosPage(
              controller: controller, includeWorkspaceShell: false),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// El sistema se devuelve antes de que la prueba termine: Flutter lo exige.
  void check(String name, Future<void> Function(WidgetTester tester) body) =>
      testWidgets(name, (tester) async {
        try {
          await body(tester);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });

  Finder row(String id) => find.byKey(ValueKey('store-photo-$id'));
  Finder inRow(String id, String text) =>
      find.descendant(of: row(id), matching: find.text(text));
  Finder slot(String id) =>
      find.descendant(of: row(id), matching: find.byType(PhotoSlot));
  final use = find.byKey(const ValueKey('store-photo-use'));
  final again = find.byKey(const ValueKey('store-photo-again'));

  Future<void> take(WidgetTester tester, String id) async {
    await tester.ensureVisible(slot(id));
    await tester.tap(slot(id));
    await tester.pumpAndSettle();
  }

  Uint8List onStage(WidgetTester tester) => (tester
          .widget<StorePhotoStage>(
              find.byKey(const ValueKey('store-photo-stage')))
          .image as MemoryImage)
      .bytes;

  check('las que tocan, con lo que ayuda a encontrarlas', (tester) async {
    await pump(tester);
    expect(find.text('Sobre una hoja blanca'), findsOneWidget);
    expect(find.text('0 de 3'), findsOneWidget);
    expect(inRow('camara', 'Foto'), findsOneWidget);
    expect(inRow('camara', '3 en bodega · 25247'), findsOneWidget);
    expect(inRow('maza', 'No está'), findsOneWidget);
    expect(row('motor'), findsNothing);
    expect(find.byType(ScanCode), findsNothing,
        reason: 'un teléfono ya tiene la cámara');
    expect(find.text('El local'), findsNothing,
        reason: 'al equipo no se le piden');
  });

  check('se saca, se mira como en la tienda y queda puesta', (tester) async {
    await pump(tester);
    await take(tester, 'camara');
    expect(find.text('Así queda en la tienda'), findsOneWidget);
    expect(
        find.text(r'$ 5.500').evaluate().isNotEmpty ||
            find.textContaining('5.500').evaluate().isNotEmpty,
        isTrue);
    expect(onStage(tester), clean, reason: 'parte con el fondo blanco');
    await tester.tap(find.text('Como salió'));
    await tester.pumpAndSettle();
    expect(onStage(tester), plain);
    await tester.tap(find.text('Fondo blanco'));
    await tester.pumpAndSettle();

    service.uploading = Completer();
    await tester.tap(use);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(inRow('camara', 'Subiendo'), findsOneWidget);
    // Mientras sube se puede sacar la otra.
    expect(tester.widget<PhotoSlot>(slot('volante')).onTap, isNotNull);
    service.uploading!.complete();
    await tester.pumpAndSettle();
    expect(inRow('camara', 'En la tienda'), findsOneWidget);
    expect(find.text('1 de 3'), findsOneWidget);
    expect(service.commands.last, 'save camara');
  });

  check('sin hoja blanca lo dice, y se puede usar igual', (tester) async {
    StorePhotoStudio.debugDevelop = (_) async => (plain: plain, clean: null);
    await pump(tester);
    await take(tester, 'camara');
    expect(find.text('Con una hoja blanca debajo, el fondo queda blanco'),
        findsOneWidget);
    expect(find.text('Fondo blanco'), findsNothing);
    await tester.tap(use);
    await tester.pumpAndSettle();
    expect(inRow('camara', 'En la tienda'), findsOneWidget);
  });

  check('se repite ahí mismo, y cerrar no guarda nada', (tester) async {
    await pump(tester);
    await take(tester, 'camara');
    await tester.tap(again);
    await tester.pumpAndSettle();
    expect(picks, 2);
    await tester.tap(find.byTooltip('Cerrar'));
    await tester.pumpAndSettle();
    expect(service.commands, ['load']);
    expect(inRow('camara', 'Foto'), findsOneWidget);
  });

  check('no sacar ninguna no abre nada', (tester) async {
    StorePhotosService.debugPick = () async => null;
    await pump(tester);
    await take(tester, 'camara');
    expect(find.text('Así queda en la tienda'), findsNothing);
  });

  check('una foto que no se abre deja repetir', (tester) async {
    StorePhotoStudio.debugDevelop = (_) async => throw const FormatException();
    await pump(tester);
    await take(tester, 'camara');
    expect(find.text('No se pudo abrir la foto'), findsOneWidget);
    expect(tester.widget<VbButton>(use).onPressed, isNull);
    StorePhotoStudio.debugDevelop = (_) async => (plain: plain, clean: clean);
    await tester.tap(again);
    await tester.pumpAndSettle();
    expect(tester.widget<VbButton>(use).onPressed, isNotNull);
  });

  check('si no se subió se reintenta sin sacarla de nuevo', (tester) async {
    await pump(tester);
    service.saveError = StateError('sin red');
    await take(tester, 'camara');
    await tester.tap(use);
    await tester.pumpAndSettle();
    expect(inRow('camara', 'No se subió'), findsOneWidget);
    // Salir y volver: sigue ahí.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.resolve(
          preset: AppearancePresets.vinabike, brightness: Brightness.light),
      home:
          StorePhotosPage(controller: controller, includeWorkspaceShell: false),
    ));
    await tester.pumpAndSettle();
    expect(inRow('camara', 'No se subió'), findsOneWidget);
    service.saveError = null;
    await tester.tap(inRow('camara', 'Reintentar'));
    await tester.pumpAndSettle();
    expect(inRow('camara', 'En la tienda'), findsOneWidget);
    expect(picks, 1);
  });

  check('la puesta se puede repetir', (tester) async {
    await pump(tester);
    await take(tester, 'camara');
    await tester.tap(use);
    await tester.pumpAndSettle();
    expect(tester.widget<PhotoSlot>(slot('camara')).onTap, isNull);
    await tester.tap(inRow('camara', 'Repetir'));
    await tester.pumpAndSettle();
    await tester.tap(use);
    await tester.pumpAndSettle();
    expect(service.commands.last, startsWith('save camara en vez de '));
  });

  check('lo que no está se dice y se deshace', (tester) async {
    await pump(tester);
    await tester.tap(inRow('volante', 'No está'));
    await tester.pumpAndSettle();
    expect(inRow('volante', 'No está'), findsOneWidget);
    expect(inRow('volante', 'Foto'), findsNothing);
    expect(find.text('1 de 3'), findsOneWidget);
    await tester.tap(inRow('volante', 'Deshacer'));
    await tester.pumpAndSettle();
    expect(inRow('volante', 'Foto'), findsOneWidget);
    service.markError = StateError('sin red');
    await tester.tap(inRow('volante', 'No está'));
    await tester.pumpAndSettle();
    expect(find.text('No se guardó'), findsOneWidget);
    expect(inRow('volante', 'Foto'), findsOneWidget);
  });

  check('la que otra persona puso antes, y la que no alcanza a salir',
      (tester) async {
    await pump(tester);
    service.hadPhoto = true;
    await take(tester, 'camara');
    await tester.tap(use);
    await tester.pumpAndSettle();
    expect(inRow('camara', 'Ya tenía foto'), findsOneWidget);
    expect(inRow('camara', 'Repetir'), findsNothing);
    service
      ..hadPhoto = false
      ..onSale = false;
    await take(tester, 'volante');
    await tester.tap(use);
    await tester.pumpAndSettle();
    expect(inRow('volante', 'Puesta'), findsOneWidget);
  });

  check('hechas las tres, listo; y se puede seguir', (tester) async {
    await pump(tester);
    for (final id in ['camara', 'volante', 'maza']) {
      await take(tester, id);
      await tester.tap(use);
      await tester.pumpAndSettle();
    }
    final more = find.byKey(const ValueKey('store-photos-more'));
    await tester.scrollUntilVisible(more, 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Listo por hoy'), findsOneWidget);
    await tester.tap(more);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(row('tija'), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Listo por hoy'), findsNothing);
  });

  check('sin nada que sacar', (tester) async {
    await pump(tester, fake: FakeStorePhotosService(items: const []));
    expect(find.text('Todo tiene foto'), findsOneWidget);
  });

  check('la lectura que falla se repite', (tester) async {
    final fake = FakeStorePhotosService()..loadError = StateError('sin red');
    await pump(tester, fake: fake);
    expect(find.text('No cargó'), findsOneWidget);
    fake.loadError = null;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(row('camara'), findsOneWidget);
  });

  check('quien manda además saca las del local', (tester) async {
    await pump(tester, fake: FakeStorePhotosService(offersShop: true));
    final front = row('el-local-frente');
    await tester.scrollUntilVisible(front, 200,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.text('El frente, con el letrero'), findsOneWidget);
    expect(find.text('Por dentro'), findsOneWidget);
    await tester
        .tap(find.descendant(of: front, matching: find.byType(PhotoSlot)));
    await tester.pumpAndSettle();
    expect(service.commands.last, 'shop el-local-frente ${shot.length}');
    service.shopError = StateError('sin red');
    await tester.tap(find.descendant(
        of: row('el-local-por-dentro'), matching: find.byType(PhotoSlot)));
    await tester.pumpAndSettle();
    expect(find.text('No se subió'), findsOneWidget);
  });

  check(
      'en el computador, un código para el celular; y lo que saca aparece solo',
      (tester) async {
    await pump(tester,
        size: const Size(1280, 900), platform: TargetPlatform.macOS);
    expect(tester.widget<ScanCode>(find.byType(ScanCode)).route,
        StorePhotosPage.route);
    expect(service.following, 1);
    // Los tres cuadros parten a la misma altura y miden lo mismo.
    final tops = {
      for (final id in ['camara', 'volante', 'maza'])
        (tester.getTopLeft(slot(id)).dy, tester.getSize(slot(id)))
    };
    expect(tops, hasLength(1));
    service.missingPhoto.removeAt(0);
    service.taken.add(const StorePhotoItem(
        id: 'camara', name: 'Cámara', outcome: StorePhotoOutcome.photo(null)));
    service.changed!();
    await tester.pumpAndSettle();
    expect(find.text('1 de 3'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(service.following, 0);
  });

  for (final (size, platform) in [
    (const Size(360, 780), TargetPlatform.android),
    (const Size(1000, 700), TargetPlatform.macOS),
  ]) {
    check('con letra grande nada se corta (${size.width.round()})',
        (tester) async {
      await pump(tester,
          size: size,
          textScale: 1.3,
          platform: platform,
          fake: FakeStorePhotosService(offersShop: true));
      expect(tester.takeException(), isNull);
      if (platform == TargetPlatform.android) {
        for (final link in find.byType(AILink).evaluate()) {
          expect(link.size!.height, greaterThanOrEqualTo(48));
        }
      }
      await take(tester, 'camara');
      expect(tester.takeException(), isNull);
      await tester.tap(use);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
