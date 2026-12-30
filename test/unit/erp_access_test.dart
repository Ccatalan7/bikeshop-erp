import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/access/erp_access.dart';
import 'package:vinabike_erp/shared/access/erp_permissions.dart';
import 'package:vinabike_erp/shared/models/current_user_profile.dart';
import 'package:vinabike_erp/shared/navigation/settings_destinations.dart';
import 'package:vinabike_erp/shared/services/global_search/global_search_menu_source.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/widgets/expandable_menu_item.dart';
import 'package:vinabike_erp/shared/widgets/main_layout.dart';
import 'package:vinabike_erp/shared/widgets/toolbar_tool_presentation.dart';

/// Lo que cada cuenta puede abrir. La base cierra lo mismo
/// (`supabase/tests/each_account_reaches_its_permissions.sql`).
void main() {
  final admin = _profile('admin');
  final mechanic = _profile('mechanic', {'access_pos': true});
  final counter = _profile('cashier', {
    'access_pos': true,
    'create_invoices': true,
    'access_purchases': true,
  });

  test('lo que en el computador del taller abre sólo quien se confirmó', () {
    for (final private in [
      '/hr/payroll',
      '/hr/payroll/reconcile?x=1',
      '/hr/employees/1',
      '/hr/attendances',
      '/accounting',
      '/accounting/bank-reconciliation',
      '/accounting/available',
      '/accounting/reports/income-statement',
      '/tax-reports/f29',
      '/sales/reports',
      '/settings/users',
    ]) {
      expect(erpIsPrivate(private), isTrue, reason: private);
    }
    // El trabajo del mesón no pide la huella de nadie.
    for (final open in [
      '/dashboard',
      '/taller/pegas/1',
      '/sales/invoices/1',
      '/sales/payments',
      '/pos',
      '/accounting/cash',
      '/accounting/cash/count',
      '/accounting/expenses/new',
      '/purchases/box',
      '/hr/kiosk',
      '/settings/payment-terminals',
      '/settings/entrar/1',
    ]) {
      expect(erpIsPrivate(open), isFalse, reason: open);
    }
  });

  test('un mecánico trabaja en el taller y no ve lo sensible', () {
    for (final open in [
      '/dashboard',
      '/taller/pegas',
      '/taller/pegas/123',
      '/taller/bicicletas',
      '/clientes/abc',
      '/inventory/products',
      '/sales/invoices',
      '/sales/quotes',
      '/purchases/box',
      '/purchases/box?supplier=1',
      '/pos',
      '/accounting/cash',
      '/chat',
      '/settings',
      '/settings/profile',
      // Un pedido de la web lo prepara quien esté en el mesón.
      '/website/orders',
      '/website/orders?order=7',
    ]) {
      expect(erpReaches(mechanic, open), isTrue, reason: open);
    }
    for (final closed in [
      '/hr/payroll',
      '/hr/employees',
      '/hr/contracts/1',
      '/accounting/bank-reconciliation',
      '/accounting/cash/day-close',
      '/accounting/expenses',
      '/tax-reports/f29',
      '/purchases',
      '/purchases/suppliers',
      '/purchases/payments/9',
      '/sales/payments',
      '/sales/reports',
      '/mail',
      '/website',
      '/settings/users',
      '/settings/company',
      '/settings/backup',
      '/inventory/services/prices',
    ]) {
      expect(erpReaches(mechanic, closed), isFalse, reason: closed);
      expect(erpReaches(admin, closed), isTrue, reason: closed);
    }
  });

  test('quien lleva el mesón compra y anota gastos sin llevar los libros', () {
    for (final open in [
      '/purchases',
      '/purchases/needs',
      '/purchases/cart/9',
      '/purchases/new',
      '/purchases/suppliers/9',
      '/purchases/payments',
      '/accounting/expenses',
      '/accounting/expenses/new',
      '/accounting/expenses/9/edit',
      '/accounting/cash/count',
      '/website/orders',
      '/pos',
    ]) {
      expect(erpReaches(counter, open), isTrue, reason: open);
    }
    for (final closed in [
      '/accounting',
      '/accounting/available',
      '/accounting/months',
      '/accounting/bank-reconciliation',
      '/accounting/expense-categories',
      '/accounting/cash/day-close',
      '/hr/payroll',
      '/hr/employees',
      '/tax-reports/f29',
      '/sales/payments',
      '/sales/reports',
      '/mail',
      '/website',
      '/settings/users',
    ]) {
      expect(erpReaches(counter, closed), isFalse, reason: closed);
    }
  });

  test('la app y el servidor conocen los mismos permisos y la misma partida',
      () {
    final server = File('supabase/functions/admin-user-management/index.ts')
        .readAsStringSync();
    List<String> quoted(String text) => [
          for (final match in RegExp(r'"([a-z_]+)"').allMatches(text))
            match.group(1)!,
        ];
    final keys = quoted(RegExp(
      r'const canonicalPermissionKeys = \[([\s\S]*?)\] as const',
    ).firstMatch(server)!.group(1)!);
    expect([for (final p in ErpPermission.values) p.key], keys);

    final grants = RegExp(r'const roleGrants[^=]*= \{([\s\S]*?)\n\};')
        .firstMatch(server)!
        .group(1)!;
    for (final role in [
      'admin',
      'manager',
      'cashier',
      'mechanic',
      'accountant'
    ]) {
      final line = RegExp('^  $role: (.+),\$', multiLine: true)
          .firstMatch(grants)!
          .group(1)!;
      final granted = line == 'canonicalPermissionKeys' ? keys : quoted(line);
      expect(
        [
          for (final entry in erpPermissionsForRole(role).entries)
            if (entry.value) entry.key,
        ],
        unorderedEquals(granted),
        reason: role,
      );
    }
  });

  test('un permiso que ya viene con otra cosa se muestra puesto', () {
    expect(ErpPermission.purchases.isOn('admin', const {}), isTrue);
    expect(
      ErpPermission.purchases.isOn('mechanic', {'access_accounting': true}),
      isTrue,
    );
    expect(ErpPermission.purchases.isOn('cashier', const {}), isFalse);
    expect(ErpPermission.mail.isOn('cashier', const {}), isFalse);
    expect(ErpPermission.mail.isOn('cashier', {'read_mail': true}), isTrue);
    expect(ErpPermission.accounting.isOn('admin', const {}), isFalse,
        reason: 'los de siempre dicen lo que está guardado');
  });

  test('cada permiso abre lo suyo, y sin perfil todavía se ofrece', () {
    expect(erpReaches(_profile('mechanic'), '/pos'), isFalse);
    expect(erpReaches(_profile('cashier'), '/pos'), isTrue);
    expect(erpReaches(_profile('accountant'), '/hr/payroll'), isTrue);
    expect(erpReaches(_profile('accountant'), '/hr/employees'), isFalse);
    expect(erpReaches(_profile('manager'), '/hr/employees'), isTrue);
    expect(
      erpReaches(
          _profile('mechanic', {'access_accounting': true}), '/purchases'),
      isTrue,
    );
    expect(erpReaches(null, '/hr/payroll'), isTrue);
  });

  test('un aviso lo ve quien puede abrir la pantalla a la que lleva', () {
    final sql = File(
      'supabase/migrations/20261230110000_who_buys_does_not_need_the_books.sql',
    ).readAsStringSync();
    final body = RegExp(
      r'function public\.erp_notice_permission_internal\(p_route text\)'
      r'[\s\S]*?select case([\s\S]*?)end\n',
    ).firstMatch(sql)!.group(1)!;
    final rules = [
      for (final match
          in RegExp(r"p_route ~ '([^']+)' then (?:'(\w+)'|null)").allMatches(
        body,
      ))
        (RegExp(match.group(1)!), match.group(2)),
    ];
    expect(rules, hasLength(6));
    String? inBase(String route) {
      for (final (pattern, permission) in rules) {
        if (pattern.hasMatch(route)) return permission;
      }
      return null;
    }

    const names = {
      ErpAccess.accounting: 'accounting',
      ErpAccess.purchases: 'purchases',
      ErpAccess.people: 'users',
      ErpAccess.settings: 'settings',
      ErpAccess.mail: 'mail',
    };
    for (final route in [
      '/accounting/bank-reconciliation',
      '/tax-reports/f29',
      '/purchases/123',
      '/purchases/box/9',
      '/hr/payroll/5',
      '/hr/employees/5',
      '/sales/payments/3',
      '/sales/invoices/3',
      '/website/orders/7',
      '/website/pages',
      '/taller/claude',
      '/taller/pegas/1',
      '/mail/2',
      '/settings/users',
      '/chat/500',
      '/clientes/8',
    ]) {
      expect(names[erpAccessOf(route)], inBase(route), reason: route);
    }
  });

  test('ningún módulo del menú se le ofrece vacío', () {
    const purchases = AppDestinationModule(
      key: 'purchases',
      title: 'Compras',
      icon: Icons.circle,
      activeIcon: Icons.circle,
      items: [
        MenuSubItem(
            icon: Icons.circle, title: '/purchases', route: '/purchases'),
        MenuSubItem(
            icon: Icons.circle,
            title: '/purchases/suppliers',
            route: '/purchases/suppliers'),
      ],
    );
    const sales = AppDestinationModule(
      key: 'sales',
      title: 'Ventas',
      icon: Icons.circle,
      activeIcon: Icons.circle,
      items: [
        MenuSubItem(
            icon: Icons.circle,
            title: '/sales/invoices',
            route: '/sales/invoices'),
        MenuSubItem(
            icon: Icons.circle,
            title: '/sales/payments',
            route: '/sales/payments'),
      ],
    );
    const accounting = AppDestinationModule(
      key: 'accounting',
      title: 'Contabilidad',
      icon: Icons.circle,
      activeIcon: Icons.circle,
      items: [
        MenuSubItem(
            icon: Icons.circle,
            title: '/accounting/cash',
            route: '/accounting/cash')
      ],
    );
    expect(purchases.reachableBy(mechanic), isNull);
    expect(purchases.reachableBy(counter), same(purchases));
    expect(accounting.reachableBy(mechanic), isNull);
    expect(accounting.reachableBy(counter), isNull);
    expect(
      sales.reachableBy(mechanic)!.items.map((item) => item.route),
      ['/sales/invoices'],
    );
    expect(identical(sales.reachableBy(admin), sales), isTrue);
  });

  test('los paneles de la derecha siguen la misma regla', () {
    List<ToolbarTool> tools(CurrentUserProfile profile) =>
        resolveVisibleToolbarTools(
          canManageHr: false,
          performanceEnabled: false,
          performancePinned: false,
          profile: profile,
        );
    expect(tools(admin), contains(ToolbarTool.purchases));
    expect(tools(mechanic), isNot(contains(ToolbarTool.purchases)));
    expect(tools(mechanic), isNot(contains(ToolbarTool.expenses)));
    expect(
      tools(counter),
      containsAll([ToolbarTool.purchases, ToolbarTool.expenses]),
    );
    expect(tools(mechanic), contains(ToolbarTool.quickSale));
    expect(tools(mechanic), contains(ToolbarTool.tasks));
    expect(tools(_profile('mechanic')), isNot(contains(ToolbarTool.quickSale)));
  });

  test('el reloj control es de todo el que trabaja en el taller', () {
    bool offers(CurrentUserProfile profile) => resolveVisibleToolbarTools(
          canManageHr: false,
          performanceEnabled: false,
          performancePinned: false,
          profile: profile,
        ).contains(ToolbarTool.kiosk);
    expect(offers(_profile('mechanic', const {}, _employee('active'))), isTrue);
    expect(offers(admin), isTrue, reason: 'maneja personal');
    expect(
      offers(_profile('mechanic', const {}, _employee('inactive'))),
      isFalse,
    );
    expect(offers(_profile('accountant')), isFalse,
        reason: 'no tiene ficha de trabajador');
  });

  test('el buscador no ofrece una página de Configuración sin permiso', () {
    final ids = buildGlobalSearchMenuEntries(
      modules: const [],
      fixedModules: const [],
      canManageUsers: false,
      reaches: (route) => erpReaches(mechanic, route),
    ).map((entry) => entry.id).toSet();
    expect(ids, isNot(contains('menu:/settings/backup')));
    expect(ids, isNot(contains('menu:/settings/company')));
    final open = [
      for (final section in kSettingsSections)
        for (final page in section.pages)
          if (!page.managersOnly && erpReaches(mechanic, page.route))
            page.route,
    ];
    expect(open, isNotEmpty);
    expect(ids, containsAll(open.map((route) => 'menu:$route')));
  });
}

CurrentUserProfile _profile(
  String role, [
  Map<String, bool> permissions = const {},
  CurrentEmployeeProfile? employee,
]) =>
    CurrentUserProfile(
      userId: 'user-a',
      email: 'user@example.com',
      emailVerified: true,
      displayName: 'Usuario',
      tenantId: 'tenant-a',
      tenantName: 'Vinabike',
      tenantSubdomain: 'vinabike',
      role: role,
      permissions: permissions,
      employeeLinkState: employee == null
          ? EmployeeLinkState.unlinked
          : EmployeeLinkState.linked,
      employee: employee,
    );

CurrentEmployeeProfile _employee(String status) => CurrentEmployeeProfile(
      id: 'employee-a',
      fullName: 'Persona Ejemplo',
      employeeNumber: '1',
      email: null,
      rut: null,
      jobTitle: 'Mecánica',
      departmentName: null,
      status: status,
      photoUrl: null,
      phone: null,
      address: null,
      city: null,
      emergencyContactName: null,
      emergencyContactPhone: null,
      updatedAt: DateTime.utc(2026, 12, 1),
    );
