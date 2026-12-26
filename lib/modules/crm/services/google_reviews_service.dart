import '../../../shared/services/database_service.dart';
import '../models/google_review.dart';

/// Quién ya dejó su reseña en Google. De quién es cada una lo reconoce la base;
/// una persona la corrige, y su corrección manda.
class GoogleReviewsService {
  const GoogleReviewsService(this._database);

  final DatabaseService _database;

  /// Null si el cliente ya no existe.
  Future<CustomerReviewState?> ofCustomer(String customerId) async {
    final json = await _database.rpc(
      'customer_google_review_v1',
      params: {'p_customer_id': customerId},
    );
    return json is Map
        ? CustomerReviewState.fromJson(Map<String, dynamic>.from(json))
        : null;
  }

  /// Las que no se sabe de quién son. Con un cliente, primero las que más se le
  /// parecen.
  Future<List<GoogleReview>> withoutCustomer({String? customerId}) async {
    final rows = await _database.rpc(
      'google_reviews_without_customer_v1',
      params: {'p_customer_id': customerId},
    );
    return [
      for (final row in rows as List? ?? const [])
        if (row is Map) GoogleReview.fromJson(Map<String, dynamic>.from(row)),
    ];
  }

  /// Sin cliente, la reseña no era de quien decía.
  Future<void> setCustomer(String reviewId, String? customerId) =>
      _database.rpc(
        'set_google_review_customer_v1',
        params: {'p_review_id': reviewId, 'p_customer_id': customerId},
      );

  /// Ya la dejó, y no se sabe cuál es o Google no la muestra.
  Future<void> markLeft(String customerId, {required bool left}) =>
      _database.rpc(
        'mark_google_review_left_v1',
        params: {'p_customer_id': customerId, 'p_left': left},
      );
}
