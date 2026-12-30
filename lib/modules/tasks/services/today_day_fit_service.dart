import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/services/whatsapp_service.dart';
import '../models/today_day_fit.dart';

/// Qué cabe hoy en el taller (`workshop_day_fit_v1`, 20261231222000).
class TodayDayFitService {
  TodayDayFitService({SupabaseClient? client}) : _client = client;

  static TodayDayFitService shared = TodayDayFitService();

  final SupabaseClient? _client;
  SupabaseClient get _supabase => _client ?? Supabase.instance.client;

  /// Nulo si está apagado (`today_day_fit_mode`) o el taller ya cerró.
  Future<WorkshopDayFit?> load() async =>
      WorkshopDayFit.fromMap(await _supabase.rpc('workshop_day_fit_v1'));

  /// A quién se le escribe y cómo se le saluda. Nulo si no tiene teléfono.
  Future<({String name, String greeting, String phone})?> customer(
      String id) async {
    final contact = await WhatsAppService().customerContactForAssistant(id);
    return contact == null
        ? null
        : (
            name: contact.name,
            greeting: contact.greeting,
            phone: contact.phone,
          );
  }
}
