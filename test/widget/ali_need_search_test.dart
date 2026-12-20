import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/purchases/models/stock_forecast.dart';
import 'package:vinabike_erp/modules/purchases/models/stock_need.dart';
import 'package:vinabike_erp/modules/purchases/widgets/ali_need_search.dart';
import 'package:vinabike_erp/shared/services/ali_listing_advisor.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
  });
  for (final mobile in [true, false]) {
    testWidgets(
        'la consulta se edita antes de abrir y nunca sale el identificador del ERP · móvil $mobile',
        (tester) async {
      tester.view
        ..physicalSize = mobile ? const Size(412, 915) : const Size(1280, 800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final reply = Completer<Map<String, dynamic>>();
      final need = StockNeed.fromMap(
          {'key': 'interno', 'label': 'Nombre', 'family': 'Pastillas'})!;
      Uri? request;
      String? intent;
      await tester.pumpWidget(MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.resolve(
              preset: AppearancePresets.pacific,
              brightness: mobile ? Brightness.dark : Brightness.light),
          home: Scaffold(
              body: Center(
                  child: AliNeedSearch(
                      need: need,
                      fit: StockFit.fromMap(const {
                        'facts': [
                          {
                            'key': 'pad_shape_code',
                            'label': 'Forma',
                            'value': 'A01S',
                            'decisive': true
                          }
                        ]
                      }),
                      advisor: AliListingAdvisor(
                          reader: (_, __, ___) => reply.future),
                      open: (context, url, {variant, needKey}) async {
                        request = url;
                        intent = needKey;
                        return true;
                      })))));
      await tester.tap(find.text('Buscar en AliExpress'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 550));
      if (mobile) {
        await tester.enterText(find.byType(TextField), 'A01S resin pads');
      }
      reply.complete({'query': 'A01S brake pads'});
      await tester.pumpAndSettle();
      expect(find.text(mobile ? 'A01S resin pads' : 'A01S brake pads'),
          findsOneWidget);
      await captureFrame(mobile ? 'buscar-telefono' : 'buscar-escritorio');
      expect(request, isNull);
      await tester.enterText(find.byType(TextField), 'A01S brake pads metal');
      await tester.pump();
      await tester.tap(find.text('Buscar'));
      await tester.pumpAndSettle();
      expect(request?.host, 'www.aliexpress.com');
      expect(request?.queryParameters, {'SearchText': 'A01S brake pads metal'});
      expect(intent, need.key);
      expect(tester.takeException(), isNull);
    });
  }
}
