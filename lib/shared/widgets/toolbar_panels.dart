/// Lo que abren la barra derecha, las bandejas de mensajes del teléfono y el
/// buscador.
///
/// En el Mac, en Android y en las pruebas viene con la app
/// (`toolbar_panels_bundled.dart`). En la web viaja en su propio pedazo, que
/// baja después de la primera pantalla o al abrir el primero
/// (`toolbar_panels_web.dart`): los chats, el asistente, la venta rápida y los
/// gastos traen consigo los formularios de compra y de producto, y eran un
/// cuarto de lo que un teléfono bajaba antes de ver «Entrar» (2026-12-30).
///
/// Quien los abre no importa ninguno: pide aquí el que necesita.
library;

export 'toolbar_panels_bundled.dart'
    if (dart.library.js_interop) 'toolbar_panels_web.dart';
