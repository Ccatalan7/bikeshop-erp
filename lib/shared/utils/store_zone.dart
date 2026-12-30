import 'package:timezone/timezone.dart' as tz;
import 'package:vinabike_public_core/shared/utils/shop_zone.dart';

import 'store_zone_world_bundled.dart'
    if (dart.library.js_interop) 'store_zone_world_web.dart' as world;

export 'package:vinabike_public_core/shared/utils/shop_zone.dart'
    show kShopTimeZone, shopLocation;

/// La zona horaria de un taller por su nombre (`tenants.timezone`); sin nombre,
/// la de Chile. Nulo si el nombre no existe.
///
/// La de Chile está siempre. Las demás salen de la tabla del mundo entero, que
/// en la web pesa 0,8 MB de programa y la bajaba al entrar todo el mundo
/// (2026-12-30): ahí se baja sólo si un taller la necesita, así que quien
/// recibe el nombre del servidor espera primero [loadStoreZone].
tz.Location? storeZone(String? name) {
  final wanted = name?.trim() ?? '';
  if (wanted.isEmpty || wanted == kShopTimeZone) return shopLocation();
  world.prepareNow();
  return tz.timeZoneDatabase.locations[wanted];
}

Future<void> loadStoreZone(String? name) async {
  if (storeZone(name) == null) await world.load();
}
