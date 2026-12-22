import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/ai_assistant_usage.dart';

/// La base dijo que esta persona no administra el taller (42501).
class AIAssistantUsageDenied implements Exception {
  const AIAssistantUsageDenied();
}

/// Lo que el panel del asistente lee y guarda fuera de un turno: el modelo
/// que eligió la persona, el crédito de Claude del taller y qué modelo
/// contestó cada respuesta.
abstract interface class AIAssistantUsageRepository {
  /// El modelo que eligió la persona en este taller, o null si nunca eligió.
  Future<AIAssistantModelChoice?> loadModelChoice();

  Future<void> storeModelChoice(AIAssistantModelChoice choice);

  /// Sólo quien administra el taller; para el resto la base lo rechaza.
  Future<ClaudeCreditStatus> creditStatus();

  /// El saldo que muestra la Consola de Claude ahora; null lo borra.
  Future<ClaudeCreditStatus> setCreditAnchor(double? balanceUsd);

  /// El crédito mensual del plan y el día del mes en que llega.
  Future<ClaudeCreditStatus> setCreditPlan(double monthlyUsd, int creditDay);

  /// El tope del mes del espacio de la Consola que usa el ERP; null lo borra.
  Future<ClaudeCreditStatus> setWorkspaceCap(double? capUsd);

  /// Lo último que pasó con los modelos de Claude, lo más nuevo primero. La
  /// base se lo dice sólo a quien administra; al resto le llega vacío.
  Future<List<ClaudeModelNotice>> modelNotices();

  Future<List<AIAssistantRunMeta>> runMeta(List<String> runIds);
}

class SupabaseAIAssistantUsageRepository implements AIAssistantUsageRepository {
  SupabaseAIAssistantUsageRepository({SupabaseClient? client})
      : _client = client;

  final SupabaseClient? _client;

  SupabaseClient get _supabase => _client ?? Supabase.instance.client;

  /// La elección vive en la base (`assistant_preferences`), por taller y
  /// persona: la sigue en el Mac y en el teléfono. No va en los metadatos de
  /// la cuenta: `auth.updateUser` dispara «usuario actualizado», que la app
  /// toma como un cambio de sesión y borraba la conversación (2026-12-05).
  @override
  Future<AIAssistantModelChoice?> loadModelChoice() async {
    final raw = await _supabase.rpc<Object?>('assistant_preferences_v1');
    return raw is Map
        ? AIAssistantModelChoice.fromWire(raw['modelRole'])
        : null;
  }

  @override
  Future<void> storeModelChoice(AIAssistantModelChoice choice) async {
    await _supabase.rpc<Object?>(
      'assistant_model_choice_set_v1',
      params: <String, Object?>{'p_model_role': choice.name},
    );
  }

  @override
  Future<ClaudeCreditStatus> creditStatus() =>
      _credit('ai_credit_status_v1', null);

  @override
  Future<ClaudeCreditStatus> setCreditAnchor(double? balanceUsd) => _credit(
        'ai_credit_anchor_set_v1',
        <String, Object?>{'p_balance_usd': balanceUsd},
      );

  @override
  Future<ClaudeCreditStatus> setCreditPlan(double monthlyUsd, int creditDay) =>
      _credit('ai_credit_settings_set_v1', <String, Object?>{
        'p_monthly_credit_usd': monthlyUsd,
        'p_credit_day': creditDay,
      });

  @override
  Future<ClaudeCreditStatus> setWorkspaceCap(double? capUsd) => _credit(
        'ai_credit_cap_set_v1',
        <String, Object?>{'p_cap_usd': capUsd},
      );

  @override
  Future<List<ClaudeModelNotice>> modelNotices() async {
    final raw = await _supabase.rpc<Object?>('claude_model_notices_v1');
    if (raw is! List) return const <ClaudeModelNotice>[];
    return <ClaudeModelNotice>[
      for (final item in raw)
        if (ClaudeModelNotice.tryParse(item) case final notice?) notice,
    ];
  }

  Future<ClaudeCreditStatus> _credit(
    String function,
    Map<String, Object?>? params,
  ) async {
    try {
      return _status(await _supabase.rpc<Object?>(function, params: params));
    } on PostgrestException catch (error) {
      if (error.code == '42501') throw const AIAssistantUsageDenied();
      rethrow;
    }
  }

  @override
  Future<List<AIAssistantRunMeta>> runMeta(List<String> runIds) async {
    if (runIds.isEmpty) return const <AIAssistantRunMeta>[];
    final raw = await _supabase.rpc<Object?>(
      'assistant_run_meta_v1',
      params: <String, Object?>{'p_run_ids': runIds},
    );
    if (raw is! List) return const <AIAssistantRunMeta>[];
    return <AIAssistantRunMeta>[
      for (final item in raw)
        if (item is Map)
          AIAssistantRunMeta.fromJson(
            item.map((key, value) => MapEntry(key.toString(), value)),
          ),
    ];
  }

  static ClaudeCreditStatus _status(Object? raw) => raw is Map
      ? ClaudeCreditStatus.fromJson(
          raw.map((key, value) => MapEntry(key.toString(), value)),
        )
      : ClaudeCreditStatus.notConfigured;
}
