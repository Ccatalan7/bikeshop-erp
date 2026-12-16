/// Cuándo se instala sola una versión que ya está bajada.
///
/// **Por qué (2026-12-16).** Cada versión se bajaba sola en un minuto y después
/// esperaba a que alguien apretara «Reiniciar» en un aviso que se cierra con
/// una X. Medido ese día: un Mac llevaba 12 versiones de atraso y otro 24. Lo
/// que se construye no existe para nadie mientras no se instale.
///
/// Reiniciar toma de 9 a 14 segundos, y se hace sólo cuando no molesta: recién
/// abierta y sin tocar, en una pausa larga, o con el primer toque después de
/// una ausencia. Nunca con algo sin guardar, y como mucho una vez cada
/// [betweenUpdates]: en un día con cinco versiones no se reinicia cinco veces.
library;

/// La app recién abierta: todavía no hay nada que interrumpir.
const Duration openingWindow = Duration(seconds: 60);

/// Sin tocar la app por este rato, nadie la está usando.
const Duration quietEnough = Duration(minutes: 45);

/// Quien vuelve después de esto recién empieza: se actualiza antes de partir.
const Duration longAbsence = Duration(hours: 3);

const Duration betweenUpdates = Duration(hours: 12);

/// Una versión que se intentó sola y no quedó no se vuelve a intentar sola
/// hasta después: si no, un Mac sin internet se reiniciaría en círculos.
const Duration retryAfter = Duration(hours: 24);

/// Por qué una versión lista todavía espera. El código viaja al servidor
/// (`app_installation_checkin_v1`), para saber desde lejos qué la detiene.
enum AutoUpdateWait {
  off('off'),
  failed('failed'),
  tried('tried'),
  recent('recent'),
  inUse('in_use'),
  saving('saving'),
  unsaved('unsaved');

  const AutoUpdateWait(this.code);

  final String code;
}

/// Lo que se sabe en el momento de decidir.
class AutoUpdateFacts {
  const AutoUpdateFacts({
    required this.enabled,
    required this.failed,
    required this.openFor,
    required this.touched,
    required this.idleFor,
    required this.isSaving,
    required this.hasUnsavedWork,
    this.sinceInstalled,
    this.sinceTried,
    this.absence,
  });

  /// El interruptor del taller (`company_settings.desktop_auto_update`).
  final bool enabled;

  /// La preparación o la instalación anterior terminó mal.
  final bool failed;

  /// Hace cuánto se instaló la versión que está corriendo.
  final Duration? sinceInstalled;

  /// Hace cuánto se intentó instalar sola esta misma versión.
  final Duration? sinceTried;

  final Duration openFor;
  final bool touched;
  final Duration idleFor;

  /// Cuánto duró la ausencia de quien acaba de volver, si es eso lo que
  /// despertó la pregunta.
  final Duration? absence;

  final bool isSaving;

  /// Se pregunta al final, y sólo si todo lo demás dice que sí: arma la huella
  /// de los formularios abiertos.
  final bool Function() hasUnsavedWork;
}

/// `null`: ahora. Si no, por qué espera.
AutoUpdateWait? autoUpdateWait(AutoUpdateFacts facts) {
  if (!facts.enabled) return AutoUpdateWait.off;
  if (facts.failed) return AutoUpdateWait.failed;
  final sinceTried = facts.sinceTried;
  if (sinceTried != null && sinceTried < retryAfter) {
    return AutoUpdateWait.tried;
  }
  final sinceInstalled = facts.sinceInstalled;
  if (sinceInstalled != null && sinceInstalled < betweenUpdates) {
    return AutoUpdateWait.recent;
  }
  final absence = facts.absence;
  final free = (facts.openFor <= openingWindow && !facts.touched) ||
      facts.idleFor >= quietEnough ||
      (absence != null && absence >= longAbsence);
  if (!free) return AutoUpdateWait.inUse;
  if (facts.isSaving) return AutoUpdateWait.saving;
  if (facts.hasUnsavedWork()) return AutoUpdateWait.unsaved;
  return null;
}

/// `macos-v1.0.106-735` → `1.0.106`, como la nombra una persona.
String plainVersion(String tag) {
  final match = RegExp(r'v(\d+(?:\.\d+)+)').firstMatch(tag);
  return match?.group(1) ?? tag;
}
