import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/services/global_search/global_search_engine.dart';
import 'package:vinabike_erp/shared/services/global_search/global_search_entry.dart';
import 'package:vinabike_erp/shared/services/global_search/global_search_query.dart';
import 'package:vinabike_erp/shared/services/global_search/global_search_usage.dart';
import 'package:vinabike_erp/shared/utils/bike_finder_search.dart';

/// Los identificadores de este archivo son los **formatos reales de
/// producción**: `FV-01035`, `PG-00570`, `GTO-00510` y SKU de cinco dígitos
/// sin prefijo. Los nombres de personas y empresas son inventados.
void main() {
  final now = DateTime.utc(2026, 12, 18, 12);

  GlobalSearchEntry menu(
    String title,
    String module,
    String route, {
    bool frontDoor = false,
    String? toolKey,
    Set<String> otherNames = const <String>{},
  }) {
    Set<String> words(String value) => normalizeBikeFinderSearch(value)
        .split(RegExp(r'[^a-z0-9]+'))
        .where((word) => word.isNotEmpty)
        .toSet();
    return GlobalSearchEntry(
      kind: GlobalSearchKind.menu,
      id: 'menu:$route',
      title: title,
      subtitle: module,
      route: route,
      moduleWords: words(module),
      modulePhrase: globalSearchPhraseOf(module),
      isModuleFrontDoor: frontDoor,
      alsoNamed: otherNames,
      fields: [
        BikeFinderSearchField(title, weight: 130),
        for (final name in otherNames) BikeFinderSearchField(name, weight: 112),
        BikeFinderSearchField(module, weight: 65),
        BikeFinderSearchField(
          <String>[route, if (toolKey != null) toolKey].join(' '),
          weight: 55,
        ),
      ],
    );
  }

  GlobalSearchEntry action(String title, String module, String route) {
    return GlobalSearchEntry(
      kind: GlobalSearchKind.action,
      id: 'action:$route',
      title: title,
      subtitle: module,
      route: route,
      fields: [
        BikeFinderSearchField(title, weight: 130),
        BikeFinderSearchField(module, weight: 65),
      ],
    );
  }

  final payroll = menu('Nóminas', 'RR.HH.', '/hr/payroll',
      otherNames: {'Liquidaciones', 'Sueldos'});
  final customersList = menu('Lista de clientes', 'Clientes', '/clientes',
      frontDoor: true);
  final newInvoice = action('Nueva factura', 'Ventas', '/sales/invoices/new');
  final newCustomer = action('Nuevo cliente', 'Clientes', '/clientes/nuevo');
  final salesInvoices = menu('Facturas de venta', 'Ventas', '/sales/invoices',
      frontDoor: true);
  final purchaseInvoices = menu('Facturas de compra', 'Compras', '/purchases',
      otherNames: {'Documentos de compra', 'Facturas recibidas'});
  final needs = menu('Lo que no puede faltar', 'Compras', '/purchases/needs',
      frontDoor: true);
  final expensesList = menu('Gastos', 'Contabilidad', '/accounting/expenses');
  final available = menu('Disponible', 'Contabilidad', '/accounting/available',
      otherNames: {'Plata para comprar', 'Cuanto puedo gastar'});

  final bruno = GlobalSearchEntry(
    kind: GlobalSearchKind.customer,
    id: 'customer:c-1',
    title: 'Bruno Ejemplo',
    subtitle: '+56 9 8765 4321',
    identifier: '11.111.111-1',
    otherKeys: const {'987654321'},
    route: '/clientes/c-1',
    updatedAt: DateTime.utc(2026, 9, 10),
    fields: const [
      BikeFinderSearchField('Bruno Ejemplo', weight: 135),
      BikeFinderSearchField('11111111 1', weight: 130),
      BikeFinderSearchField('987654321', weight: 128),
    ],
  );

  final invoice = GlobalSearchEntry(
    kind: GlobalSearchKind.salesInvoice,
    id: 'sales_invoice:i-1',
    title: 'FV-01035',
    subtitle: 'Bruno Ejemplo · 12 sep',
    identifier: 'FV-01035',
    isDocument: true,
    amount: 52000,
    route: '/sales/invoices/i-1',
    updatedAt: DateTime.utc(2026, 9, 12),
    fields: const [
      BikeFinderSearchField('FV-01035', weight: 140),
      BikeFinderSearchField('Bruno Ejemplo', weight: 115),
    ],
  );

  final job = GlobalSearchEntry(
    kind: GlobalSearchKind.job,
    id: 'mechanic_job:j-1',
    title: 'PG-01035',
    subtitle: 'Bruno Ejemplo · Oxford South',
    identifier: 'PG-01035',
    isDocument: true,
    route: '/taller/pegas/j-1',
    updatedAt: DateTime.utc(2026, 9, 14),
    fields: const [
      BikeFinderSearchField('PG-01035', weight: 140),
      BikeFinderSearchField('Oxford South', weight: 110),
    ],
  );

  final chain = GlobalSearchEntry(
    kind: GlobalSearchKind.product,
    id: 'product:p-1',
    title: 'Cadena KMC X11 116L',
    subtitle: 'SKU 16448 · 7 en stock',
    identifier: '16448',
    route: '/inventory/products/p-1/edit',
    updatedAt: DateTime.utc(2026, 9, 1),
    fields: const [
      BikeFinderSearchField('Cadena KMC X11 116L', weight: 135),
      BikeFinderSearchField('16448', weight: 140),
    ],
  );

  final sameNumberInvoice = GlobalSearchEntry(
    kind: GlobalSearchKind.salesInvoice,
    id: 'sales_invoice:i-2',
    title: 'FV-16448',
    identifier: 'FV-16448',
    isDocument: true,
    route: '/sales/invoices/i-2',
    fields: const [BikeFinderSearchField('FV-16448', weight: 140)],
  );

  // El caso que reportó el dueño: `pos` contestaba postizas antes que el módulo.
  final posModule = menu('Panel POS', 'POS', '/pos', frontDoor: true);

  // El módulo Taller, tal como lo publica el modelo de navegación: Trabajos es
  // su primera pantalla. El Manual del taller lleva «taller» en el título.
  final jobsList = menu('Trabajos', 'Taller', '/taller/pegas', frontDoor: true);
  final bikesList =
      menu('Bicicletas registradas', 'Taller', '/taller/bicicletas');
  final workshopCalendar = menu('Calendario', 'Taller', '/taller/calendario');
  final manual = menu('Manual del taller', 'Taller', '/taller/manual');

  // Una herramienta del rail: su rótulo no dice «notificaciones», su clave sí.
  final dailySummary = menu(
    'Resumen diario',
    'Comunicación',
    'tool:notifications',
    toolKey: 'notifications',
  );
  final postiza = GlobalSearchEntry(
    kind: GlobalSearchKind.product,
    id: 'product:p-2',
    title: 'Postiza Padro',
    subtitle: 'SKU NNV136 · Sin stock',
    identifier: 'NNV136',
    route: '/inventory/products/p-2/edit',
    updatedAt: DateTime.utc(2026, 9, 2),
    fields: const [
      BikeFinderSearchField('Postiza Padro', weight: 135),
      BikeFinderSearchField('NNV136', weight: 140),
    ],
  );

  final entries = <GlobalSearchEntry>[
    posModule,
    postiza,
    jobsList,
    bikesList,
    workshopCalendar,
    manual,
    dailySummary,
    payroll,
    customersList,
    newInvoice,
    newCustomer,
    salesInvoices,
    purchaseInvoices,
    needs,
    expensesList,
    available,
    bruno,
    invoice,
    job,
    chain,
    sameNumberInvoice,
  ];

  GlobalSearchOutcome search(
    String input, {
    GlobalSearchUsage usage = GlobalSearchUsage.empty,
    List<GlobalSearchEntry>? from,
  }) {
    return rankGlobalSearch(
      query: GlobalSearchQuery.parse(input),
      entries: from ?? entries,
      usage: usage,
      now: now,
    );
  }

  String? firstId(String input, {GlobalSearchUsage? usage}) {
    final outcome = search(input, usage: usage ?? GlobalSearchUsage.empty);
    return outcome.isEmpty ? null : outcome.flattened.first.entry.id;
  }

  group('lo que el operador teclea', () {
    test('sin tilde y con un error encuentra el módulo', () {
      expect(firstId('nomina'), payroll.id);
      expect(firstId('nominas'), payroll.id);
      expect(firstId('nóminas'), payroll.id);
    });

    test('una sola letra no dispara la lista', () {
      expect(search('n').isEmpty, isTrue);
      expect(search('').isEmpty, isTrue);
    });

    test('el número suelto encuentra el documento de cualquier familia', () {
      final ids = search('1035').flattened.map((r) => r.entry.id).toList();
      expect(ids, containsAll(<String>[invoice.id, job.id]));
    });

    test('el prefijo tecleado elige la familia', () {
      expect(firstId('fv 1035'), invoice.id);
      expect(firstId('FV-01035'), invoice.id);
      expect(firstId('pg 1035'), job.id);
    });

    test('el SKU exacto gana al documento con el mismo número', () {
      expect(firstId('16448'), chain.id);
      final ids = search('16448').flattened.map((r) => r.entry.id).toList();
      expect(ids.indexOf(sameNumberInvoice.id), greaterThan(0));
    });

    test('el RUT completo lleva al cliente', () {
      expect(firstId('11.111.111-1'), bruno.id);
      expect(firstId('111111111'), bruno.id);
    });

    test('el teléfono lleva al cliente', () {
      expect(firstId('987654321'), bruno.id);
    });

    test('un nombre gana al menú que lo contiene', () {
      expect(firstId('bruno'), bruno.id);
    });

    test('una palabra entera gana a ser el principio de otra más larga', () {
      expect(firstId('pos'), posModule.id);
    });

    test('la regla es nombrar, no el caso POS', () {
      expect(firstId('nominas'), payroll.id);
      expect(firstId('lista de clientes'), customersList.id);
    });

    test('un destino a medio escribir se ofrece mientras se escribe', () {
      expect(firstId('posti'), postiza.id);
      expect(firstId('pan'), posModule.id);
    });

    test('nombrar no le gana a un identificador exacto', () {
      expect(firstId('16448'), chain.id);
      expect(firstId('nnv136'), postiza.id);
    });
  });

  group('nombrar el módulo, no la pantalla', () {
    test('«taller» abre Trabajos, no el Manual del taller', () {
      // 2026-12-18: con bonos sumados, el Manual (415) le ganaba a Trabajos
      // (290) porque «taller» es una palabra de su título.
      expect(firstId('taller'), jobsList.id);
      final ids = search('taller').flattened.map((r) => r.entry.id).toList();
      expect(ids, contains(manual.id));
    });

    test('nombrar la pantalla entera le gana a nombrar el módulo', () {
      expect(firstId('manual del taller'), manual.id);
      expect(firstId('manual taller'), manual.id);
      expect(firstId('calendario'), workshopCalendar.id);
    });

    test('«compras» abre la puerta del módulo', () {
      expect(firstId('compras'), needs.id);
    });
  });

  group('una pantalla responde a todos sus nombres', () {
    test('el título entero, con o sin plural y sin palabras vacías', () {
      expect(firstId('facturas de compra'), purchaseInvoices.id);
      expect(firstId('factura de compra'), purchaseInvoices.id);
      expect(firstId('facturas compra'), purchaseInvoices.id);
    });

    test('el nombre que tuvo sigue llevando a ella', () {
      // El caso del dueño: «Facturas de compra» se llamó «Documentos de
      // compra» en octubre y escribir el otro nombre no la encontraba.
      expect(firstId('documentos de compra'), purchaseInvoices.id);
      expect(firstId('liquidaciones'), payroll.id);
    });

    test('cómo se la pide en el taller', () {
      expect(firstId('plata para comprar'), available.id);
      expect(firstId('cuánto puedo gastar'), available.id);
    });

    test('la palabra de la ruta encuentra la pantalla', () {
      expect(firstId('pegas'), jobsList.id);
    });

    test('la clave técnica encuentra una herramienta sin ese rótulo', () {
      expect(firstId('notifi'), dailySummary.id);
      expect(firstId('notificaciones'), dailySummary.id);
    });
  });

  group('pedir hacer algo', () {
    test('«nueva factura» ejecuta en vez de navegar', () {
      expect(firstId('nueva factura'), newInvoice.id);
    });

    test('el verbo del taller también cuenta', () {
      expect(firstId('hacer una factura'), newInvoice.id);
      expect(firstId('crear cliente'), newCustomer.id);
    });

    test('«clientes» a secas sigue siendo navegar', () {
      expect(firstId('clientes'), customersList.id);
    });

    test('«abrir» es navegar, no crear', () {
      expect(GlobalSearchQuery.parse('abrir facturas').looksLikeCreate, isFalse);
      expect(firstId('abrir facturas'), isNot(newInvoice.id));
    });
  });

  group('lo que trae el servidor', () {
    // Una contraparte que llegó por la cartola sólo con su nombre.
    final landlord = GlobalSearchEntry(
      kind: GlobalSearchKind.supplier,
      id: 'supplier:s-1',
      title: 'Arrendadora Ejemplo',
      emphasis: '3 gastos · \$973.450',
      route: '/purchases/suppliers/s-1',
      fromServer: true,
      fields: const [BikeFinderSearchField('Arrendadora Ejemplo', weight: 135)],
    );
    GlobalSearchEntry rent(String number, int month, int amount) =>
        GlobalSearchEntry(
          kind: GlobalSearchKind.expense,
          id: 'expense:$number',
          title: 'Arriendo · mes $month',
          identifier: number,
          isDocument: true,
          amount: amount,
          occurredAt: DateTime.utc(2026, month, 5),
          route: '/accounting/expenses/$number',
          fromServer: true,
          fields: [
            BikeFinderSearchField(number, weight: 140),
            const BikeFinderSearchField('Arrendadora Ejemplo', weight: 120),
            const BikeFinderSearchField('Arriendo', weight: 100),
          ],
        );
    final october = rent('GTO-90001', 10, 400000);
    final november = rent('GTO-90002', 11, 450000);
    final december = rent('GTO-90003', 12, 123450);
    final server = <GlobalSearchEntry>[
      expensesList,
      landlord,
      october,
      november,
      december,
    ];

    test('el nombre trae la ficha primero y sus gastos detrás, por fecha', () {
      final outcome = search('arrendadora', from: server);
      expect(outcome.flattened.first.entry.id, landlord.id);
      final expenses = outcome.groups
          .firstWhere((g) => g.kind == GlobalSearchKind.expense)
          .results
          .map((r) => r.entry.id)
          .toList();
      expect(expenses, [december.id, november.id, october.id]);
    });

    test('la cuenta del grupo es la del servidor, no las filas que llegaron',
        () {
      final outcome = rankGlobalSearch(
        query: GlobalSearchQuery.parse('arrendadora'),
        entries: server,
        totals: const {GlobalSearchKind.expense: 15},
        now: now,
      );
      final group =
          outcome.groups.firstWhere((g) => g.kind == GlobalSearchKind.expense);
      expect(group.totalCount, 15);
      expect(group.hasMore, isTrue);
      // Con una respuesta clara arriba, los demás grupos van con tres filas.
      expect(group.results.length, kGlobalSearchRelatedLimit);
      expect(outcome.totalCount, 16);
    });

    test('una clase con su contraparte deja sólo esa clase, por fecha', () {
      final outcome = search('gastos arrendadora', from: server);
      expect(outcome.flattened.first.entry.id, december.id);
      expect(
        outcome.flattened.first.tier,
        GlobalSearchTier.determined,
      );
    });

    test('un monto encuentra el gasto aunque su texto no lo diga', () {
      final outcome = search('\$123.450', from: server);
      expect(outcome.flattened.first.entry.id, december.id);
      expect(outcome.flattened.first.tier, GlobalSearchTier.determined);
    });

    test('aprender el gasto abierto no lo vuelve el más nuevo', () {
      var usage = GlobalSearchUsage.empty;
      for (var i = 0; i < 6; i++) {
        usage = usage.recording(october.id,
            now: now, query: 'gastos arrendadora');
      }
      final outcome = search('gastos arrendadora', from: server, usage: usage);
      // Seis elecciones lo vuelven el atajo de esa persona: va primero.
      expect(outcome.flattened.first.entry.id, october.id);
      // Y con una sola, la lista sigue por fecha.
      final once = GlobalSearchUsage.empty
          .recording(october.id, now: now, query: 'gastos arrendadora');
      expect(
        search('gastos arrendadora', from: server, usage: once)
            .flattened
            .first
            .entry
            .id,
        december.id,
      );
    });
  });

  group('aprender del uso', () {
    GlobalSearchUsage taught(String query, GlobalSearchEntry entry, int times) {
      var usage = GlobalSearchUsage.empty;
      for (var i = 0; i < times; i++) {
        usage = usage.recording(entry.id, now: now, query: query);
      }
      return usage;
    }

    test('elegir con una palabra la premia dentro de su nivel', () {
      final usage = taught('nom', payroll, 1);
      expect(
        usage.bonusWithinTier(payroll.id, query: 'nom', now: now),
        greaterThan(0),
      );
      expect(
        usage.bonusWithinTier(payroll.id, query: 'nom', now: now),
        lessThanOrEqualTo(GlobalSearchUsage.maxWithinTierBonus),
      );
    });

    test('lo aprendido orienta ya mientras se escribe', () {
      final usage = taught('taller', jobsList, 2);
      final partial =
          usage.bonusWithinTier(jobsList.id, query: 'tall', now: now);
      final full =
          usage.bonusWithinTier(jobsList.id, query: 'taller', now: now);
      expect(partial, greaterThan(0));
      expect(full, greaterThan(partial));
    });

    test('una sola elección no tapa un nombre literal', () {
      expect(firstId('pos', usage: taught('pos', postiza, 1)), posModule.id);
    });

    test('insistir sí cambia el resultado: es el atajo de esa persona', () {
      expect(firstId('pos', usage: taught('pos', postiza, 4)), postiza.id);
      expect(firstId('pos', usage: taught('pos', postiza, 2)), postiza.id);
    });

    test('lo aprendido no tapa un identificador exacto', () {
      expect(firstId('16448', usage: taught('16448', postiza, 6)), chain.id);
      expect(
        firstId('16448', usage: taught('16448', sameNumberInvoice, 6)),
        chain.id,
      );
    });

    test('lo escrito antes de reformular también enseña', () {
      final usage = GlobalSearchUsage.empty.recording(
        expensesList.id,
        now: now,
        query: 'gastos',
        previousQuery: 'lo del arriendo',
      );
      // «lo del arriendo» no calza con ningún texto, y ahora trae Gastos.
      expect(firstId('lo del arriendo', usage: usage), expensesList.id);
    });

    test('una consulta con forma de dato personal no se guarda', () {
      final usage = GlobalSearchUsage.empty
          .recording(bruno.id, now: now, query: '11.111.111-1')
          .recording(bruno.id, now: now, query: '+56 9 8765 4321')
          .recording(invoice.id, now: now, query: '\$52.000');
      expect(usage.choices, isEmpty);
      expect(usage.stats, isNotEmpty);
    });

    test('el vocabulario sobrevive al archivo y vence con el tiempo', () {
      final usage = taught('taller', jobsList, 2);
      final decoded = GlobalSearchUsage.decode(usage.encode());
      expect(decoded.isShortcut('taller', jobsList.id, now: now), isTrue);
      final later = now.add(const Duration(days: 121));
      expect(decoded.isShortcut('taller', jobsList.id, now: later), isFalse);
      expect(decoded.pruned(now: later).choices, isEmpty);
    });
  });

  group('la costumbre desempata, no manda', () {
    test('un destino usado sube entre parecidos', () {
      final usage = GlobalSearchUsage.empty
          .recording(customersList.id, now: now)
          .recording(customersList.id, now: now);
      expect(
        usage.bonusWithinTier(customersList.id, query: 'cl', now: now),
        greaterThan(0),
      );
    });

    test('la costumbre no tapa un identificador exacto', () {
      var usage = GlobalSearchUsage.empty;
      for (var i = 0; i < 10; i++) {
        usage = usage.recording(postiza.id, now: now);
      }
      expect(firstId('16448', usage: usage), chain.id);
    });

    test('lo que no se abre hace meses deja de pesar', () {
      final usage = GlobalSearchUsage.empty.recording(
        payroll.id,
        now: now.subtract(const Duration(days: 200)),
      );
      expect(usage.bonusWithinTier(payroll.id, query: '', now: now), 0);
      expect(usage.pruned(now: now).stats, isEmpty);
    });

    test('sobrevive un archivo corrupto', () {
      expect(GlobalSearchUsage.decode('{"x":').stats, isEmpty);
      expect(GlobalSearchUsage.decode(null).stats, isEmpty);
      final usage = GlobalSearchUsage.empty.recording('a', now: now);
      expect(GlobalSearchUsage.decode(usage.encode()).stats['a']?.count, 1);
    });
  });

  group('orden y agrupación', () {
    test('el grupo se ordena por su mejor fila', () {
      final outcome = search('bruno');
      expect(outcome.groups.first.kind, GlobalSearchKind.customer);
    });

    test('dos consultas iguales dan exactamente el mismo orden', () {
      final first = search('taller').flattened.map((r) => r.entry.id).toList();
      final second = search('taller').flattened.map((r) => r.entry.id).toList();
      expect(first, second);
    });

    test('mismas frases con y sin plural', () {
      expect(samePhrase('factura compra', 'facturas compra'), isTrue);
      expect(samePhrase('proveedor', 'proveedores'), isTrue);
      expect(samePhrase('cliente', 'clientes'), isTrue);
      expect(samePhrase('manual taller', 'taller'), isFalse);
    });
  });

  group('forma de la consulta', () {
    test('lee el documento de las tres maneras en que se escribe', () {
      expect(GlobalSearchQuery.parse('FV-01035').documentNumber, 1035);
      expect(GlobalSearchQuery.parse('fv 1035').documentPrefix, 'fv');
      expect(GlobalSearchQuery.parse('1035').documentPrefix, isNull);
      expect(GlobalSearchQuery.parse('1035').documentNumber, 1035);
    });

    test('un prefijo que no es nuestro no se inventa', () {
      expect(GlobalSearchQuery.parse('xx-1035').documentPrefix, isNull);
    });

    test('lee RUT y teléfono chilenos', () {
      expect(GlobalSearchQuery.parse('11.111.111-1').rut, '111111111');
      expect(GlobalSearchQuery.parse('+56 9 8765 4321').phone, '987654321');
      expect(GlobalSearchQuery.parse('987654321').phone, '987654321');
    });

    test('separa el verbo del sustantivo', () {
      expect(
          GlobalSearchQuery.parse('hacer una factura').createNoun, 'factura');
      expect(GlobalSearchQuery.parse('factura').createNoun, isNull);
    });
  });
}
