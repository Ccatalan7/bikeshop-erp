// «Del presupuesto a la entrega»: sigue donde termina «Del mesón al celular».
// Camila, su bici y sus montos son inventados, y son los mismos de esa guía.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../../support/guide_screens.dart';

const folder = 'del-presupuesto-a-la-entrega';
const guide = GuideScreens(folder);

const job = 'PG-00812';
const total = 9000.0;

Widget app(Widget body) => MaterialApp(
      locale: const Locale('es'),
      supportedLocales: const [Locale('es')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.resolve(
          preset: AppearancePresets.vinabike, brightness: Brightness.light),
      home: Scaffold(body: body),
    );

void sizeTo(WidgetTester tester, Size size) {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}
