// «Del mesón al celular»: lo que comparten las pantallas del computador y las
// del celular. La historia de Camila y su bici es inventada.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../../support/fake_bike_intake.dart';
import '../../support/guide_screens.dart';

const folder = 'del-meson-al-celular';
const guide = GuideScreens(folder);

/// Un pedido que hay que mirar, y uno que ya dice qué hacer.
const complaint = 'Frena poco y suena al pedalear';
const askedFor = 'Cambio de cadena y regular los cambios';

ThemeData get lightTheme => AppTheme.resolve(
    preset: AppearancePresets.all.first, brightness: Brightness.light);

Widget app(Widget home) => MaterialApp(
    debugShowCheckedModeBanner: false, theme: lightTheme, home: home);

void sizeTo(WidgetTester tester, Size size) {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Lo que Claude lee de las fotos de esta bici.
Map<String, dynamic> readFromPhotos() => FakeBikeIntake.facts({
      'brand': 'Specialized',
      'model': 'Carve Comp 29',
      'type': 'mountain_hardtail',
      'color': 'Rojo y negro',
      'wheel': '29',
      'brakes': 'hydraulic_disc',
    }, low: {
      'speeds': '2x10',
      'rear_derailleur': 'SRAM X7',
      'years': '2013',
      'fork': 'RockShox Recon Gold TK SA 29 SL',
      'tires': 'Specialized Ground Control 29x2.1',
      'cassette': 'SRAM PG 1030 11-36',
    });
