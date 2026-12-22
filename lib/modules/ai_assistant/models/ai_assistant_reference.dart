import 'package:flutter/material.dart';

/// Lo que se puede citar en el asistente con «#» (20261223010000).
///
/// Es una lista cerrada, la misma de la base y del gateway. Cada clase tiene su
/// ruta aquí: ni el servidor ni el modelo mandan una.
enum AIAssistantReferenceKind {
  workshopJob('/taller/pegas/{id}', Icons.build_outlined),
  salesInvoice('/sales/invoices/{id}', Icons.receipt_long_outlined),
  customerQuote('/sales/quotes/{id}', Icons.request_page_outlined),
  purchaseInvoice('/purchases/{id}', Icons.shopping_cart_outlined),
  expense('/accounting/expenses/{id}', Icons.payments_outlined),
  customer('/clientes/{id}', Icons.person_outline),
  product('/inventory/products/{id}/edit', Icons.inventory_2_outlined),
  bike('/taller/bicicletas/{id}', Icons.pedal_bike_outlined),
  onlineOrder('/website/orders?order={id}', Icons.public_outlined);

  const AIAssistantReferenceKind(this._route, this.icon);

  final String _route;
  final IconData icon;

  /// El nombre en el contrato es el del enum.
  String get wireValue => name;

  static AIAssistantReferenceKind? fromWire(Object? value) {
    for (final kind in values) {
      if (kind.name == value) return kind;
    }
    return null;
  }
}

final RegExp _uuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  caseSensitive: false,
);

/// Un registro citado: qué es, cuál, y cómo se nombra («Trabajo PG-00764»).
@immutable
class AIAssistantReference {
  factory AIAssistantReference({
    required AIAssistantReferenceKind kind,
    required String id,
    required String label,
  }) {
    final cleanId = id.trim().toLowerCase();
    if (!_uuid.hasMatch(cleanId)) {
      throw ArgumentError.value(id, 'id', 'A record UUID is required');
    }
    return AIAssistantReference._(kind, cleanId, label.trim());
  }

  const AIAssistantReference._(this.kind, this.id, this.label);

  /// Cuántos registros distintos caben en un mensaje.
  static const int maxPerMessage = 8;

  final AIAssistantReferenceKind kind;
  final String id;
  final String label;

  String get route => kind._route.replaceFirst('{id}', id);

  Map<String, Object?> toWireJson() =>
      <String, Object?>{'kind': kind.wireValue, 'id': id};

  bool sameRecord(AIAssistantReference other) =>
      other.kind == kind && other.id == id;

  /// El registro que muestra una ruta del ERP, o null si no muestra uno. Sirve
  /// para ofrecer primero lo que está abierto; su nombre lo dice la base.
  ///
  /// El de un parámetro («?order=») es con el que se abrió la página, y puede no
  /// ser el que se mira. El que se ve dentro de una página lo dice
  /// `OpenRecordScope`.
  static AIAssistantReference? fromRoute(String route) {
    final uri = Uri.tryParse(route);
    if (uri == null) return null;
    final parts = uri.pathSegments;
    String at(int index) => index < parts.length ? parts[index] : '';
    final (AIAssistantReferenceKind, String?)? found = switch (at(0)) {
      'taller' when at(1) == 'pegas' || at(1) == 'pega' => (
          AIAssistantReferenceKind.workshopJob,
          at(2)
        ),
      'taller' when at(1) == 'bicicletas' => (
          AIAssistantReferenceKind.bike,
          at(2)
        ),
      'sales' when at(1) == 'invoices' => (
          AIAssistantReferenceKind.salesInvoice,
          at(2)
        ),
      'sales' when at(1) == 'quotes' => (
          AIAssistantReferenceKind.customerQuote,
          at(2)
        ),
      'purchases' when at(1) == 'invoices' => (
          AIAssistantReferenceKind.purchaseInvoice,
          at(2)
        ),
      // `/purchases/suppliers/…` y las demás páginas no calzan con un id.
      'purchases' => (AIAssistantReferenceKind.purchaseInvoice, at(1)),
      'accounting' when at(1) == 'expenses' => (
          AIAssistantReferenceKind.expense,
          at(2)
        ),
      'clientes' => (AIAssistantReferenceKind.customer, at(1)),
      'inventory' when at(1) == 'products' => (
          AIAssistantReferenceKind.product,
          at(2)
        ),
      'website' when at(1) == 'orders' => (
          AIAssistantReferenceKind.onlineOrder,
          uri.queryParameters['order']
        ),
      _ => null,
    };
    final id = found?.$2;
    if (found == null || id == null || !_uuid.hasMatch(id)) return null;
    return AIAssistantReference(kind: found.$1, id: id, label: '');
  }
}

/// Dónde quedó una cita dentro del mensaje enviado: [start] y [end] encierran
/// su nombre en el texto.
@immutable
class AIAssistantReferenceMention {
  const AIAssistantReferenceMention({
    required this.start,
    required this.end,
    required this.reference,
  });

  final int start;
  final int end;
  final AIAssistantReference reference;
}

/// Por qué aparece una fila en la lista. [other] es lo de otra clase cuando la
/// palabra de antes del «#» ya dijo cuál se busca.
enum AIAssistantReferenceGroup { open, recent, other, match }

/// Una fila de la lista.
@immutable
class AIAssistantReferenceOption {
  const AIAssistantReferenceOption({
    required this.reference,
    required this.title,
    required this.group,
    this.subtitle,
    this.status,
  });

  final AIAssistantReference reference;

  /// Lo propio del registro: su número o su nombre.
  final String title;
  final String? subtitle;
  final String? status;
  final AIAssistantReferenceGroup group;

  /// Qué es, sin su número: «Trabajo».
  String get noun => reference.label.endsWith(title)
      ? reference.label.substring(0, reference.label.length - title.length)
      : '';

  /// La respuesta de `assistant_reference_search_v1`. Una clase que esta
  /// versión no conoce se salta; una respuesta sin forma es un error.
  static List<AIAssistantReferenceOption> parse(Object? raw) {
    if (raw is! Map || raw['items'] is! List) {
      throw const FormatException('Invalid reference search answer');
    }
    final options = <AIAssistantReferenceOption>[];
    for (final item in raw['items'] as List) {
      if (item is! Map) continue;
      final kind = AIAssistantReferenceKind.fromWire(item['kind']);
      final id = item['id'];
      final label = item['label'];
      final title = item['title'];
      if (kind == null ||
          id is! String ||
          !_uuid.hasMatch(id) ||
          label is! String ||
          label.trim().isEmpty ||
          title is! String) {
        continue;
      }
      options.add(AIAssistantReferenceOption(
        reference: AIAssistantReference(kind: kind, id: id, label: label),
        title: title,
        subtitle: item['subtitle'] as String?,
        status: item['status'] as String?,
        group: switch (item['group']) {
          'open' => AIAssistantReferenceGroup.open,
          'recent' => AIAssistantReferenceGroup.recent,
          'other' => AIAssistantReferenceGroup.other,
          _ => AIAssistantReferenceGroup.match,
        },
      ));
    }
    return List<AIAssistantReferenceOption>.unmodifiable(options);
  }
}
