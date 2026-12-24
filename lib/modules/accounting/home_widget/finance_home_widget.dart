import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/config/supabase_config.dart';
import '../../../shared/services/current_user_profile_service.dart';
import '../../../shared/services/device_identity.dart';
import '../services/financial_projection_refresh_coordinator.dart';

/// El widget de Vinabike en la pantalla de inicio del teléfono: lo que entró
/// en el mes en curso, los últimos 12 meses en barras y, abajo, lo de hoy, la
/// semana o los 12 meses, según lo que se elija en el pie.
///
/// Las cifras las pide él mismo al servidor, con la app cerrada o abierta
/// (`FinanceWidgetFeed.kt`), y el servidor le avisa cuando entra o sale plata.
/// La app sólo le deja la llave de este teléfono y se la quita al cerrar la
/// sesión. Antes las armaba la app: con ella cerrada, nadie (2026-12-23).
///
/// En las demás plataformas no hay.
abstract class FinanceHomeWidget {
  /// Si ya lee por su cuenta como [user], con la llave pública de esta app.
  Future<bool> isLinked(String user);

  /// Le deja la llave de este teléfono, y mira.
  Future<void> connect({required String user, required String key});

  /// Que mire de nuevo.
  Future<void> look();

  /// Le quita la llave y lo vacía: sesión cerrada o sin acceso.
  Future<void> disconnect();

  /// Si la pantalla de inicio acepta que la app le ofrezca el widget.
  Future<bool> canPin();

  /// Le pide a la pantalla de inicio agregar el widget; ella lo confirma.
  Future<bool> pin();
}

/// El lado del teléfono, por el canal que responde `MainActivity.kt`.
class PlatformFinanceHomeWidget implements FinanceHomeWidget {
  static const channelName = 'com.vinabike.erp/home_widget';
  static const _channel = MethodChannel(channelName);

  @override
  Future<bool> isLinked(String user) async =>
      await _channel.invokeMethod<bool>('isLinked', {
        'user': user,
        'apiKey': SupabaseConfig.anonKey,
      }) ??
      false;

  @override
  Future<void> connect({required String user, required String key}) =>
      _channel.invokeMethod<void>('connect', {
        'user': user,
        'url': SupabaseConfig.url,
        'apiKey': SupabaseConfig.anonKey,
        'key': key,
      });

  @override
  Future<void> look() => _channel.invokeMethod<void>('look');

  @override
  Future<void> disconnect() => _channel.invokeMethod<void>('disconnect');

  @override
  Future<bool> canPin() => _asks('canPin');

  @override
  Future<bool> pin() => _asks('pin');

  Future<bool> _asks(String method) async {
    try {
      return await _channel.invokeMethod<bool>(method) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}

/// El widget de esta plataforma, o null donde no hay (web, escritorio, iOS).
FinanceHomeWidget? financeHomeWidgetForPlatform() =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android
        ? PlatformFinanceHomeWidget()
        : null;

/// Pide la llave con que este teléfono lee sus cifras.
Future<String> requestFinanceWidgetKey() async =>
    await Supabase.instance.client.rpc<String>(
      'finance_widget_link_v1',
      params: {'p_device_key': await DeviceIdentity.key()},
    );

String? _signedInUser() {
  try {
    return Supabase.instance.client.auth.currentSession?.user.id;
  } catch (_) {
    // Sin Supabase (pruebas).
    return null;
  }
}

/// Deja el widget leyendo por su cuenta mientras haya sesión y acceso a la
/// contabilidad, y lo vacía cuando no. Con la app a la vista le pide mirar al
/// volver a ella y cuando cambia una venta, un gasto o un pago.
class FinanceHomeWidgetSync extends StatefulWidget {
  const FinanceHomeWidgetSync({
    super.key,
    required this.child,
    this.homeWidget,
    this.signedInUser = _signedInUser,
    this.requestKey = requestFinanceWidgetKey,
  });

  final Widget child;

  /// El widget a mantener; por defecto el de la plataforma (Android).
  final FinanceHomeWidget? homeWidget;

  final String? Function() signedInUser;
  final Future<String> Function() requestKey;

  @override
  State<FinanceHomeWidgetSync> createState() => _FinanceHomeWidgetSyncState();
}

class _FinanceHomeWidgetSyncState extends State<FinanceHomeWidgetSync>
    with WidgetsBindingObserver {
  /// Un cambio de plata espera esto antes de mirar, por si vienen varios.
  static const _settle = Duration(seconds: 3);

  FinanceHomeWidget? _home;
  StreamSubscription<AuthState>? _auth;
  StreamSubscription<FinancialProjectionRefreshSignal>? _signals;
  Timer? _pending;
  bool _busy = false;
  bool _again = false;

  @override
  void initState() {
    super.initState();
    _home = widget.homeWidget ?? financeHomeWidgetForPlatform();
    if (_home == null) return;
    WidgetsBinding.instance.addObserver(this);
    try {
      _auth = Supabase.instance.client.auth.onAuthStateChange.listen((state) {
        if (state.event == AuthChangeEvent.signedOut) {
          _schedule(Duration.zero);
        } else if (state.event == AuthChangeEvent.signedIn) {
          _schedule(const Duration(seconds: 4));
        }
      });
    } catch (_) {
      // Sin Supabase (pruebas): sólo los avisos de plata.
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try {
        _signals = context
            .read<FinancialProjectionRefreshCoordinator>()
            .signals
            .listen((_) => _schedule(_settle));
      } on ProviderNotFoundException {
        // Sin coordinador no hay avisos: queda abrir y volver a la app.
      }
      _schedule(const Duration(seconds: 6));
    });
  }

  @override
  void dispose() {
    _pending?.cancel();
    _auth?.cancel();
    _signals?.cancel();
    if (_home != null) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _schedule(const Duration(seconds: 1));
    }
  }

  void _schedule(Duration delay) {
    _pending?.cancel();
    _pending = Timer(delay, _keepUp);
  }

  Future<void> _keepUp() async {
    final home = _home;
    if (!mounted || home == null) return;
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    try {
      final user = widget.signedInUser();
      if (user == null || _profileDenies()) {
        await home.disconnect();
      } else if (await home.isLinked(user)) {
        await home.look();
      } else {
        await home.connect(user: user, key: await widget.requestKey());
      }
    } on PostgrestException catch (error) {
      // Esta cuenta no ve la contabilidad.
      if (error.code == '42501') await home.disconnect();
    } catch (error) {
      debugPrint('📱 [FinanceHomeWidget] No se pudo poner al día: $error');
    } finally {
      _busy = false;
      if (_again) {
        _again = false;
        if (mounted) _schedule(_settle);
      }
    }
  }

  bool _profileDenies() {
    try {
      final profile = context.read<CurrentUserProfileService>().profile;
      return profile != null && !profile.canAccessAccounting;
    } on ProviderNotFoundException {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
