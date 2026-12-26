import 'package:flutter/foundation.dart';

/// Con qué exactitud se sabe el día: de las antiguas, Google sólo dice «hace 5
/// meses» o «hace 2 años».
enum GoogleReviewPrecision { time, month, year }

/// Una reseña del local en Google (`google_reviews`).
@immutable
class GoogleReview {
  const GoogleReview({
    this.id,
    this.stars,
    this.comment,
    this.reviewedAt,
    this.precision = GoogleReviewPrecision.time,
    this.authorName,
    this.authorUrl,
    this.basis,
    this.toldByTeam = false,
    this.minutesAfterRead,
  });

  factory GoogleReview.fromJson(Map<String, dynamic> json) {
    String? text(Object? value) {
      final trimmed = value?.toString().trim() ?? '';
      return trimmed.isEmpty ? null : trimmed;
    }

    final url = text(json['author_url']);
    return GoogleReview(
      id: text(json['id']),
      stars: (json['stars'] as num?)?.toInt(),
      comment: text(json['comment']),
      reviewedAt: DateTime.tryParse('${json['reviewed_at']}')?.toLocal(),
      precision: GoogleReviewPrecision.values
              .asNameMap()[json['reviewed_precision']] ??
          GoogleReviewPrecision.time,
      authorName: text(json['author_name']),
      authorUrl: url == null ? null : Uri.tryParse(url),
      basis: text(json['basis']),
      toldByTeam: json['source'] == 'person',
      minutesAfterRead: (json['minutes_after_read'] as num?)?.toInt(),
    );
  }

  final String? id;

  /// De 1 a 5; null si el equipo anotó que la dejó y no se sabe cuál es.
  final int? stars;

  /// Lo que escribió. Null si puso sólo las estrellas o Google ya no lo muestra.
  final String? comment;
  final DateTime? reviewedAt;
  final GoogleReviewPrecision precision;
  final String? authorName;
  final Uri? authorUrl;

  /// Cómo se supo de quién es: `asked`, `visit`, `name` o `person`.
  final String? basis;

  /// Alguien del equipo anotó que ya la dejó.
  final bool toldByTeam;

  /// Cuánto después de leer el pedido del cliente que se mira llegó esta.
  final int? minutesAfterRead;
}

/// En qué está un cliente con su reseña (`customer_google_review_v1`).
@immutable
class CustomerReviewState {
  const CustomerReviewState({
    this.review,
    this.askedAt,
    this.askedRead = false,
  });

  factory CustomerReviewState.fromJson(Map<String, dynamic> json) =>
      CustomerReviewState(
        review: json['review'] is Map
            ? GoogleReview.fromJson(
                Map<String, dynamic>.from(json['review'] as Map))
            : null,
        askedAt: DateTime.tryParse('${json['asked_at']}')?.toLocal(),
        askedRead: json['asked_read'] == true,
      );

  final GoogleReview? review;

  /// Cuándo se le pidió por última vez, y si leyó el mensaje.
  final DateTime? askedAt;
  final bool askedRead;

  bool get left => review != null;
}

/// Las reseñas del local en la lista de clientes.
@immutable
class GoogleReviewTotals {
  const GoogleReviewTotals({
    required this.total,
    required this.withoutCustomer,
    this.average,
  });

  factory GoogleReviewTotals.fromJson(Map<String, dynamic> json) =>
      GoogleReviewTotals(
        total: (json['total'] as num?)?.toInt() ?? 0,
        withoutCustomer: (json['without_customer'] as num?)?.toInt() ?? 0,
        average: (json['average'] as num?)?.toDouble(),
      );

  final int total;
  final int withoutCustomer;
  final double? average;
}
