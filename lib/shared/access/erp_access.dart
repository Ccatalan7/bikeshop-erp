import '../models/current_user_profile.dart';

/// Qué permiso de «Usuarios y roles» abre una zona del ERP.
///
/// Un solo dueño: el menú, el buscador, los paneles de la derecha,
/// Configuración y las rutas preguntan aquí. **Lo que cierra es la base**
/// (`20261226180000_each_account_reaches_its_permissions.sql`, con las mismas
/// reglas); esto evita ofrecer una pantalla que llegaría vacía.
enum ErpAccess {
  accounting('Contabilidad'),
  purchases('Compras y gastos'),
  people('Recursos humanos'),
  settings('Configuración'),
  mail('Correo'),
  register('Caja'),
  prices('Precios');

  const ErpAccess(this.label);

  /// Cómo se llama la zona en la pantalla.
  final String label;

  bool isGrantedTo(CurrentUserProfile profile) => switch (this) {
        accounting => profile.canAccessAccounting,
        purchases => profile.canPurchase,
        people => profile.canManageUsers,
        settings => profile.canEditSettings,
        mail => profile.canReadBusinessMail,
        register => profile.canUseRegister,
        prices => profile.canEditPrices,
      };
}

/// El permiso de cada zona, por ruta. Manda la más larga; `null` es una
/// excepción que queda abierta dentro de una zona cerrada.
///
/// Un aviso lo ve quien puede abrir la pantalla a la que lleva, y eso lo
/// decide `erp_notice_permission_internal` en la base: si una ruta de un aviso
/// cambia aquí, cambia también allá (`test/unit/erp_access_test.dart`).
const Map<String, ErpAccess?> _accessByRoute = {
  '/accounting': ErpAccess.accounting,
  // La caja del mostrador es de quien cobra; el cierre del día, no.
  '/accounting/cash': ErpAccess.register,
  '/accounting/cash/day-close': ErpAccess.accounting,
  // Sin contabilidad, sólo los que esa persona anotó y el flete de una compra.
  '/accounting/expenses': ErpAccess.purchases,
  '/tax-reports': ErpAccess.accounting,
  '/sales/payments': ErpAccess.accounting,
  '/sales/reports': ErpAccess.accounting,
  // La transferencia de un cliente la confirma quien cobra.
  '/sales/transferencias': ErpAccess.register,
  '/pos': ErpAccess.register,
  '/purchases': ErpAccess.purchases,
  // Ingresar la caja que llega es trabajo del taller.
  '/purchases/box': null,
  '/hr': ErpAccess.people,
  '/hr/payroll': ErpAccess.accounting,
  '/mail': ErpAccess.mail,
  '/website': ErpAccess.settings,
  // Un pedido de la web lo prepara quien esté en el mesón. Confirmar su pago
  // pide contabilidad en la base, y la pantalla no lo ofrece sin ella.
  '/website/orders': null,
  '/tools/analytics': ErpAccess.settings,
  '/taller/avisos': ErpAccess.settings,
  '/taller/claude': ErpAccess.settings,
  '/taller/estados': ErpAccess.settings,
  '/inventory/services/prices': ErpAccess.prices,
  '/settings/users': ErpAccess.people,
  '/settings/company': ErpAccess.settings,
  '/settings/business-hours': ErpAccess.settings,
  '/settings/whatsapp': ErpAccess.settings,
  '/settings/meta': ErpAccess.settings,
  '/settings/payment-methods': ErpAccess.settings,
  '/settings/payment-terminals': ErpAccess.accounting,
  '/settings/backup': ErpAccess.settings,
  '/settings/factory-reset': ErpAccess.settings,
};

/// El permiso que pide [location], o `null` si es de todo el equipo.
ErpAccess? erpAccessOf(String location) {
  var path = Uri.tryParse(location)?.path ?? location;
  while (path.length > 1 && path.endsWith('/')) {
    path = path.substring(0, path.length - 1);
  }
  while (path.length > 1) {
    if (_accessByRoute.containsKey(path)) return _accessByRoute[path];
    path = path.substring(0, path.lastIndexOf('/'));
  }
  return null;
}

/// Lo que en el computador del taller abre sólo quien confirmó que es él: sueldos,
/// banco, contabilidad, usuarios y con qué teléfonos se entra. Un toque en un nombre abre
/// la cuenta, y con ella se trabaja; esto pide además su huella (`ShopPrivateGate`).
///
/// La caja, los pagos de una venta y las máquinas de tarjeta son trabajo del mesón, y el
/// reloj control es de todos.
bool erpIsPrivate(String location) {
  final path = Uri.tryParse(location)?.path ?? location;
  bool under(String route) => path == route || path.startsWith('$route/');
  if (const [
    '/hr/kiosk',
    '/sales/payments',
    '/settings/payment-terminals',
  ].any(under)) {
    return false;
  }
  return under('/settings/shop-computer') ||
      const {ErpAccess.accounting, ErpAccess.people}
          .contains(erpAccessOf(location));
}

/// Si [profile] tiene [access]. Sin perfil todavía se ofrece: la base decide.
bool erpCan(CurrentUserProfile? profile, ErpAccess access) =>
    profile == null || access.isGrantedTo(profile);

/// Si [profile] puede abrir [location].
bool erpReaches(CurrentUserProfile? profile, String location) {
  final access = erpAccessOf(location);
  return access == null || erpCan(profile, access);
}
