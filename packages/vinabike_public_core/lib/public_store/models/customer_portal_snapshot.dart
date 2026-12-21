// How the customer portal completes the rows it reads (Flutter's
// `CustomerAccountService` and the HTML store's portal read the same tables
// and complete them here). Moved out of the Flutter service on 2026-10-06.
import 'online_order.dart';
import 'public_commerce_product_projection.dart';

/// Each bike with how many times it came to the workshop
/// (`service_count`) and when it last arrived (`last_service_date`), from the
/// customer's jobs (`bike_id`, `arrival_date`, `created_at`). Changes [bikes]
/// in place and returns it.
List<Map<String, dynamic>> completeCustomerBikes(
  List<Map<String, dynamic>> bikes,
  List<Object?> jobs,
) {
  final counts = <String, int>{};
  final lastArrival = <String, DateTime>{};
  for (final job in jobs) {
    if (job is! Map) continue;
    final bikeId = job['bike_id']?.toString();
    if (bikeId == null) continue;
    counts[bikeId] = (counts[bikeId] ?? 0) + 1;
    final arrived = DateTime.tryParse(
      (job['arrival_date'] ?? job['created_at'] ?? '').toString(),
    );
    if (arrived != null &&
        (lastArrival[bikeId] == null ||
            arrived.isAfter(lastArrival[bikeId]!))) {
      lastArrival[bikeId] = arrived;
    }
  }
  for (final bike in bikes) {
    final bikeId = bike['id']?.toString();
    bike['service_count'] = counts[bikeId] ?? 0;
    bike['last_service_date'] = lastArrival[bikeId]?.toIso8601String();
  }
  return bikes;
}

/// Same PostgREST projection for the HTML and Flutter customer portals.
const customerOrderColumns = '*,customer_transfer_notice,online_order_items(*)';

/// The orders read with their lines and the customer's own notice.
List<OnlineOrder> customerOrdersFromRows(List<Object?> rows) => [
  for (final raw in rows)
    if (raw is Map)
      () {
        final json = Map<String, dynamic>.from(raw);
        final items = [
          for (final item in json['online_order_items'] as List? ?? const [])
            if (item is Map)
              OnlineOrderItem.fromJson(Map<String, dynamic>.from(item)),
        ];
        final notice = json['customer_transfer_notice'];
        return OnlineOrder.fromJson(json).copyWith(
          items: items,
          transferNotice: notice is Map
              ? PublicTransferNotice.fromOrder({
                  'paymentMethod': json['payment_method'],
                  'paymentStatus': json['payment_status'],
                  'status': json['status'],
                  'transferSubject': notice['transferSubject'],
                  'transferNotice': notice['transferNotice'],
                  'transferStockConfirmed': notice['transferStockConfirmed'],
                }, portal: true)
              : null,
        );
      }(),
];

/// The products the orders' lines name, for [customerOrderImages].
List<String> customerOrderProductIds(List<OnlineOrder> orders) => orders
    .expand((order) => order.items)
    .map((item) => item.productId?.trim() ?? '')
    .where((id) => id.isNotEmpty)
    .toSet()
    .toList(growable: false);

/// The columns [customerOrderImages] reads from `products`.
const customerOrderImageColumns =
    'id,website_image_url_optimized,website_image_url,'
    'image_url_optimized,image_url,website_image_urls,image_urls';

/// Each product's first photo, as the store shows it.
Map<String, String> customerOrderImages(List<Object?> rows) {
  final images = <String, String>{};
  for (final raw in rows) {
    if (raw is! Map) continue;
    final row = Map<String, dynamic>.from(raw);
    final id = row['id']?.toString() ?? '';
    final urls = PublicCommerceProductProjection.fromJson(row).imageUrls;
    if (id.isNotEmpty && urls.isNotEmpty) images[id] = urls.first;
  }
  return images;
}

/// An order's first line with a photo.
String? customerOrderImage(OnlineOrder order, Map<String, String> images) {
  for (final item in order.items) {
    final url = images[item.productId];
    if (url != null) return url;
  }
  return null;
}
