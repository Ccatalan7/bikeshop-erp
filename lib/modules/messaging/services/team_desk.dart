import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Si en este computador está abierta la cuenta de alguien que ya salió del
/// taller, con otra persona adentro. Entonces lo que le escriben a esa cuenta
/// no se muestra aquí ni cuenta como visto: está en su celular.
///
/// Quién está frente al computador lo define `shop_person_here_v1`
/// (20261231160000); aquí sólo se lee. En un teléfono es siempre su dueño.
class TeamDesk extends ChangeNotifier {
  TeamDesk({
    Future<Object?> Function()? read,
    bool Function()? onPhone,
    DateTime Function()? clock,
  })  : _read = read ??
            (() async => Supabase.instance.client
                .rpc('shop_person_here_v1', params: {'p_phone': false})),
        _onPhone = onPhone ??
            (() =>
                defaultTargetPlatform == TargetPlatform.android ||
                defaultTargetPlatform == TargetPlatform.iOS),
        _clock = clock ?? DateTime.now;

  static TeamDesk shared = TeamDesk();

  final Future<Object?> Function() _read;
  final bool Function() _onPhone;
  final DateTime Function() _clock;

  bool _away = false;
  bool _asked = false;
  DateTime? _at;
  Future<void>? _reading;

  bool get away => _away && !_onPhone();

  /// Ya se preguntó quién está. Antes de eso, lo de esta cuenta no se muestra: un
  /// instante basta para leerlo.
  bool get known => _asked || _onPhone();

  Future<void> refresh({Duration freshFor = const Duration(minutes: 1)}) {
    if (_onPhone()) return Future.value();
    final at = _at;
    if (at != null && _clock().difference(at).abs() < freshFor) {
      return Future.value();
    }
    return _reading ??= _load().whenComplete(() => _reading = null);
  }

  Future<void> _load() async {
    final before = (_asked, _away);
    try {
      final answer = await _read();
      _away = answer is Map && answer['away'] == true;
      _at = _clock();
    } catch (error) {
      // Sin poder saberlo queda lo último: no impide leer ni escribir.
      debugPrint('ℹ️ Shop desk unavailable: ${error.runtimeType}');
    }
    _asked = true;
    if (before != (_asked, _away)) notifyListeners();
  }
}
