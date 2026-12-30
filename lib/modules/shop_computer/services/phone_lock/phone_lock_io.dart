import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../models/shop_computer.dart';
import 'phone_lock.dart';

/// La app de Android: la llave y la huella son de `PhoneLock.kt`.
class PlatformPhoneLock implements PhoneLock {
  static const _channel = MethodChannel('com.vinabike.erp/phone_lock');

  @override
  Future<PhoneLockKind?> kind() async {
    if (defaultTargetPlatform != TargetPlatform.android) return null;
    try {
      return switch (await _channel.invokeMethod<String>('kind')) {
        'finger' => PhoneLockKind.finger,
        'code' => PhoneLockKind.code,
        _ => null,
      };
    } on Object catch (error) {
      debugPrint('No se supo con qué se abre: ${error.runtimeType}');
      return null;
    }
  }

  @override
  Future<bool> knows(PhoneSignIn asked, String userId) async {
    final id = await _channel.invokeMethod<String>('key', {'user': userId});
    return id != null &&
        asked.keys.any((key) => key.kind == 'android' && key.id == id);
  }

  @override
  Future<Map<String, String>> sign(PhoneSignIn asked, int number,
      {required String userId, required bool activate}) async {
    try {
      final signed = await _channel.invokeMapMethod<String, String>('sign', {
        'user': userId,
        'new': activate,
        'id': asked.id,
        'challenge': asked.challenge,
        'number': number,
        'title': asked.computer,
        'subtitle': '$number',
        'cancel': 'Cancelar',
      });
      return {'kind': 'android', ...signed!};
    } on PlatformException catch (error) {
      throw PhoneLockException(switch (error.code) {
        'cancelled' => PhoneLockTrouble.cancelled,
        'lost' => PhoneLockTrouble.lost,
        _ => PhoneLockTrouble.failed,
      });
    }
  }
}
