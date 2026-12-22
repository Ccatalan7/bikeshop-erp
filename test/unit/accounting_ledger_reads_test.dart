import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/accounting/models/account.dart';
import 'package:vinabike_erp/modules/accounting/models/journal_entry.dart';
import 'package:vinabike_erp/modules/accounting/pages/account_ledger_page.dart';
import 'package:vinabike_erp/modules/accounting/services/journal_entry_service.dart';
import 'package:vinabike_erp/shared/services/database_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';
import 'package:vinabike_erp/shared/utils/chilean_utils.dart';

// El 2026-12-22 el saldo de una cuenta era la suma de sus últimas 100 líneas,
// el filtro de fecha no filtraba y el buscador de asientos miraba sólo los 100
// cargados, de más de cuatro mil.

class _Tenant extends TenantService {
  _Tenant()
      : super.testing(
          currentUserId: () => 'user-1',
          profileLookup: (_) async => const [],
        );

  @override
  Future<String?> getTenantId() async => 'tenant-1';
}

/// Contesta el mayor sin pasar por HTTP: el cliente decodifica una respuesta
/// grande en otro isolate, que el reloj de una prueba de pantalla no espera.
class _LedgerDb extends DatabaseService {
  _LedgerDb(this.page);

  final Map<String, dynamic> Function(int offset) page;
  final asked = <Map<String, dynamic>>[];

  @override
  Future<dynamic> rpc(String functionName,
      {Map<String, dynamic>? params}) async {
    expect(functionName, 'account_ledger_v1');
    asked.add(params!);
    return page(params['p_offset'] as int);
  }
}

void main() {
  final requests = <http.Request>[];
  late Object? Function(http.Request) answer;
  late DatabaseService db;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-publishable-key',
      httpClient: MockClient((_) async => http.Response('[]', 500)),
    );
  });

  setUp(() {
    requests.clear();
    db = DatabaseService(
      client: SupabaseClient(
        'http://127.0.0.1:54321',
        'test-publishable-key',
        httpClient: MockClient((request) async {
          requests.add(request);
          return http.Response(
            jsonEncode(answer(request)),
            200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
            request: request,
          );
        }),
      ),
      tenantService: _Tenant(),
    );
  });

  Map<String, dynamic> entry(String id, {String source = 'expenses'}) => {
        'id': id,
        'tenant_id': 'tenant-1',
        'entry_number': 'AC-$id',
        'entry_date': '2026-03-01',
        'description': 'Arriendo',
        'type': 'payment',
        'source_module': source,
        'status': 'posted',
        'total_debit': 10,
        'total_credit': 10,
      };

  test('el libro se busca en la base, por palabras, tipo y taller', () async {
    answer = (_) => const <Object>[];
    await JournalEntryService(db)
        .find(text: 'Galpón marzo', type: JournalEntryType.payment);
    final asked = requests.single.url.queryParametersAll;
    expect(requests.single.url.path, '/rest/v1/journal_entries');
    expect(asked['search_text'], ['match.galpon', 'match.marzo']);
    expect(asked['tenant_id'], ['eq.tenant-1']);
    expect(asked['or'],
        ['(entry_type.eq.payment,and(entry_type.is.null,type.eq.payment))']);
    expect(asked['order'], [
      'entry_date.desc.nullslast,entry_number.desc.nullslast,id.desc.nullslast'
    ]);
  });

  test('«Ver más» sigue la misma búsqueda', () async {
    answer = (request) => request.url.path.endsWith('journal_entries')
        ? [for (var i = 0; i < 100; i++) entry('$i-${requests.length}')]
        : const <Object>[];
    final service = JournalEntryService(db);
    await service.find(text: 'arriendo');
    expect(service.hasMore, isTrue);
    await service.loadMore();
    final pages = requests
        .where((request) => request.url.path.endsWith('journal_entries'))
        .map((request) => request.url.queryParameters)
        .toList();
    expect(pages.last['search_text'], 'match.arriendo');
    expect(pages.last['offset'], '100');
    expect(service.loadedCount, 200);
  });

  test('un manual revertido se sabe aunque su reverso no esté en la lista',
      () async {
    answer = (request) {
      if (request.url.queryParameters['select'] == 'reversal_of_id') {
        return const [
          {'reversal_of_id': 'uno'}
        ];
      }
      return request.url.path.endsWith('journal_entries')
          ? [entry('uno', source: 'Manual'), entry('dos', source: 'Manual')]
          : const <Object>[];
    };
    final service = JournalEntryService(db);
    await service.find(text: 'arriendo');
    expect(service.isReversed('uno'), isTrue);
    expect(service.isReversed('dos'), isFalse);
  });

  Map<String, dynamic> ledger(int offset, int count) => {
        'total': 150,
        'debit': 1500,
        'credit': 0,
        'balance': 1500,
        'rows': [
          for (var i = offset; i < offset + count; i++)
            {
              'id': 'line-$i',
              'entry_id': 'entry-$i',
              'entry_number': 'AC-${1000 - i}',
              'entry_date': '2026-05-30',
              'description': 'Venta $i',
              'debit': 10,
              'credit': 0,
            },
        ],
      };

  for (final size in const [Size(1280, 900), Size(390, 844)]) {
    testWidgets('la cuenta muestra los totales de la base a ${size.width}',
        (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final ledgerDb =
          _LedgerDb((offset) => ledger(offset, offset == 0 ? 100 : 50));
      await tester.pumpWidget(ChangeNotifierProvider<DatabaseService>.value(
        value: ledgerDb,
        child: const MaterialApp(
          home: AccountLedgerPage(
            account: Account(
              id: 'cash',
              tenantId: 'tenant-1',
              code: '1101',
              name: 'Caja',
              type: AccountType.asset,
              category: AccountCategory.currentAsset,
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      // Débitos y Saldo: 150 movimientos, con 100 cargados.
      expect(find.text(ChileanUtils.currencyFormat.format(1500)), findsNWidgets(2));
      expect(find.text('AC-1000'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.scrollUntilVisible(find.text('Ver más · 100 de 150'), 900,
          scrollable: find
              .byWidgetPredicate((widget) =>
                  widget is Scrollable &&
                  widget.axisDirection == AxisDirection.down)
              .first);
      await tester.tap(find.text('Ver más · 100 de 150'));
      await tester.pumpAndSettle();
      expect(ledgerDb.asked.last['p_offset'], 100);
      expect(tester.takeException(), isNull);
    });
  }
}
