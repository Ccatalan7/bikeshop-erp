import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/app_activity.dart';
import '../../../shared/services/auth_service.dart';
import '../../../shared/themes/app_theme.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../settings/services/appearance_service.dart';
import '../services/shop_computer_controller.dart';
import '../services/shop_handover.dart';
import 'shop_entering_view.dart';
import 'shop_lock_screen.dart';

/// El computador del taller, arriba de toda la app.
///
/// - Con la pantalla de entrada puesta, el ERP sigue debajo como estaba: si vuelve la
///   misma persona, no perdió nada.
/// - Si entra otra, el ERP de la anterior se suelta entero antes de cambiar la sesión, y
///   el de la que entra se arma de nuevo: nada de una queda a la vista de la otra.
///
/// En cualquier otro equipo devuelve la app tal cual.
class ShopComputerGate extends StatefulWidget {
  const ShopComputerGate({super.key, required this.child, this.handover});

  /// La app. Mientras cambia la persona ([ShopComputerController.isSwitching]) no se
  /// arma.
  final WidgetBuilder child;

  /// Lo reemplaza una prueba, que no tiene sesión.
  final ShopHandover? handover;

  @override
  State<ShopComputerGate> createState() => _ShopComputerGateState();
}

class _ShopComputerGateState extends State<ShopComputerGate>
    with WidgetsBindingObserver {
  ShopComputerController? _shop;
  AuthService? _auth;
  String? _userId;

  @override
  void initState() {
    super.initState();
    final shop = _shop = context.read<ShopComputerController?>();
    if (shop == null) return;
    WidgetsBinding.instance.addObserver(this);
    AppActivity.instance.attach();
    shop.released = _released;
    if (widget.handover case final given?) {
      shop.handover = given;
    } else {
      shop.handover = ErpShopHandover(context);
      final auth = _auth = context.read<AuthService>()..addListener(_person);
      _userId = auth.currentUser?.id;
    }
    unawaited(shop.start());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _auth?.removeListener(_person);
    super.dispose();
  }

  /// Un cuadro completo: ahí se suelta el ERP de quien se va. Con la ventana tapada no se
  /// dibuja solo, así que se pide.
  Future<void> _released() async {
    final binding = WidgetsBinding.instance..scheduleForcedFrame();
    await binding.endOfFrame
        .timeout(const Duration(seconds: 2), onTimeout: () {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // El Mac despierta con la pantalla de ayer.
    if (state == AppLifecycleState.resumed) unawaited(_shop?.look());
  }

  /// Alguien entró por la pantalla de siempre, o cerró su sesión desde su perfil.
  void _person() {
    final shop = _shop, now = _auth?.currentUser?.id, before = _userId;
    if (shop == null || now == before) return;
    _userId = now;
    if (shop.isSwitching) return;
    if (now == null && before != null && shop.works) {
      unawaited(shop.signedOut(before));
    } else {
      unawaited(shop.look());
    }
  }

  @override
  Widget build(BuildContext context) {
    final shop = context.watch<ShopComputerController?>();
    if (shop == null) return widget.child(context);
    final over = shop.covers || shop.isSwitching;
    // Alguien entrando sobre el ERP abierto: se sigue viendo lo que hay detrás.
    final card = !over && shop.entering != null;
    return Stack(
      textDirection: TextDirection.ltr,
      fit: StackFit.expand,
      children: [
        // Siempre en el mismo lugar: taparla no la desarma.
        Offstage(
          key: const ValueKey('shop-app'),
          offstage: over,
          child: TickerMode(
            enabled: !over,
            child: ExcludeFocus(
              excluding: over || card,
              child: shop.isSwitching
                  ? const SizedBox.shrink()
                  : Builder(
                      // Aunque ese cuadro no alcance a dibujarse, el de quien entra es
                      // otro: no hereda nada.
                      key: ValueKey('shop-erp-${shop.turn}'),
                      builder: widget.child,
                    ),
            ),
          ),
        ),
        if (over || card)
          _ShopApp(
            key: const ValueKey('shop-over'),
            child: shop.covers
                ? ShopLockScreen(controller: shop)
                : _OverTheErp(controller: shop),
          ),
      ],
    );
  }
}

/// La pantalla de entrada vive aparte de la app que tapa, con su mismo tema.
class _ShopApp extends StatelessWidget {
  const _ShopApp({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final look = context.watch<AppearanceService>();
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.resolve(
          preset: look.appearancePreset, brightness: Brightness.light),
      darkTheme: AppTheme.resolve(
          preset: look.appearancePreset, brightness: Brightness.dark),
      themeMode: look.themeMode,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('es', ''), Locale('en', '')],
      locale: const Locale('es', ''),
      home: child,
    );
  }
}

/// Alguien entrando mientras el ERP está abierto, y el segundo en que pasa de una cuenta
/// a otra: el mismo cuadro, primero sobre el ERP y después sobre nada.
class _OverTheErp extends StatelessWidget {
  const _OverTheErp({required this.controller});

  final ShopComputerController controller;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final switching = controller.isSwitching;
    final entering = controller.entering;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): controller.cancel,
      },
      child: Focus(
        autofocus: true,
        child: Material(
          color: switching ? scheme.surface : roles.scrim,
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: entering == null
                  ? const CircularProgressIndicator()
                  : Container(
                      width: 520,
                      padding: const EdgeInsets.fromLTRB(32, 28, 32, 18),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerLowest,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: scheme.outlineVariant),
                        boxShadow: [
                          if (!switching)
                            BoxShadow(
                              color: roles.shadow,
                              blurRadius: 40,
                              offset: const Offset(0, 18),
                            ),
                        ],
                      ),
                      child: ShopEnteringView(
                          controller: controller, entering: entering),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
