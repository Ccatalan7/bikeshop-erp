import 'package:flutter/material.dart';

/// Los permisos de «Usuarios y roles» y con cuáles parte cada rol.
///
/// Un solo dueño en la app: estaban copiados en la página, el servicio y dos
/// ventanas que ya nadie abría. El servidor guarda los suyos en
/// `admin-user-management`, y `test/unit/erp_access_test.dart` exige que las
/// dos listas digan lo mismo.
enum ErpPermission {
  register('access_pos', 'Acceso a POS', Icons.point_of_sale),
  createInvoices('create_invoices', 'Crear facturas', Icons.receipt_long),
  purchases(
      'access_purchases', 'Compras y gastos', Icons.shopping_cart_outlined),
  prices('edit_prices', 'Editar precios', Icons.sell_outlined),
  deleteInvoices('delete_invoices', 'Eliminar facturas', Icons.delete_outline),
  accounting('access_accounting', 'Acceso contable', Icons.account_balance),
  manageUsers('manage_users', 'Gestionar usuarios', Icons.manage_accounts),
  supplierCredentials(
    'can_manage_supplier_credentials',
    'Credenciales de proveedores',
    Icons.key_outlined,
  ),
  mail('read_mail', 'Correo del negocio', Icons.mail_outline),
  settings('edit_settings', 'Editar configuración', Icons.tune);

  const ErpPermission(this.key, this.label, this.icon);

  /// Como se guarda en `user_profiles.permissions`.
  final String key;
  final String label;
  final IconData icon;

  /// Si ya lo abre otra cosa: quien lleva la contabilidad compra, y el correo
  /// lo leen los roles que administran.
  bool comesWith(String? role, Map<dynamic, dynamic> permissions) {
    const running = {'owner', 'admin', 'manager', 'accountant'};
    return switch (this) {
      purchases =>
        running.contains(role) || permissions[accounting.key] == true,
      mail => running.contains(role),
      _ => false,
    };
  }

  bool isOn(String? role, Map<dynamic, dynamic> permissions) =>
      permissions[key] == true || comesWith(role, permissions);
}

/// Cómo se dice un rol, en todas las pantallas. Estaba copiado en cuatro, y a
/// quien en «Usuarios y roles» era gerente, Configuración le decía encargado.
String erpRoleLabel(String? role) => switch (role) {
      'owner' => 'Propietario',
      'admin' => 'Administrador',
      'manager' => 'Gerente',
      'cashier' => 'Cajero',
      'mechanic' => 'Mecánico',
      'accountant' => 'Contador',
      'employee' => 'Colaborador',
      null || '' => 'Sin rol',
      _ => role,
    };

/// Con qué parte una cuenta de este rol.
Map<String, bool> erpPermissionsForRole(String role) {
  final granted = switch (role) {
    'admin' || 'manager' => ErpPermission.values.toSet(),
    'accountant' => const {
        ErpPermission.accounting,
        ErpPermission.purchases,
        ErpPermission.mail,
      },
    'cashier' => const {ErpPermission.register, ErpPermission.createInvoices},
    _ => const <ErpPermission>{},
  };
  return {
    for (final permission in ErpPermission.values)
      permission.key: granted.contains(permission),
  };
}
