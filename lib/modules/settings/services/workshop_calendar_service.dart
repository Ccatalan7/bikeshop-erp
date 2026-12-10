import 'package:supabase_flutter/supabase_flutter.dart';

/// Un día del calendario del taller (R-48, `workshop_calendar_days`): un
/// feriado nacional, que el taller cierra o trabaja, o un cierre propio.
class WorkshopCalendarDay {
  const WorkshopCalendarDay({
    required this.day,
    required this.closed,
    required this.name,
    required this.isHoliday,
    required this.irrenunciable,
    required this.weekHours,
  });

  factory WorkshopCalendarDay.fromRow(Map<String, dynamic> row) {
    return WorkshopCalendarDay(
      day: DateTime.parse(row['day'] as String),
      closed: row['closed'] == true,
      name: (row['name'] as String?)?.trim() ?? '',
      isHoliday: row['origin'] == 'holiday',
      irrenunciable: row['irrenunciable'] == true,
      weekHours: (row['week_hours'] as num?)?.toDouble() ?? 0,
    );
  }

  /// La fecha del taller, sin hora.
  final DateTime day;
  final bool closed;
  final String name;

  /// Un feriado nacional (`origin = holiday`); si no, un cierre del taller.
  final bool isHoliday;

  /// Uno de los irrenunciables del comercio: no se abre.
  final bool irrenunciable;

  /// Las horas que la semana tipo abre ese día de la semana: lo que un
  /// cierre le quita.
  final double weekHours;

  /// La semana ya no abre ese día (un domingo): el calendario no cambia nada.
  bool get weekClosed => weekHours <= 0;

  bool get isSunday => day.weekday == DateTime.sunday;
}

/// Por qué no se pudo corregir un día, en una etiqueta.
class WorkshopCalendarException implements Exception {
  const WorkshopCalendarException(this.label);

  final String label;

  @override
  String toString() => label;
}

/// Lee y corrige el calendario del taller por sus dos comandos
/// (`workshop_calendar_v1` y `set_workshop_calendar_day_v1`, 20261209214700).
/// La regla vive en la base: los irrenunciables no se abren y un cierre propio
/// abierto vuelve a su semana.
class WorkshopCalendarService {
  SupabaseClient get _supabase => Supabase.instance.client;

  Future<List<WorkshopCalendarDay>> load({DateTime? from, DateTime? to}) async {
    final rows = await _supabase.rpc(
      'workshop_calendar_v1',
      params: {
        'p_from': from == null ? null : dateParam(from),
        'p_to': to == null ? null : dateParam(to),
      },
    );
    return [
      for (final row in rows as List)
        WorkshopCalendarDay.fromRow(Map<String, dynamic>.from(row as Map)),
    ];
  }

  Future<void> setDay(
    DateTime day, {
    required bool closed,
    String? name,
  }) async {
    try {
      await _supabase.rpc(
        'set_workshop_calendar_day_v1',
        params: {
          'p_day': dateParam(day),
          'p_closed': closed,
          'p_name': name,
        },
      );
    } on PostgrestException catch (error) {
      throw WorkshopCalendarException(_label(error));
    }
  }

  /// Una columna `date` viaja como fecha, sin zona (`yyyy-MM-dd`).
  static String dateParam(DateTime value) {
    final year = value.year.toString().padLeft(4, '0');
    final month = value.month.toString().padLeft(2, '0');
    final day = value.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }

  static String _label(PostgrestException error) {
    final message = error.message;
    if (message.contains('workshop_calendar_irrenunciable')) {
      return 'Irrenunciable: queda cerrado';
    }
    if (error.code == '42501' ||
        message.contains('workshop_calendar_not_allowed')) {
      return 'Sin permiso para editar ajustes';
    }
    if (message.contains('workshop_calendar_invalid_name')) {
      return 'Nombre de hasta 120 letras';
    }
    return 'No se guardó el día';
  }
}
