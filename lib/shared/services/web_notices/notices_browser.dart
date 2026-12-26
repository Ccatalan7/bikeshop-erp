import 'notices_browser_stub.dart'
    if (dart.library.js_interop) 'notices_browser_web.dart' as platform;

/// A dónde se le manda un aviso a este navegador, y con qué se cifra.
class BrowserAddress {
  const BrowserAddress({
    required this.endpoint,
    required this.p256dh,
    required this.auth,
  });

  final String endpoint;
  final String p256dh;
  final String auth;
}

enum NoticesPermission { ask, granted, denied }

/// Lo que el navegador sabe hacer con los avisos. Fuera de la web, nada.
abstract class NoticesBrowser {
  factory NoticesBrowser() = platform.PlatformNoticesBrowser;

  /// Un iPhone sólo los tiene en la página agregada a la pantalla de inicio.
  bool get supported;

  /// Abierta desde la pantalla de inicio, como una app.
  bool get onHomeScreen;

  String get origin;

  NoticesPermission get permission;

  /// Tiene que salir del toque mismo: el navegador lo exige.
  Future<NoticesPermission> ask();

  /// La dirección que este navegador ya tiene, o `null`.
  Future<BrowserAddress?> current();

  Future<BrowserAddress> subscribe(String publicKey);

  Future<void> unsubscribe();

  /// Tocaron un aviso con la página abierta: la ruta que abre.
  void onOpened(void Function(String route) open);
}
