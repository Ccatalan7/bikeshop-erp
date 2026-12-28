import 'dart:async';

import 'package:vinabike_erp/modules/purchases/models/supplier_box.dart';
import 'package:vinabike_erp/modules/purchases/services/supplier_box_service.dart';

/// La base de «Llegó la caja» en una prueba: contesta como
/// `supplier_order_box_v1` y `supplier_order_receive_v1` (20261218020000).
class FakeSupplierBoxService extends SupplierBoxService {
  static const String first = 'pedido-uno';
  static const String second = 'pedido-dos';
  static const String bare = 'pedido-sin-detalle';
  static const String online = 'compra-en-linea';

  static const SupplierBoxProduct tube26 = SupplierBoxProduct(
      id: 'p-camara-26',
      name: 'Cámara Alfa aro 26 x 1.95-2.20 válvula auto 48 mm',
      sku: 'ALF-26',
      stock: 0,
      cost: 1400);
  static const SupplierBoxProduct chain = SupplierBoxProduct(
      id: 'p-cadena-9',
      name: 'Cadena Beta 9 velocidades 116 eslabones',
      sku: 'BET-9',
      stock: -1,
      cost: 8000);
  static const SupplierBoxProduct cable = SupplierBoxProduct(
      id: 'p-piola',
      name: 'Piola de cambio MTB 1,90 m',
      sku: 'PIO-190',
      cost: 150,
      isSupply: true);
  static const SupplierBoxProduct tube29 = SupplierBoxProduct(
      id: 'p-camara-29',
      name: 'Cámara Alfa aro 29 x 1.75-2.35 válvula auto 48 mm',
      sku: 'ALF-29',
      stock: 3,
      cost: 1600);

  static const SupplierBoxProduct pads = SupplierBoxProduct(
      id: 'p-pastilla',
      name: 'Pastilla de freno Delta resina MS-01B',
      sku: 'DEL-01',
      stock: 2,
      cost: 1100);
  static const SupplierBoxProduct front = SupplierBoxProduct(
      id: 'p-freno-delantero',
      name: 'Freno de disco Epsilon delantero',
      sku: 'EPS-D',
      stock: 0,
      cost: 9000);
  static const SupplierBoxProduct rear = SupplierBoxProduct(
      id: 'p-freno-trasero',
      name: 'Freno de disco Epsilon trasero',
      sku: 'EPS-T',
      stock: 0,
      cost: 9000);

  /// Todo lo que la búsqueda encuentra.
  static const List<SupplierBoxProduct> catalog = [
    tube26,
    chain,
    cable,
    tube29,
    pads,
    front,
    rear,
  ];

  /// Pagada entera, con 9 % de descuento sobre las líneas.
  SupplierBox box1 = SupplierBox(
    id: first,
    supplierId: 'proveedor-uno',
    supplier: 'Repuestos Uno',
    ref: 'P-1',
    orderedAt: DateTime.utc(2026, 12, 10, 18),
    arrivedAt: DateTime.utc(2026, 12, 16, 15),
    net: 36400,
    total: 43316,
    isReady: true,
    paid: (on: DateTime.utc(2026, 12, 14), amount: 43316),
    lines: const [
      SupplierBoxLine(
          id: 'l1',
          code: '10011',
          description: 'CAMARA 26 X 1.95/2.20 A/V 48MM',
          quantity: 10,
          unit: 1500,
          product: tube26),
      SupplierBoxLine(
          id: 'l2',
          code: '10012',
          description: 'CADENA 9 VEL 116L',
          quantity: 2,
          unit: 9500,
          product: chain),
      SupplierBoxLine(
          id: 'l3',
          code: '10648',
          description: 'CABLE CAMBIO SOLO 1.90MT M.T.B.',
          quantity: 50,
          unit: 120,
          candidates: [cable]),
    ],
    waiting: const [SupplierBoxWaiting(id: second, supplier: 'Comercial Dos')],
  );

  SupplierBox box2 = SupplierBox(
    id: second,
    supplierId: 'proveedor-dos',
    supplier: 'Comercial Dos',
    orderedAt: DateTime.utc(2026, 12, 12, 18),
    net: 10000,
    total: 11900,
    isReady: true,
    documentNumber: '5551',
    documentOn: DateTime.utc(2026, 12, 15),
    lines: const [
      SupplierBoxLine(
          id: 'm1',
          description: 'CAMARA 29 A/V',
          quantity: 10,
          unit: 1000,
          product: tube29),
    ],
  );

  /// Comprada en publicaciones (20261228220000): lo que ya se compró antes viene
  /// con su producto, y cada paquete trae varias.
  SupplierBox boxOnline = SupplierBox(
    id: online,
    supplierId: 'proveedor-en-linea',
    supplier: 'AliExpress',
    ref: 'AE131226',
    orderedAt: DateTime.utc(2026, 12, 13, 18),
    arrivedAt: DateTime.utc(2026, 12, 16, 15),
    net: 64000,
    total: 64000,
    noTax: true,
    isReady: true,
    documentNumber: 'AE131226',
    documentOn: DateTime.utc(2026, 12, 13),
    lines: [
      SupplierBoxLine(
          id: 'a1',
          description: 'Pastilla de freno resina · Color: MS-01B-4 Pairs',
          quantity: 24,
          unit: 1000,
          product: pads,
          variant: 'Color: MS-01B-4 Pairs',
          packs: 6,
          units: 4,
          pack: 'paquete-pastillas',
          link: Uri.parse('https://www.aliexpress.com/item/1.html')),
      SupplierBoxLine(
          id: 'a2',
          description: 'Bicycle brake caliper set · Color: Black',
          quantity: 2,
          unit: 20000,
          variant: 'Color: Black',
          packs: 2,
          units: 1,
          pack: 'paquete-frenos',
          link: Uri.parse('https://www.aliexpress.com/item/2.html'),
          isComing: true),
    ],
  );

  /// Los que esperaban algo de la primera caja.
  List<SupplierBoxJob> jobsWaiting = const [
    SupplierBoxJob(
      id: 'trabajo-1',
      number: 'PG-00101',
      who: 'Ana',
      products: ['Cadena Beta 9 velocidades 116 eslabones'],
    ),
  ];
  Object? jobsFailure;

  @override
  Future<List<SupplierBoxJob>> jobs(String purchaseId) async {
    if (jobsFailure case final failure?) throw failure;
    return purchaseId == 'compra-$first' ? jobsWaiting : const [];
  }

  @override
  Future<List<SupplierBoxProduct>> products(String text) async => [
        for (final product in catalog)
          if (product.name.toLowerCase().contains(text.toLowerCase())) product,
      ];

  final List<String> opened = [];
  final List<
      ({
        String order,
        Map<String, (int, int, String?)> lines,
        SupplierBoxPaper paper
      })> sent = [];
  Object? readFailure;
  Object? saveFailure;
  Completer<void>? gate;

  /// Las que esperan en el taller.
  List<SupplierBoxArrived> here = [
    SupplierBoxArrived(
      id: first,
      supplier: 'Repuestos Uno',
      arrivedAt: DateTime.utc(2026, 12, 16, 15),
      total: 43316,
      lines: 3,
    ),
    SupplierBoxArrived(
      id: bare,
      supplier: 'Distribuidora de Repuestos y Accesorios Tres',
      arrivedAt: DateTime.utc(2026, 10, 1, 19),
      total: 59000,
    ),
  ];

  /// Lo que todavía no llega.
  List<SupplierBoxComing> coming = [];

  @override
  Future<SupplierBoxes> waiting() async {
    if (readFailure case final failure?) throw failure;
    return (here: here, coming: coming);
  }

  @override
  Future<SupplierBox> box(String orderId) async {
    opened.add(orderId);
    if (readFailure case final failure?) throw failure;
    return switch (orderId) {
      first => box1,
      second => box2,
      online => boxOnline,
      bare => SupplierBox(
          id: bare,
          supplierId: 'proveedor-uno',
          supplier: 'Repuestos Uno',
          orderedAt: DateTime.utc(2026, 12, 9, 18),
          total: 59000,
        ),
      _ => throw StateError('supplier_order_not_found'),
    };
  }

  final List<({String line, List<(String, int)> parts})> packed = [];
  Object? packFailure;

  /// Vuelve a escribir las líneas de ese paquete, como `supplier_order_pack_v1`:
  /// una por producto, y el precio repartido entre ellos.
  @override
  Future<void> pack(String lineId, List<SupplierPackPart> parts) async {
    packed.add((
      line: lineId,
      parts: [for (final part in parts) (part.product.id, part.units)],
    ));
    if (packFailure case final failure?) throw failure;
    final box = boxOnline;
    final line = box.lines.firstWhere((line) => line.id == lineId);
    final old = box.packOf(line);
    final paid =
        old.fold<double>(0, (sum, line) => sum + line.quantity * line.unit);
    final packs = line.packs!;
    boxOnline = SupplierBox(
      id: box.id,
      supplierId: box.supplierId,
      supplier: box.supplier,
      ref: box.ref,
      orderedAt: box.orderedAt,
      arrivedAt: box.arrivedAt,
      net: box.net,
      total: box.total,
      noTax: box.noTax,
      isReady: box.isReady,
      documentNumber: box.documentNumber,
      documentOn: box.documentOn,
      lines: [
        for (final other in box.lines)
          if (other.id == old.first.id)
            for (final (index, part) in parts.indexed)
              SupplierBoxLine(
                id: '${line.pack}-${packed.length}-$index',
                description: line.description,
                quantity: packs * part.units,
                unit: paid / parts.length / (packs * part.units),
                product: part.product,
                variant: line.variant,
                packs: packs,
                units: part.units,
                pack: line.pack,
                link: line.link,
                isComing: line.isComing,
              )
          else if (!old.contains(other))
            other,
      ],
    );
  }

  @override
  Future<SupplierBoxEntered> receive({
    required String orderId,
    required List<SupplierBoxCheck> lines,
    required SupplierBoxPaper paper,
  }) async {
    sent.add((
      order: orderId,
      lines: {
        for (final check in lines)
          check.line.id: (check.charged, check.arrived, check.productId),
      },
      paper: paper,
    ));
    await gate?.future;
    if (saveFailure case final failure?) throw failure;
    SupplierBoxService.changes.value++;
    final box = switch (orderId) {
      first => box1,
      online => boxOnline,
      _ => box2,
    };
    final products = {for (final product in catalog) product.id: product};
    return SupplierBoxEntered(
      purchaseId: 'compra-$orderId',
      number: paper.number ?? 'FC-1',
      total: paper.total,
      balance: box.paid == null ? paper.total : 0,
      units: lines.fold(0, (sum, check) => sum + check.arrived),
      missing:
          lines.fold(0, (sum, check) => sum + check.charged - check.arrived),
      products: [
        for (final check in lines)
          if (products[check.productId] case final product?
              when !product.isSupply && check.arrived > 0)
            SupplierBoxStock(
              id: product.id,
              name: product.name,
              before: product.stock,
              after: product.stock + check.arrived,
            ),
      ],
      waiting: box.waiting,
    );
  }
}
