import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/services/tenant_service.dart';
import 'mail_watch.dart';
import 'mail_work_models.dart';
import 'mail_work_service.dart';

/// El número del menú en Correo: lo que está «Para hoy» (lo que pide algo),
/// no los no leídos de una bandeja.
///
/// Se lee al empezar, cuando la base avisa que cambió el correo o el estado
/// de uno, y a la hora en que cambia sólo por el reloj ([MailWatch]); la
/// pantalla del correo, que cuenta al cargar, lo comparte. Antes se leía cada
/// 3 minutos desde cada ERP abierto (R-08). Una cuenta sin acceso al correo
/// (el servidor lo niega) deja de preguntar.
class MailTodayBadge extends ValueNotifier<int> {
  MailTodayBadge._({
    Future<MailCounts> Function()? count,
    Future<String?> Function()? tenantId,
    MailWatch Function(VoidCallback onDue)? watch,
  })  : _count = count ?? (() => MailWorkService().counts()),
        _tenantId = tenantId ?? _currentTenantId,
        _newWatch = watch ?? ((onDue) => MailWatch(onDue: onDue)),
        super(0);

  static final MailTodayBadge instance = MailTodayBadge._();

  /// Uno suelto, con su manera de contar y de escuchar, para las pruebas.
  @visibleForTesting
  factory MailTodayBadge.forTest({
    required Future<MailCounts> Function() count,
    required Future<String?> Function() tenantId,
    required MailWatch Function(VoidCallback onDue) watch,
  }) =>
      MailTodayBadge._(count: count, tenantId: tenantId, watch: watch);

  final Future<MailCounts> Function() _count;
  final Future<String?> Function() _tenantId;
  final MailWatch Function(VoidCallback onDue) _newWatch;

  MailWatch? _watch;
  bool _denied = false;
  Future<void>? _reading;
  bool _readAgain = false;

  void ensureStarted({@visibleForTesting bool? signedIn}) {
    if (_watch != null || _denied || !(signedIn ?? _signedIn())) return;
    final watch = _newWatch(() => unawaited(_read()));
    _watch = watch;
    unawaited(_read());
    unawaited(_listen(watch));
  }

  Future<void> _listen(MailWatch watch) async {
    String? tenantId;
    try {
      tenantId = await _tenantId();
    } catch (_) {}
    // Sin la tienda no hay avisos, pero la defensa lee igual.
    if (!identical(_watch, watch)) return;
    await watch.start(tenantId: tenantId);
  }

  /// Sin Supabase inicializado ni una sesión (una prueba que monta el menú,
  /// la pantalla de ingreso) no hay a quién preguntarle: no se lee ni se deja
  /// nada escuchando.
  static bool _signedIn() {
    try {
      return Supabase.instance.client.auth.currentSession != null;
    } catch (_) {
      return false;
    }
  }

  static Future<String?> _currentTenantId() async {
    final tenants = TenantService();
    return tenants.currentTenantId ?? await tenants.getTenantId();
  }

  void set(int count) {
    if (value != count) value = count;
  }

  /// La pantalla del correo acaba de contar todas las casillas: el número es
  /// ese, y la hora en que cambia por el reloj también.
  void counted(MailCounts counts) {
    set(counts.today);
    _watch?.counted(counts);
  }

  /// Una lectura a la vez; lo que se pida mientras tanto se lee al terminar.
  Future<void> _read() {
    final reading = _reading;
    if (reading != null) {
      _readAgain = true;
      return reading;
    }
    final next = _readOnce().whenComplete(() {
      _reading = null;
      if (_readAgain && _watch != null) {
        _readAgain = false;
        unawaited(_read());
      }
    });
    _reading = next;
    return next;
  }

  Future<void> _readOnce() async {
    try {
      final counts = await _count();
      if (_watch == null) return;
      counted(counts);
    } catch (error) {
      if ('$error'.contains('mail_forbidden')) {
        _denied = true;
        _stopWatching();
        set(0);
      }
    }
  }

  void _stopWatching() {
    final watch = _watch;
    _watch = null;
    _readAgain = false;
    if (watch != null) unawaited(watch.stop());
  }

  /// Al cerrar sesión: otra cuenta no hereda el número.
  void reset() {
    _stopWatching();
    _denied = false;
    set(0);
  }
}
