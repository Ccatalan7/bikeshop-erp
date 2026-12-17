import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// En qué va el aviso de una bicicleta (`maintenance_reminders`).
enum MaintenanceReminderState {
  /// Se le avisa cuando llegue la fecha.
  waiting,

  /// Ya se le avisó.
  sent,

  /// No se le avisa.
  stopped;

  static MaintenanceReminderState? fromCode(Object? code) {
    for (final state in values) {
      if (state.name == code) return state;
    }
    return null;
  }
}

/// Si el cliente pidió que le avisen cuando a su bicicleta le toque la próxima
/// mantención (`bike_maintenance_reminder_v1`, 20261218015000).
@immutable
class BikeMaintenanceReminder {
  const BikeMaintenanceReminder({
    this.canAsk = false,
    this.suggestedOn,
    this.state,
    this.dueOn,
    this.askedAtShop = false,
    this.askedAt,
    this.sentAt,
    this.stoppedByCustomer = false,
  });

  /// Está encendido, tiene celular y ya se le entregó alguna vez.
  final bool canAsk;

  /// Seis meses después de la última entrega.
  final DateTime? suggestedOn;

  /// Nulo si nunca lo pidió.
  final MaintenanceReminderState? state;
  final DateTime? dueOn;

  /// Lo pidió en el mesón y alguien lo anotó. En falso, tocó «Sí, avísame».
  final bool askedAtShop;
  final DateTime? askedAt;
  final DateTime? sentAt;

  /// Pidió que no le avisen, y no que alguien lo quitó.
  final bool stoppedByCustomer;

  bool get waiting => state == MaintenanceReminderState.waiting;

  static BikeMaintenanceReminder? fromMap(Object? raw) {
    if (raw is! Map) return null;
    DateTime? at(String key) =>
        DateTime.tryParse(raw[key]?.toString() ?? '')?.toUtc();
    DateTime? day(String key) {
      final parts = raw[key]?.toString().split('-') ?? const [];
      if (parts.length != 3) return null;
      final numbers = [for (final part in parts) int.tryParse(part)];
      if (numbers.contains(null)) return null;
      return DateTime.utc(numbers[0]!, numbers[1]!, numbers[2]!);
    }

    return BikeMaintenanceReminder(
      canAsk: raw['can_ask'] == true,
      suggestedOn: day('suggested_on'),
      state: MaintenanceReminderState.fromCode(raw['state']),
      dueOn: day('due_on'),
      askedAtShop: raw['asked_via'] == 'person',
      askedAt: at('asked_at'),
      sentAt: at('sent_at'),
      stoppedByCustomer:
          '${raw['closed_reason'] ?? ''}'.startsWith('customer_'),
    );
  }
}

class BikeMaintenanceReminderService {
  BikeMaintenanceReminderService({SupabaseClient? client}) : _client = client;

  static BikeMaintenanceReminderService shared =
      BikeMaintenanceReminderService();

  final SupabaseClient? _client;

  SupabaseClient get _supabase => _client ?? Supabase.instance.client;

  Future<BikeMaintenanceReminder> load(String bikeId) async => _read(
        await _supabase.rpc<Object?>(
          'bike_maintenance_reminder_v1',
          params: {'p_bike_id': bikeId},
        ),
      );

  /// «Avisarle», cuando lo pidió en el mesón, o «Quitar».
  Future<BikeMaintenanceReminder> set(String bikeId,
          {required bool on}) async =>
      _read(
        await _supabase.rpc<Object?>(
          'set_bike_maintenance_reminder_v1',
          params: {'p_bike_id': bikeId, 'p_on': on},
        ),
      );

  static BikeMaintenanceReminder _read(Object? raw) =>
      BikeMaintenanceReminder.fromMap(raw) ??
      (throw const FormatException('bike_maintenance_reminder_v1 sin datos'));
}
