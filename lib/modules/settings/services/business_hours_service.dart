import 'package:supabase_flutter/supabase_flutter.dart';

/// Un tramo abierto de un día, en minutos desde la medianoche.
class BusinessHoursSpan {
  const BusinessHoursSpan(this.opens, this.closes);

  final int opens;
  final int closes;

  int get minutes => closes - opens;
  bool get valid => closes > opens;

  @override
  bool operator ==(Object other) =>
      other is BusinessHoursSpan &&
      other.opens == opens &&
      other.closes == closes;

  @override
  int get hashCode => Object.hash(opens, closes);
}

/// La semana: día ISO (1 lunes … 7 domingo) → tramos. Sin tramos, cerrado.
typedef BusinessHoursWeek = Map<int, List<BusinessHoursSpan>>;

/// Un lugar que muestra el horario (20261225090000).
enum BusinessHoursPlaceKind {
  website('website'),
  google('google'),
  facebook('facebook'),
  instagram('instagram'),
  whatsapp('whatsapp'),
  whatsappShop('whatsapp_shop');

  const BusinessHoursPlaceKind(this.key);

  final String key;
}

enum BusinessHoursPlaceState {
  unread('unread'),
  same('same'),
  different('different'),
  silent('silent'),
  toConfirm('to_confirm'),
  unconnected('unconnected'),
  failed('failed');

  const BusinessHoursPlaceState(this.key);

  final String key;
}

class BusinessHoursPlace {
  const BusinessHoursPlace({
    required this.kind,
    required this.state,
    this.shown,
    this.wholeWeek = false,
    this.text,
    this.suggestedText,
    this.checkedAt,
    this.error,
  });

  final BusinessHoursPlaceKind kind;
  final BusinessHoursPlaceState state;

  /// El horario que muestra ese lugar, en palabras.
  final String? shown;

  /// Dice los siete días: sirve para copiarlo al ERP.
  final bool wholeWeek;

  /// Lo que dice tal cual, si es un texto: la página web, con su dirección.
  final String? text;

  /// Su texto con las horas del ERP, listo para pegar.
  final String? suggestedText;
  final DateTime? checkedAt;
  final String? error;

  /// Google Maps pide conectar de nuevo la cuenta.
  bool get needsReconnect => error == 'google_reconnect';
}

/// El horario que manda y dónde se muestra (`business_hours_board_v1`).
class BusinessHoursBoard {
  const BusinessHoursBoard({
    required this.week,
    required this.words,
    required this.canEdit,
    required this.enabled,
    required this.working,
    required this.googleConnected,
    required this.places,
  });

  factory BusinessHoursBoard.fromJson(Map<String, dynamic> json) {
    final places = <BusinessHoursPlace>[];
    for (final raw in json['places'] as List? ?? const []) {
      final row = Map<String, dynamic>.from(raw as Map);
      final kind = BusinessHoursPlaceKind.values
          .where((kind) => kind.key == row['place'])
          .firstOrNull;
      if (kind == null) continue;
      places.add(BusinessHoursPlace(
        kind: kind,
        state: BusinessHoursPlaceState.values.firstWhere(
          (state) => state.key == row['state'],
          orElse: () => BusinessHoursPlaceState.unread,
        ),
        shown: row['shown'] as String?,
        wholeWeek: row['whole_week'] == true,
        text: row['text'] as String?,
        suggestedText: row['suggested'] as String?,
        checkedAt: DateTime.tryParse('${row['checked_at'] ?? ''}'),
        error: row['error'] as String?,
      ));
    }
    return BusinessHoursBoard(
      week: parseWeek(json['week']),
      words: json['words'] as String? ?? '',
      canEdit: json['can_edit'] == true,
      enabled: json['enabled'] == true,
      working: json['working'] == true,
      googleConnected: json['google_account'] != null,
      places: places,
    );
  }

  /// Null si el negocio todavía no tiene horario.
  final BusinessHoursWeek? week;
  final String words;
  final bool canEdit;

  /// El interruptor de la pasada: apagado, nada se lee ni se publica afuera.
  final bool enabled;

  /// Se está publicando o leyendo ahora.
  final bool working;
  final bool googleConnected;
  final List<BusinessHoursPlace> places;

  static BusinessHoursWeek? parseWeek(Object? raw) {
    if (raw is! Map) return null;
    return {
      for (var day = 1; day <= 7; day++)
        day: [
          for (final span in raw['$day'] as List? ?? const [])
            BusinessHoursSpan(
              _minutes((span as List).first as String),
              _minutes(span.last as String),
            ),
        ],
    };
  }

  static int _minutes(String time) {
    final parts = time.split(':');
    return int.parse(parts.first) * 60 + int.parse(parts.last);
  }
}

/// Por qué no se guardó, en una etiqueta.
class BusinessHoursException implements Exception {
  const BusinessHoursException(this.label);

  final String label;

  @override
  String toString() => label;
}

/// Lee y cambia el horario del negocio por sus comandos. La base lo deja en
/// una sola forma, avisa y lo publica en los demás lugares.
class BusinessHoursService {
  SupabaseClient get _supabase => Supabase.instance.client;

  Future<BusinessHoursBoard> load() => _board('business_hours_board_v1');

  Future<BusinessHoursBoard> save(BusinessHoursWeek week) => _board(
        'save_business_hours_v1',
        {'p_hours': hoursPayload(week)},
      );

  /// `use_erp`, `use_place`, `confirm` o `check`.
  Future<BusinessHoursBoard> command(
    String command, {
    BusinessHoursPlaceKind? place,
  }) =>
      _board('business_hours_place_command_v1', {
        'p_place': place?.key ?? '',
        'p_command': command,
      });

  /// La dirección con que Google pide permiso para administrar la ficha.
  Future<Uri> googleConnectionUrl() async {
    try {
      final response = await _supabase.functions
          .invoke('business-hours-sync', body: {'action': 'google_start'});
      final url = (response.data as Map?)?['url'] as String?;
      if (url != null) return Uri.parse(url);
    } catch (_) {
      // Cae en el mismo aviso: no hay dirección que abrir.
    }
    throw const BusinessHoursException('No se pudo conectar Google Maps');
  }

  /// La semana en la forma que guarda la base (la de Google Places).
  static Map<String, dynamic> hoursPayload(BusinessHoursWeek week) => {
        'periods': [
          for (var day = 1; day <= 7; day++)
            for (final span in week[day] ?? const <BusinessHoursSpan>[])
              {
                'open': {'day': day % 7, 'time': _digits(span.opens)},
                'close': {'day': day % 7, 'time': _digits(span.closes)},
              },
        ],
      };

  static String _digits(int minutes) =>
      '${minutes ~/ 60}'.padLeft(2, '0') + '${minutes % 60}'.padLeft(2, '0');

  Future<BusinessHoursBoard> _board(
    String name, [
    Map<String, dynamic>? params,
  ]) async {
    try {
      final data = await _supabase.rpc(name, params: params);
      return BusinessHoursBoard.fromJson(
          Map<String, dynamic>.from(data as Map));
    } on PostgrestException catch (error) {
      if (error.message.contains('business_hours_not_allowed')) {
        throw const BusinessHoursException('Sin permiso para editar ajustes');
      }
      if (error.message.contains('business_hours_unreadable')) {
        throw const BusinessHoursException('Revisar las horas de cada día');
      }
      rethrow;
    }
  }
}
