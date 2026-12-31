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

/// Dónde queda «Compartir» en el navegador de un iPhone: desde ahí se agrega la
/// página a la pantalla de inicio. Los tres lugares de Safari son los de la guía
/// de Apple de cada versión (support.apple.com/es-lamr/guide/iphone/iphea86e5236).
enum ShareSpot {
  /// Safari hasta iOS 18: el botón del medio, abajo.
  bottom,

  /// Safari de iOS 26: dentro de los tres puntos, abajo a la derecha.
  more,

  /// Safari desde iOS 27: dentro del menú de la página, a la izquierda de la
  /// dirección, también abajo.
  page,

  /// Chrome, Edge, Firefox y el iPad: al lado de la dirección.
  address;

  /// Desde iOS 26 Safari pregunta si abrirla como app, y apagado deja un enlace
  /// que abre Safari de nuevo, sin avisos.
  bool get asksForApp => this == more || this == page;

  /// La versión sale de `Version/`: desde Safari 26 el `iPhone OS` del agente
  /// quedó congelado en 18.
  static ShareSpot of(String agent) {
    if (!agent.contains('iPhone') ||
        RegExp('CriOS|EdgiOS|FxiOS|OPT/|GSA/').hasMatch(agent)) {
      return address;
    }
    final version = RegExp(r'Version/(\d+)').firstMatch(agent)?.group(1);
    return switch (int.tryParse(version ?? '') ?? 0) {
      >= 27 => page,
      26 => more,
      _ => bottom,
    };
  }
}

/// Lo que el navegador sabe hacer con los avisos. Fuera de la web, nada.
abstract class NoticesBrowser {
  factory NoticesBrowser() = platform.PlatformNoticesBrowser;

  /// Un iPhone sólo los tiene en la página agregada a la pantalla de inicio.
  bool get supported;

  /// Abierta desde la pantalla de inicio, como una app.
  bool get onHomeScreen;

  /// Un iPhone o un iPad en su navegador: ahí no hay avisos hasta que la página
  /// se agregue a la pantalla de inicio y se abra desde su ícono.
  bool get needsIcon;

  ShareSpot get shareSpot;

  String get origin;

  NoticesPermission get permission;

  /// Tiene que salir del toque mismo: el navegador lo exige.
  Future<NoticesPermission> ask();

  /// La dirección que este navegador ya tiene, o `null`.
  Future<BrowserAddress?> current();

  Future<BrowserAddress> subscribe(String publicKey);

  Future<void> unsubscribe();

  /// Saca los avisos que siguen a la vista en este aparato: los de esa
  /// etiqueta o, sin ninguna, todos.
  Future<void> takeAway([String? tag]);

  /// Tocaron un aviso con la página abierta: la ruta que abre.
  void onOpened(void Function(String route) open);
}
