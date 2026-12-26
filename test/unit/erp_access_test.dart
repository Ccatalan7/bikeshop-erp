import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/access/erp_access.dart';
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
      '/website/orders',
      '/settings/users',
      '/settings/company',
      '/settings/backup',
      '/inventory/services/prices',
    ]) {
      expect(erpReaches(mechanic, closed), isFalse, reason: closed);
      expect(erpReaches(admin, closed), isTrue, reason: closed);
    }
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
      'supabase/migrations/20261226180000_each_account_reaches_its_permissions.sql',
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
    expect(rules, hasLength(5));
    String? inBase(String route) {
      for (final (pattern, permission) in rules) {
        if (pattern.hasMatch(route)) return permission;
      }
      return null;
    }

    const names = {
      ErpAccess.accounting: 'accounting',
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
    expect(accounting.reachableBy(mechanic), isNull);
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
    expect(tools(mechanic), contains(ToolbarTool.quickSale));
    expect(tools(mechanic), contains(ToolbarTool.tasks));
    expect(tools(_profile('mechanic')), isNot(contains(ToolbarTool.quickSale)));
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
      employeeLinkState: EmployeeLinkState.unlinked,
      employee: null,
    );
