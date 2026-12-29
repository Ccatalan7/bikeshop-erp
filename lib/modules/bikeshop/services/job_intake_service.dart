import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/services/tenant_service.dart';
import '../models/job_intake.dart';

/// Lo que «Recibir» lee de la base (flujo del trabajo, bloque 3): los
/// interruptores del taller y qué componentes se reciben más. Uno para toda la
/// app: la tabla y el formulario abren el alta igual.
///
/// Si el interruptor no se puede leer, el alta abre con el formulario de
/// antes: es el camino que ya funcionaba.
class JobIntakeService extends ChangeNotifier {
  JobIntakeService._();

  static final JobIntakeService shared = JobIntakeService._();

  JobIntakeMode _mode = JobIntakeMode.off;
  bool _loaded = false;
  String? _loadedTenantId;
  bool _quickReview = false;
  bool _askedPrice = false;
  Future<JobIntakeMode>? _loading;

  JobIntakeMode get mode => _mode;
  bool get enabled => _mode == JobIntakeMode.on;
  bool get loaded => _loaded;

  bool get quickReviewEnabled =>
      _quickReview && _loadedTenantId == TenantService().currentTenantId;

  /// «Recibir» dice que la bici entra sin precio cuando lo que pidió lo tiene,
  /// y lo agrega en el mismo toque.
  bool get receivesWithPrice =>
      _askedPrice && _loadedTenantId == TenantService().currentTenantId;

  static const quickReviewSettingKey = 'quick_review';
  static const askedPriceSettingKey = 'intake_asked_price';

  static ({JobIntakeMode intake, bool quickReview, bool askedPrice})
      settingsFromRows(
    Iterable<Map<String, dynamic>> rows,
  ) {
    final settings = {for (final row in rows) row['key']: row['value']};
    return (
      intake: JobIntakeMode.fromCode(settings[JobIntakeMode.settingKey]),
      quickReview: settings[quickReviewSettingKey] == 'on',
      askedPrice: settings[askedPriceSettingKey] == 'on',
    );
  }

  /// Una sola lectura por taller para las tres opciones. [force] las refresca.
  Future<JobIntakeMode> load({bool force = false}) {
    if (_loaded &&
        !force &&
        (_loadedTenantId == null ||
            _loadedTenantId == TenantService().currentTenantId)) {
      return Future.value(_mode);
    }
    return _loading ??= _read().whenComplete(() => _loading = null);
  }

  Future<JobIntakeMode> _read() async {
    try {
      final tenantId = await TenantService().getTenantId();
      if (tenantId == null) return _mode;
      final rows = await Supabase.instance.client
          .from('company_settings')
          .select('key,value')
          .eq('tenant_id', tenantId)
          .inFilter('key', const [
        JobIntakeMode.settingKey,
        quickReviewSettingKey,
        askedPriceSettingKey,
      ]);
      if (tenantId != TenantService().currentTenantId) return JobIntakeMode.off;
      final settings = settingsFromRows(rows);
      final changed = settings.intake != _mode ||
          settings.quickReview != _quickReview ||
          settings.askedPrice != _askedPrice ||
          tenantId != _loadedTenantId;
      _loaded = true;
      _loadedTenantId = tenantId;
      _quickReview = settings.quickReview;
      _askedPrice = settings.askedPrice;
      _mode = settings.intake;
      if (changed) notifyListeners();
    } catch (error) {
      if (_quickReview || _askedPrice) {
        _quickReview = _askedPrice = false;
        notifyListeners();
      }
      debugPrint('job intake mode read failed: $error');
    }
    return _mode;
  }

  /// Cuántas veces se recibió cada componente en el último año, para poner
  /// los más comunes a un toque. Vacío si no se pudo leer: queda «Otro».
  Future<Map<String, int>> subjectUsage() async {
    try {
      final tenantId = await TenantService().getTenantId();
      if (tenantId == null) return const {};
      final since = DateTime.now()
          .toUtc()
          .subtract(const Duration(days: 365))
          .toIso8601String();
      final rows = await Supabase.instance.client
          .from('mechanic_jobs')
          .select('subject_id')
          .eq('tenant_id', tenantId)
          .not('subject_id', 'is', null)
          .isFilter('deleted_at', null)
          .gte('created_at', since)
          .limit(1000);
      return jobIntakeSubjectUsage(rows);
    } catch (error) {
      debugPrint('job intake subject usage read failed: $error');
      return const {};
    }
  }

  @visibleForTesting
  void debugSetMode(JobIntakeMode mode) {
    _mode = mode;
    _loaded = true;
    notifyListeners();
  }
}
