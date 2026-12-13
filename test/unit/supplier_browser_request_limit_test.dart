import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_supplier_store_browser_tool.dart';

/// El gateway le pide a la app que lea tiendas en su navegador, y la app
/// descarta entero, sin anotar nada, un pedido con más tiendas de las que
/// acepta. El 2026-12-13 el gateway mandó seis en un pedido: la app aceptaba
/// cinco, no leyó ninguna y el asistente esperó 40 s para decir «se está
/// leyendo». Los dos números viven en lenguajes distintos; esta prueba los
/// compara.
void main() {
  final executor = File('supabase/functions/_shared/ai_agent/tool_executor.ts')
      .readAsStringSync();

  int gatewayStoresPerRequest() {
    final match = RegExp(
      r'^const SUPPLIER_BROWSER_MAX_STORES_PER_REQUEST = (\d+);$',
      multiLine: true,
    ).firstMatch(executor);
    expect(match, isNotNull,
        reason: 'El gateway tiene que partir los pedidos con un tope fijo.');
    return int.parse(match!.group(1)!);
  }

  test('the gateway never sends the app more stores than it accepts', () {
    expect(
      gatewayStoresPerRequest(),
      lessThanOrEqualTo(SupplierStoreBrowserRequest.maxStores),
    );
  });

  test('the gateway keeps to what installed apps accept', () {
    // La 1.0.104 y las anteriores aceptan cinco. Subir el tope del gateway
    // exige que ninguna app instalada sea anterior a la que acepta más.
    const installedAppsAcceptAtMost = 5;
    expect(gatewayStoresPerRequest(),
        lessThanOrEqualTo(installedAppsAcceptAtMost));
  });

  test('a request is split, never cut to the first stores', () {
    final request = executor.substring(
      executor.indexOf('  request(plans: readonly StorePlan[]): void {'),
      executor.indexOf('  async collect(): Promise<Map<string, JsonObject>> {'),
    );
    expect(
      request,
      contains('start += SUPPLIER_BROWSER_MAX_STORES_PER_REQUEST'),
    );
  });
}
