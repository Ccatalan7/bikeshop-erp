import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/utils/shop_time.dart';

/// Lo que las pantallas creen que es ahora, mientras dura cada prueba.
///
/// Una fecha escrita a mano en una prueba cumple años: desde el 1 de enero de
/// 2027 «27 oct» se lee «27 oct 2026», y con eso habrían fallado 39 pruebas y
/// frenado todas las versiones. Va en `main`, con la hora del taller de la
/// historia que cuenta la prueba.
void pinShopNow([DateTime? now]) {
  setUp(() => shopNowSource = () => now ?? DateTime(2026, 12, 30, 12));
  tearDown(() => shopNowSource = DateTime.now);
}
