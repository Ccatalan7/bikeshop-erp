import 'package:flutter/foundation.dart';

/// Qué modelo contesta en el asistente, del más capaz al más barato: hoy
/// Fable ([frontier]), Opus ([deep], el que viene elegido), Sonnet ([fast]) y
/// Haiku ([light]). Qué modelo concreto hay detrás de cada uno, y cuáles se
/// ofrecen, lo dice el servidor (`operation: "models"` del gateway), no esta
/// app.
enum AIAssistantModelChoice {
  frontier,
  deep,
  fast,
  light;

  static AIAssistantModelChoice? fromWire(Object? value) => switch (value) {
        'frontier' => AIAssistantModelChoice.frontier,
        'deep' => AIAssistantModelChoice.deep,
        'fast' => AIAssistantModelChoice.fast,
        'light' => AIAssistantModelChoice.light,
        _ => null,
      };
}

/// Una opción del selector: el modelo que la atiende hoy y su precio por
/// millón de tokens (de la única lista de precios, en el servidor).
@immutable
class AIAssistantModelOption {
  const AIAssistantModelOption({
    required this.choice,
    required this.model,
    this.inputMicrousdPerMTok,
    this.outputMicrousdPerMTok,
  });

  final AIAssistantModelChoice choice;
  final String model;
  final int? inputMicrousdPerMTok;
  final int? outputMicrousdPerMTok;

  String get label => claudeModelLabel(model);
}

/// «claude-opus-5-5» → «Opus 5.5»; «claude-sonnet-5» → «Sonnet 5». Un nombre
/// que no sigue esa forma se muestra tal cual: nunca se inventa uno.
String claudeModelLabel(String model) {
  final match = RegExp(r'^claude-([a-z]+)-(\d+)(?:-(\d{1,2}))?(?:-\d{8})?$')
      .firstMatch(model);
  if (match == null) return model;
  final family = match.group(1)!;
  final minor = match.group(3);
  return '${family[0].toUpperCase()}${family.substring(1)} '
      '${match.group(2)}${minor == null ? '' : '.$minor'}';
}

/// Qué modelo contestó una respuesta y, para quien administra, cuánto costó.
@immutable
class AIAssistantRunMeta {
  const AIAssistantRunMeta({
    required this.runId,
    required this.model,
    required this.costMicrousd,
  });

  factory AIAssistantRunMeta.fromJson(Map<String, Object?> json) {
    final runId = json['runId'];
    final model = json['model'];
    final cost = json['costMicrousd'];
    if (runId is! String || runId.isEmpty) {
      throw const FormatException('assistant run meta without a run');
    }
    return AIAssistantRunMeta(
      runId: runId,
      model: model is String && model.isNotEmpty ? model : null,
      costMicrousd: cost is num && cost >= 0 ? cost.toInt() : null,
    );
  }

  final String runId;
  final String? model;
  final int? costMicrousd;

  /// «Opus 5.5 · US$0,05», o sólo el modelo si el costo no se ve.
  String? get byline {
    final name = model == null ? null : claudeModelLabel(model!);
    if (name == null) return null;
    final cost = costMicrousd;
    return cost == null ? name : '$name · ${formatAnswerCost(cost)}';
  }
}

/// De dónde sale la cifra de lo que queda.
enum ClaudeCreditBasis {
  /// El saldo anotado de la Consola menos lo gastado desde entonces.
  anchor,

  /// El crédito del mes menos lo gastado en todo el ciclo.
  monthly,

  /// El medidor partió a mitad de ciclo: no se adivina el saldo.
  unknown,
}

/// El tope de gasto del mes del espacio de la Consola que usa el ERP. Cuenta
/// todo lo que el ERP gastó en el mes de la Consola (asistente, chats y
/// tareas) y se reinicia el día 1 a las 00:00 UTC.
@immutable
class ClaudeWorkspaceCap {
  const ClaudeWorkspaceCap({
    required this.capMicrousd,
    required this.spentMicrousd,
    required this.remainingMicrousd,
    this.monthStart,
    this.resetsAt,
  });

  /// Null si no hay tope anotado o la respuesta no lo trae completo.
  static ClaudeWorkspaceCap? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final cap = raw['capMicrousd'];
    final spent = raw['spentMicrousd'];
    final remaining = raw['remainingMicrousd'];
    if (cap is! num ||
        cap <= 0 ||
        spent is! num ||
        spent < 0 ||
        remaining is! num) {
      return null;
    }
    return ClaudeWorkspaceCap(
      capMicrousd: cap.toInt(),
      spentMicrousd: spent.toInt(),
      remainingMicrousd: remaining.toInt(),
      monthStart: ClaudeCreditStatus._time(raw['monthStart']),
      resetsAt: ClaudeCreditStatus._time(raw['resetsAt']),
    );
  }

  final int capMicrousd;
  final int spentMicrousd;
  final int remainingMicrousd;
  final DateTime? monthStart;
  final DateTime? resetsAt;

  double get usedFraction =>
      (spentMicrousd / capMicrousd).clamp(0.0, 1.0).toDouble();

  bool get reached => remainingMicrousd <= 0;
}

/// El crédito de Claude del taller, como lo calcula `ai_credit_status_v1`.
@immutable
class ClaudeCreditStatus {
  const ClaudeCreditStatus({
    required this.configured,
    this.basis = ClaudeCreditBasis.unknown,
    this.countedSince,
    this.cycleStart,
    this.nextCreditAt,
    this.creditDay,
    this.monthlyCreditMicrousd = 0,
    this.anchorBalanceMicrousd,
    this.anchorAt,
    this.spentAssistantMicrousd = 0,
    this.spentChatsMicrousd = 0,
    this.spentErpTasksMicrousd = 0,
    this.spentTotalMicrousd = 0,
    this.remainingMicrousd,
    this.workspaceCap,
    this.runsOutAt,
  });

  static const ClaudeCreditStatus notConfigured =
      ClaudeCreditStatus(configured: false);

  factory ClaudeCreditStatus.fromJson(Map<String, Object?> json) {
    if (json['configured'] != true) return notConfigured;
    final spent = json['spentMicrousd'];
    final spentMap = spent is Map ? spent : const <Object?, Object?>{};
    return ClaudeCreditStatus(
      configured: true,
      basis: switch (json['basis']) {
        'anchor' => ClaudeCreditBasis.anchor,
        'monthly' => ClaudeCreditBasis.monthly,
        _ => ClaudeCreditBasis.unknown,
      },
      countedSince: _time(json['countedSince']),
      cycleStart: _time(json['cycleStart']),
      nextCreditAt: _time(json['nextCreditAt']),
      creditDay: switch (json['creditDay']) {
        final int day when day >= 1 && day <= 31 => day,
        _ => null,
      },
      monthlyCreditMicrousd: _micro(json['monthlyCreditMicrousd']) ?? 0,
      anchorBalanceMicrousd: _micro(json['anchorBalanceMicrousd']),
      anchorAt: _time(json['anchorAt']),
      spentAssistantMicrousd: _micro(spentMap['assistant']) ?? 0,
      spentChatsMicrousd: _micro(spentMap['chats']) ?? 0,
      spentErpTasksMicrousd: _micro(spentMap['erpTasks']) ?? 0,
      spentTotalMicrousd: _micro(spentMap['total']) ?? 0,
      remainingMicrousd: _signedMicro(json['remainingMicrousd']),
      workspaceCap: ClaudeWorkspaceCap.tryParse(json['workspaceCap']),
      runsOutAt: _time(json['runsOutAt']),
    );
  }

  final bool configured;
  final ClaudeCreditBasis basis;
  final DateTime? countedSince;
  final DateTime? cycleStart;
  final DateTime? nextCreditAt;

  /// El día del mes en que llega el crédito (el 31 cae el último día de un
  /// mes más corto).
  final int? creditDay;
  final int monthlyCreditMicrousd;
  final int? anchorBalanceMicrousd;
  final DateTime? anchorAt;
  final int spentAssistantMicrousd;
  final int spentChatsMicrousd;
  final int spentErpTasksMicrousd;
  final int spentTotalMicrousd;
  final int? remainingMicrousd;

  /// El tope del espacio de la Consola, si está anotado.
  final ClaudeWorkspaceCap? workspaceCap;

  /// Hasta cuándo alcanza al ritmo de los últimos días. Viene sólo cuando se
  /// acaba antes de renovarse.
  final DateTime? runsOutAt;

  /// No alcanza hasta que se renueve, y todavía queda.
  bool get fallsShort => runsOutAt != null && !stopped;

  /// Si lo que manda hoy es el tope del espacio y no el crédito: se acaba
  /// primero, o el saldo del crédito no se sabe todavía.
  bool get capBinds {
    final cap = workspaceCap;
    if (cap == null) return false;
    final remaining = remainingMicrousd;
    return remaining == null || cap.remainingMicrousd < remaining;
  }

  /// Contra qué cifra se mide lo que queda: el saldo anotado o el crédito del
  /// mes. Null cuando el saldo no se sabe.
  int? get referenceMicrousd => switch (basis) {
        ClaudeCreditBasis.anchor => anchorBalanceMicrousd,
        ClaudeCreditBasis.monthly => monthlyCreditMicrousd,
        ClaudeCreditBasis.unknown => null,
      };

  /// La parte usada de la cifra de referencia, entre 0 y 1.
  double? get usedFraction {
    final reference = referenceMicrousd;
    final remaining = remainingMicrousd;
    if (reference == null || remaining == null || reference <= 0) return null;
    return ((reference - remaining) / reference).clamp(0.0, 1.0).toDouble();
  }

  bool get exhausted => remainingMicrousd != null && remainingMicrousd! <= 0;

  /// Claude no contesta: se acabó el crédito o se llegó al tope del mes.
  bool get stopped => exhausted || (workspaceCap?.reached ?? false);

  /// Lo que de verdad le queda al ERP: lo primero que se acaba entre el
  /// crédito y el tope del mes. Null mientras no se sepa ninguno.
  int? get availableMicrousd =>
      capBinds ? workspaceCap!.remainingMicrousd : remainingMicrousd;

  /// La parte usada de [availableMicrousd], entre 0 y 1.
  double? get availableUsedFraction =>
      capBinds ? workspaceCap!.usedFraction : usedFraction;

  static DateTime? _time(Object? value) =>
      value is String ? DateTime.tryParse(value)?.toLocal() : null;

  static int? _micro(Object? value) =>
      value is num && value >= 0 ? value.toInt() : null;

  static int? _signedMicro(Object? value) =>
      value is num ? value.toInt() : null;
}

/// Lo último que pasó con los modelos de Claude (`claude_model_notices_v1`):
/// uno que entró, uno que no pasó su prueba, uno que falló y volvió. El texto
/// lo escribe la base, en una línea.
@immutable
class ClaudeModelNotice {
  const ClaudeModelNotice({
    required this.kind,
    required this.model,
    required this.text,
    required this.at,
  });

  /// Null si le falta algo: un aviso a medias no se muestra.
  static ClaudeModelNotice? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final kind = raw['kind'];
    final model = raw['model'];
    final text = raw['text'];
    final at = ClaudeCreditStatus._time(raw['at']);
    if (kind is! String || model is! String || text is! String || at == null) {
      return null;
    }
    return text.trim().isEmpty
        ? null
        : ClaudeModelNotice(kind: kind, model: model, text: text, at: at);
  }

  final String kind;
  final String model;
  final String text;
  final DateTime at;

  /// Este modelo pasó a usarse hace poco.
  bool get isChange => kind == 'changed';
}

/// US$ con coma decimal y punto de miles, a dos decimales: «US$1.234,56».
String formatUsd(int microusd) {
  final negative = microusd < 0;
  final cents = (microusd.abs() + 5000) ~/ 10000;
  final whole = cents ~/ 100;
  final fraction = (cents % 100).toString().padLeft(2, '0');
  final digits = whole.toString();
  final grouped = StringBuffer();
  for (var index = 0; index < digits.length; index++) {
    if (index > 0 && (digits.length - index) % 3 == 0) grouped.write('.');
    grouped.write(digits[index]);
  }
  return '${negative ? '-' : ''}US\$$grouped,$fraction';
}

/// Lo que costó una respuesta: menos de un centavo se dice así, no «US$0,00».
String formatAnswerCost(int microusd) =>
    microusd > 0 && microusd < 5000 ? 'menos de US\$0,01' : formatUsd(microusd);

/// Precio por millón de tokens sin decimales de sobra: «US$4», «US$0,10».
String formatPricePerMTok(int microusd) {
  if (microusd % 1000000 == 0) return 'US\$${microusd ~/ 1000000}';
  return formatUsd(microusd);
}

const List<String> _months = <String>[
  'ene', 'feb', 'mar', 'abr', 'may', 'jun', //
  'jul', 'ago', 'sept', 'oct', 'nov', 'dic',
];

/// «25 dic».
String formatShortDate(DateTime value) =>
    '${value.day} ${_months[value.month - 1]}';

/// «4 dic, 23:57».
String formatShortDateTime(DateTime value) =>
    '${formatShortDate(value)}, ${formatClock(value)}';

/// «21:00».
String formatClock(DateTime value) =>
    '${value.hour.toString().padLeft(2, '0')}:'
    '${value.minute.toString().padLeft(2, '0')}';

/// Cuándo vuelve algo que vuelve a una hora: «31 dic a las 21:00», o sólo
/// «25 dic» si vuelve a la medianoche.
String formatComeback(DateTime value) => value.hour == 0 && value.minute == 0
    ? formatShortDate(value)
    : '${formatShortDate(value)} a las ${formatClock(value)}';

/// El inicio del mes siguiente de la Consola (00:00 UTC del día 1), en la
/// hora del equipo: cuando se reinicia el tope del espacio.
DateTime nextConsoleMonthStart(DateTime now) {
  final utc = now.toUtc();
  return DateTime.utc(utc.year, utc.month + 1).toLocal();
}
