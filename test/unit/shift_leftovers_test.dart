import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:vinabike_erp/modules/messaging/models/message_reply.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/messaging/services/messaging_service.dart';
import 'package:vinabike_erp/modules/pos/services/pos_service.dart';
import 'package:vinabike_erp/modules/sales/services/sales_service.dart';
import 'package:vinabike_erp/shared/models/customer.dart';
import 'package:vinabike_erp/shared/models/product.dart';
import 'package:vinabike_erp/shared/models/tax_treatment.dart';
import 'package:vinabike_erp/shared/services/auth_service.dart';
import 'package:vinabike_erp/shared/services/form_drafts/document_draft_store.dart';
import 'package:vinabike_erp/shared/services/inventory_service.dart';
import 'package:vinabike_erp/shared/services/payment_method_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';
import 'package:vinabike_erp/shared/services/unsaved_work.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';

import '../support/memory_document_drafts.dart';

/// El computador del taller cambia de persona: lo que quedó a medio escribir no pasa a
/// la que entra, y le vuelve a quien lo dejó.
class _Shelf extends Fake implements InventoryService {}

class _Sales extends Fake implements SalesService {}

class _Methods extends Fake implements PaymentMethodService {}

class _Inbox extends Fake implements MessagingService {
  String? person;
  @override
  String? get currentUserId => person;
}

final _pads = Product(
  id: 'p-1',
  name: 'Pastillas de freno',
  sku: 'PAS-1',
  price: 9000,
  cost: 3500,
  stockQuantity: 6,
  category: ProductCategory.parts,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('El carro del punto de venta', () {
    late MemoryDocumentDrafts equipo;
    late DocumentDraftStore before;
    late POSService register;

    setUp(() {
      before = DocumentDrafts.store;
      equipo = MemoryDocumentDrafts();
      DocumentDrafts.store = equipo;
      UnsavedWork.reset();
      register = POSService(
        inventoryService: _Shelf(),
        salesService: _Sales(),
        paymentMethodService: _Methods(),
        tenantService: TenantService.testing(
          currentUserId: () => 'ana',
          profileLookup: (_) async => [
            {'tenant_id': 'taller'}
          ],
        ),
      );
    });
    tearDown(() {
      register.dispose();
      DocumentDrafts.store = before;
    });

    test('Es de quien lo armó: la que entra lo encuentra vacío', () async {
      await register.addToCart(_pads, quantity: 2, customPrice: 8500);
      register
        ..setCustomer(Customer(
            id: 'c-1',
            name: 'Aurora',
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026)))
        ..setTaxTreatment(TaxTreatment.taxIncluded);
      expect(UnsavedWork.namesLost, isEmpty, reason: 'le vuelve solo');

      await register.keepFor('ana');
      expect(register.cartItems, isEmpty);
      expect(register.selectedCustomer, isNull);
      expect(register.taxTreatment, TaxTreatment.noTax);
      await register.bringBack('beto');
      expect(register.cartItems, isEmpty);

      await register.keepFor('beto');
      await register.bringBack('ana');
      final line = register.cartItems.single;
      expect(line.product?.id, 'p-1');
      expect(line.quantity, 2);
      expect(line.unitPrice, 8500);
      expect(register.selectedCustomer?.name, 'Aurora');
      expect(register.taxTreatment, TaxTreatment.taxIncluded);
      expect(equipo.saved, isEmpty, reason: 'ya está de vuelta');
    });

    test('Un carro de ayer no vuelve', () async {
      await register.addToCart(_pads);
      await register.keepFor('ana');
      final left = equipo.of('ana', 'venta:pos')!;
      await equipo.write(DocumentDraft(
        key: left.key,
        userId: left.userId,
        savedAt: DateTime.now().subtract(const Duration(hours: 13)),
        data: left.data,
      ));
      await register.bringBack('ana');
      expect(register.cartItems, isEmpty);
    });
  });

  group('Los chats', () {
    late _Inbox inbox;
    late ChatProvider chats;

    // La ficha del taller nunca llega: alcanza con el cambio de persona.
    void enter(String? person) {
      inbox.person = person;
      unawaited(chats.synchronizeSessionScope(clearBeforeResolution: true));
    }

    void write(String text) =>
        chats.saveComposerDraft('chat-1', ChatComposerDraft(text: text),
            session: chats.composerSession);

    setUp(() {
      inbox = _Inbox();
      chats = ChatProvider.forInbox(
        inbox,
        TenantService.testing(
          currentUserId: () => inbox.person,
          profileLookup: (_) => Completer<List<Map<String, dynamic>>>().future,
        ),
      );
    });
    tearDown(() {
      AuthService.changingShift = false;
      chats.dispose();
    });

    test('Un mensaje a medias vuelve a quien lo escribía', () {
      enter('ana');
      write('Su bici queda lista el');
      AuthService.changingShift = true;
      enter(null);
      enter('beto');
      expect(chats.getComposerDraft('chat-1'), isNull);
      write('Hola, soy Beto');
      enter('ana');
      expect(chats.getComposerDraft('chat-1')?.text, 'Su bici queda lista el');
      enter('beto');
      expect(chats.getComposerDraft('chat-1')?.text, 'Hola, soy Beto');
    });

    test('Al cerrar la sesión de siempre no queda nada', () {
      enter('ana');
      write('Su bici queda lista el');
      enter(null);
      enter('ana');
      expect(chats.getComposerDraft('chat-1'), isNull);
    });
  });

  group('Lo que se perdería, por su nombre', () {
    setUp(UnsavedWork.reset);
    tearDown(UnsavedWork.reset);

    testWidgets('Su pestaña, su herramienta o el cuadro abierto',
        (tester) async {
      Widget editor(String key, {String? as = 'suyo'}) =>
          _Editor(key: ValueKey(key), name: as == 'suyo' ? null : (as,));
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: Column(children: [
          Provider<Workspace>.value(
            value: Workspace(
                id: 'w', title: 'Trabajo nuevo', initialRoute: '/jobs/new'),
            child: editor('pestaña'),
          ),
          UnsavedPlace(name: 'Hoy', child: editor('barra')),
          editor('suelto'),
          editor('vuelve', as: null),
          editor('búsqueda', as: ''),
        ]),
      ));
      expect(UnsavedWork.namesLost, ['Trabajo nuevo', 'Hoy', 'Cuadro abierto']);
      expect(UnsavedWork.kept, 1, reason: 'una búsqueda no es un borrador');
      expect(UnsavedWork.any, isTrue);
    });
  });
}

class _Editor extends StatefulWidget {
  const _Editor({super.key, this.name});

  final (String?,)? name;

  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> with HoldsUnsavedWork<_Editor> {
  @override
  bool get holdsUnsavedWork => true;

  @override
  String? get lostToAnother => switch (widget.name) {
        (final String? own,) => own,
        null => super.lostToAnother,
      };

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
