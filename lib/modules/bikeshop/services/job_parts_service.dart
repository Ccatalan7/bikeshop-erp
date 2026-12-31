import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/services/tenant_service.dart';
import '../../../shared/services/tenant_table_changes.dart';
import '../../inventory/services/stock_count_service.dart';
import '../../messaging/providers/chat_provider.dart';
import '../../purchases/services/supplier_box_service.dart';
import '../models/job_parts.dart';
import 'chat_review_service.dart';

/// Los repuestos que esperan los trabajos, leídos de la base (`job_parts_v1`,
/// 20261218030000). Una para toda la app: la tabla, la ficha, el calendario y el
/// chat muestran lo mismo, y lo que se decide en una pantalla se ve en las otras.
///
/// Leer también pone al día: la base anota lo que falta, lo une al pedido que lo
/// trae y mueve el trabajo si corresponde. Una base sin la función, o con el
/// interruptor apagado, no muestra nada.
class JobPartsService extends ChangeNotifier {
  JobPartsService({JobPartsGateway? gateway, bool followsStock = false})
      : _gateway = gateway ?? const JobPartsGateway() {
    if (!followsStock) return;
    for (final changes in _stockChanges) {
      changes.addListener(_reload);
    }
  }

  static JobPartsService shared = JobPartsService(followsStock: true);

  /// Una caja que entra o una repisa contada cambian lo que hay.
  static final _stockChanges = [
    SupplierBoxService.changes,
    StockCountService.changes,
  ];

  final JobPartsGateway _gateway;

  Map<String, JobParts> _jobs = const {};
  Future<void>? _loading;

  /// Los trabajos que la base movió al ponerse al día: quien los muestra los lee
  /// de nuevo, sin esperar el aviso de la base.
  final ValueNotifier<List<String>> moved = ValueNotifier(const []);

  JobParts? forJob(String? jobId) => jobId == null ? null : _jobs[jobId];

  /// Todos los que esperan algo, para el pedido a un proveedor.
  Iterable<JobParts> get jobs => _jobs.values;

  /// Lee todos. Nunca lanza: la tabla sirve igual sin esto.
  Future<void> load() =>
      _loading ??= _read().whenComplete(() => _loading = null);

  void _reload() => unawaited(load());

  int _watchers = 0;
  Future<AsyncCallback?>? _following;
  Timer? _changed;

  /// Una pantalla abierta: lo que se decide en otro equipo llega solo. Cada
  /// [watch] va con su [unwatch].
  void watch() {
    if (_watchers++ > 0) return;
    _following = _gateway.follow(_soon).catchError((Object error) {
      debugPrint('[JobParts] follow: $error');
      return null;
    });
  }

  void unwatch() {
    if (_watchers == 0 || --_watchers > 0) return;
    _changed?.cancel();
    final following = _following;
    _following = null;
    unawaited(following?.then((stop) => stop?.call()));
  }

  /// Una decisión toca dos tablas: es una sola lectura. Leer no escribe si no
  /// hay nada que poner al día, así que dos equipos abiertos no se responden.
  void _soon() {
    _changed?.cancel();
    _changed = Timer(const Duration(milliseconds: 400), _reload);
  }

  Future<void> _read() async {
    try {
      final read = await _gateway.load();
      if (read == null) return;
      _jobs = {for (final job in read.jobs) job.jobId: job};
      _publish(read);
    } catch (error) {
      debugPrint('[JobParts] load: $error');
    }
  }

  /// Lee uno: acaba de cambiar y su panel está abierto. Devuelve si se pudo.
  Future<bool> loadJob(String jobId) async {
    try {
      _keep(jobId, await _gateway.load([jobId]));
      return true;
    } catch (error) {
      debugPrint('[JobParts] job: $error');
      return false;
    }
  }

  /// Guarda lo que dijo una persona. Lanza si no se guardó.
  Future<void> decide(
    String jobId,
    JobPart part,
    JobPartDecision decision, {
    String? supplierId,
    DateTime? expectedOn,
  }) async =>
      _keep(
        jobId,
        await _gateway.decide(part.id, decision, {
          if (supplierId != null) 'supplier_id': supplierId,
          if (expectedOn != null) 'expected_on': _date(expectedOn),
        }),
      );

  /// Contesta lo que el taller dijo por chat que ya pidió: lo confirma, dice que
  /// todavía no o lo deshace. Vale para todo lo que nombra ese mensaje. Lanza si
  /// no se guardó.
  Future<void> answerHeard(
    String jobId,
    JobPartHeard heard,
    ChatReviewCommand answer,
  ) async =>
      _keep(jobId, await _gateway.answerHeard(jobId, heard.id, answer));

  /// [item] se contestó en su chat: cambia lo que se sabe de esos repuestos.
  void followHeard(ChatReviewItem item) {
    if (item.jobId case final jobId? when item.saysOrdered) {
      unawaited(loadJob(jobId));
    }
  }

  /// Deja anotado para cuándo se le va a decir al cliente. Cuenta cuando el
  /// mensaje sale de su chat.
  Future<void> tell(
    String jobId, {
    required String conversationId,
    required DateTime promisedOn,
    required String dayText,
  }) =>
      _gateway.tell(jobId, conversationId, _date(promisedOn), dayText);

  /// Un pedido o un aviso quedó escrito en [chatId]: cuando sale, cambia lo que
  /// se sabe de los repuestos.
  void reloadWhenSent(ChatProvider chats, String chatId) {
    void changed() {
      if (chats.getConversationDraft(chatId) != null) return;
      chats.removeListener(changed);
      // El mensaje acaba de salir: la base lo ve al guardarse.
      Timer(const Duration(seconds: 2), () => unawaited(load()));
    }

    chats.addListener(changed);
  }

  void _keep(String jobId, JobPartsRead? read) {
    if (read == null) return;
    _jobs = {
      for (final entry in _jobs.entries)
        if (entry.key != jobId) entry.key: entry.value,
      for (final job in read.jobs) job.jobId: job,
    };
    _publish(read);
  }

  void _publish(JobPartsRead read) {
    notifyListeners();
    if (read.moved.isNotEmpty) moved.value = read.moved;
  }

  @override
  void dispose() {
    for (final changes in _stockChanges) {
      changes.removeListener(_reload);
    }
    _changed?.cancel();
    moved.dispose();
    super.dispose();
  }
}

String _date(DateTime day) => day.toIso8601String().substring(0, 10);

@immutable
class JobPartsRead {
  const JobPartsRead({this.jobs = const [], this.moved = const []});

  final List<JobParts> jobs;
  final List<String> moved;

  static JobPartsRead? fromMap(Object? raw) {
    if (raw is! Map || raw['jobs'] is! List) return null;
    return JobPartsRead(
      jobs: [
        for (final entry in raw['jobs'] as List)
          if (JobParts.fromMap(entry) case final job?) job,
      ],
      moved: [
        if (raw['moved'] case final List list)
          for (final id in list) id.toString(),
      ],
    );
  }
}

/// El viaje a la base.
class JobPartsGateway {
  const JobPartsGateway();

  SupabaseClient get _supabase => Supabase.instance.client;

  Future<JobPartsRead?> load([List<String>? jobIds]) async {
    try {
      return JobPartsRead.fromMap(
        await _supabase.rpc('job_parts_v1', params: {'p_job_ids': jobIds}),
      );
    } on PostgrestException catch (error) {
      // Una base sin la función todavía: nada que mostrar.
      if (error.code == 'PGRST202') return null;
      rethrow;
    }
  }

  /// Llama a [changed] cuando alguien decide algo de un repuesto. Devuelve cómo
  /// dejar de escuchar.
  Future<AsyncCallback?> follow(VoidCallback changed) async {
    final tenant = await TenantService().getTenantId();
    if (tenant == null) return null;
    final listening = [
      for (final table in const ['supply_needs', 'supply_need_links'])
        await TenantTableChanges.instance.listen(
          client: _supabase,
          tenantId: tenant,
          table: table,
          readRows: false,
          onChange: (_) => changed(),
          onReload: changed,
        ),
    ];
    return () async {
      for (final one in listening) {
        await one.unsubscribe();
      }
    };
  }

  Future<JobPartsRead?> decide(
    String partId,
    JobPartDecision decision,
    Map<String, Object?> details,
  ) async =>
      JobPartsRead.fromMap(
        await _supabase.rpc('job_part_decide_v1', params: {
          'p_need_id': partId,
          'p_action': decision.code,
          'p_details': details,
        }),
      );

  Future<JobPartsRead?> answerHeard(
    String jobId,
    String heardId,
    ChatReviewCommand answer,
  ) async {
    final item = await ChatReviewService().command(heardId, answer);
    if (item.state == ChatReviewState.failed) {
      throw StateError(item.applyError ?? 'chat_review_failed');
    }
    // Si alguien lo resolvió antes, se ve cómo quedó.
    return load([jobId]);
  }

  Future<void> tell(
    String jobId,
    String conversationId,
    String promisedOn,
    String dayText,
  ) =>
      _supabase.rpc('job_part_tell_v1', params: {
        'p_job_id': jobId,
        'p_conversation_id': conversationId,
        'p_promised_on': promisedOn,
        'p_day_text': dayText,
      });
}
