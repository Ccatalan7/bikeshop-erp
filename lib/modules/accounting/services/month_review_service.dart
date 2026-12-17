import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/month_review.dart';

/// Lee un mes cerrado y explicado, y acepta lo que cambió después (20261218013000).
class MonthReviewService {
  MonthReviewService({SupabaseClient? client}) : _client = client;

  final SupabaseClient? _client;

  SupabaseClient get _supabase => _client ?? Supabase.instance.client;

  /// Sin [month], el último que terminó.
  Future<MonthReview> load({DateTime? month}) async {
    final review = MonthReview.fromMap(await _supabase.rpc<Object?>(
      'month_review_v1',
      params: {if (month != null) 'p_month': '${monthCode(month)}-01'},
    ));
    if (review == null) throw const FormatException('month_review_v1 sin mes');
    return review;
  }

  /// «Dejar así»: las cifras de hoy pasan a ser las del cierre.
  Future<void> accept(DateTime month) async {
    await _supabase.rpc<Object?>(
      'accept_month_v1',
      params: {'p_month': '${monthCode(month)}-01'},
    );
  }
}
