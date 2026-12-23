import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../models/job_quote_adjust.dart';
import 'job_approval_service.dart' show JobApprovalChannel;

/// Lee y aplica el ajuste de un presupuesto (`job_quote_adjust_v1`,
/// `adjust_job_quote_v1`, 20261217180000).
class JobQuoteAdjustService {
  JobQuoteAdjustService({SupabaseClient? client}) : _client = client;

  static JobQuoteAdjustService shared = JobQuoteAdjustService();

  final SupabaseClient? _client;

  SupabaseClient get _supabase => _client ?? Supabase.instance.client;

  /// El presupuesto como está hoy. Si ya no se puede ajustar, [refusal] trae
  /// el motivo.
  Future<({JobQuoteAdjustment? quote, String? refusal})> load(
    String jobId, {
    String? conversationId,
  }) async {
    final raw = await _supabase.rpc(
      'job_quote_adjust_v1',
      params: {'p_job_id': jobId, 'p_conversation_id': conversationId},
    );
    final quote = JobQuoteAdjustment.fromMap(raw);
    final message = raw is Map ? raw['message']?.toString().trim() ?? '' : '';
    return (
      quote: quote,
      refusal: quote != null
          ? null
          : message.isEmpty
              ? 'No se pudo leer el presupuesto.'
              : message,
    );
  }

  /// El mensaje con lo que se apagó. Nulo si el presupuesto ya no se ajusta.
  Future<JobQuoteAdjustMessage?> preview(
    String jobId,
    JobQuoteOut out, {
    String? conversationId,
  }) async =>
      JobQuoteAdjustMessage.fromMap(await _supabase.rpc(
        'job_quote_adjust_v1',
        params: {
          'p_job_id': jobId,
          'p_conversation_id': conversationId,
          'p_out': out.toJson(),
        },
      ));

  /// Todo o nada: si no sale o no se puede aprobar, el presupuesto queda como
  /// estaba. La misma [operationKey] es una sola vez.
  Future<JobQuoteAdjustResult> apply({
    required String jobId,
    required JobQuoteOut out,
    required String seen,
    required JobQuoteThen then,
    required String operationKey,
    JobApprovalChannel? channel,
    String? conversationId,
  }) async {
    try {
      final raw = await _supabase.rpc(
        'adjust_job_quote_v1',
        params: {
          'p_job_id': jobId,
          'p_out': out.toJson(),
          'p_seen': seen,
          'p_then': then.code,
          'p_channel': channel?.code,
          'p_conversation_id': conversationId,
          'p_operation_key': operationKey,
        },
      );
      return JobQuoteAdjustResult.fromMap(raw, then);
    } on PostgrestException catch (error) {
      debugPrint('[JobQuoteAdjust] rejected code=${error.code}');
      return JobQuoteAdjustResult(
        ok: false,
        then: then,
        reason: error.code,
        message: error.code == '42501'
            ? 'Tu usuario no puede cambiar presupuestos.'
            : JobQuoteAdjustResult.fallbackMessage,
      );
    } catch (error) {
      debugPrint('[JobQuoteAdjust] unconfirmed $error');
      return const JobQuoteAdjustResult.unknown();
    }
  }
}

/// La hoja abierta: lo que se leyó, lo que se apagó y el mensaje que iría.
class JobQuoteAdjustController extends ChangeNotifier {
  JobQuoteAdjustController({
    required this.jobId,
    this.conversationId,
    JobQuoteAdjustService? service,
    this.previewDelay = const Duration(milliseconds: 300),
  }) : _service = service ?? JobQuoteAdjustService.shared;

  final String jobId;
  final String? conversationId;
  final Duration previewDelay;
  final JobQuoteAdjustService _service;

  JobQuoteAdjustment? _quote;
  JobQuoteOut _out = const JobQuoteOut();
  JobQuoteAdjustMessage? _message;
  JobQuoteOut _messageOut = const JobQuoteOut();
  String? _refusal;
  String? _notice;
  bool _loading = false;
  JobQuoteThen? _applying;
  Timer? _previewTimer;
  int _previewRun = 0;
  bool _disposed = false;

  /// La orden que está por salir y su llave: repetirla no la hace dos veces.
  String? _order;
  String? _operationKey;

  JobQuoteAdjustment? get quote => _quote;
  JobQuoteOut get out => _out;
  bool get loading => _loading;

  /// Ya no se puede ajustar, o no se pudo leer.
  String? get refusal => _refusal;

  /// Lo que no salió, o que otra persona lo cambió.
  String? get notice => _notice;
  JobQuoteThen? get applying => _applying;

  /// Lo que le llegaría. Mientras se vuelve a escribir, [messageStale].
  String get message => _message?.text ?? _quote?.message.text ?? '';
  bool get messageStale => _messageOut != _out;

  double get total => _quote?.totalWith(_out) ?? 0;
  double get before => _quote?.totalWith(const JobQuoteOut()) ?? 0;
  double get later => _quote?.laterWith(_out) ?? 0;

  /// Lo que Claude propone dejar, con las líneas que siguen en el presupuesto.
  /// Nulo si no propuso ninguna.
  JobQuoteOut? get proposed {
    final quote = _quote;
    final out = quote?.proposal?.out.keeping(quote.lines);
    return out == null || out.isEmpty ? null : out;
  }

  /// Queda para después lo mismo que propuso.
  bool get followsProposal => proposed?.leavesSame(_out) ?? false;

  /// El cliente ya dijo que sí a lo demás: falta anotarlo, no preguntarle.
  bool get alreadyAgreed => _quote?.proposal?.agreed ?? false;

  bool get canAgree => _applying == null && (_quote?.canAgree(_out) ?? false);
  bool get canSend => canAgree && _quote?.via != null;
  bool get canSave => canAgree && _out.isNotEmpty;

  Future<void> load() async {
    if (_loading) return;
    final first = _quote == null;
    _loading = true;
    _refusal = null;
    _notify();
    try {
      final read = await _service.load(jobId, conversationId: conversationId);
      _quote = read.quote;
      _refusal = read.refusal;
      // La primera vez parte de lo que propuso Claude; al volver a leer manda lo
      // que eligió la persona.
      _out = read.quote == null
          ? const JobQuoteOut()
          : first
              ? proposed ?? const JobQuoteOut()
              : _out.keeping(read.quote!.lines);
      _message = null;
      _recall(_out);
    } catch (error) {
      debugPrint('[JobQuoteAdjust] load failed: $error');
      _refusal = 'No se pudo leer el presupuesto.';
    } finally {
      _loading = false;
      _notify();
    }
    if (messageStale) _writeSoon(Duration.zero);
  }

  /// Queda entera.
  void keep(JobQuoteAdjustLine line) => _choose(_out.withAll(line));

  /// Sale entera.
  void leaveForLater(JobQuoteAdjustLine line) => _choose(_out.without(line));

  /// Queda un solo lado.
  void keepOnly(JobQuoteAdjustLine line, JobQuoteSide side) =>
      _choose(_out.withOnly(line, side));

  /// Con otro repuesto; nulo, el que trae. Con un tope puesto se vuelve a
  /// armar: lo que se ahorra puede alcanzar para algo más.
  void usePart(JobQuoteAdjustLine line, JobQuotePart? part) {
    final next = _out.withPart(line, part);
    final cap = _cap;
    if (cap == null) return _choose(next);
    _choose(_quote!.upTo(cap, parts: next.parts));
    _cap = cap;
  }

  /// De vuelta a lo que propuso Claude.
  void useProposal() {
    if (proposed case final out?) _choose(out.withParts(_out.parts));
  }

  /// El presupuesto entero, con los repuestos elegidos.
  void keepAll() => _choose(JobQuoteOut(const {}, _out.parts));

  /// Esencial, Recomendado o Completo.
  void useKind(String kind) => _choose(_quote!.kinds
      .firstWhere((one) => one.$1 == kind)
      .$2
      .withParts(_out.parts));

  /// Lo que puede gastar el cliente, mientras el presupuesto siga siendo ése.
  double? get cap => _cap;
  double? _cap;

  /// Hasta donde alcance [cap]; nulo lo quita y deja lo elegido.
  void useCap(double? cap) {
    if (_applying != null || cap == _cap) return;
    if (cap != null) _choose(_quote!.upTo(cap, parts: _out.parts));
    _cap = cap;
    _notify();
  }

  void _choose(JobQuoteOut next) {
    if (_applying != null) return;
    final capped = _cap != null;
    _cap = null;
    if (next == _out) {
      if (capped) _notify();
      return;
    }
    _out = next;
    _notice = null;
    _recall(next);
    _notify();
    _writeSoon(previewDelay);
  }

  /// Los dos mensajes que ya vinieron con la lectura no se vuelven a pedir: el
  /// presupuesto entero y el de la propuesta.
  void _recall(JobQuoteOut out) {
    final quote = _quote;
    if (quote == null) return;
    final known = out.isEmpty
        ? quote.message
        : out == quote.proposal?.out
            ? quote.proposal?.message
            : null;
    if (known != null) {
      _message = known;
      _messageOut = out;
    } else if (_message == null) {
      _message = quote.message;
      _messageOut = const JobQuoteOut();
    }
  }

  void _writeSoon(Duration wait) {
    _previewTimer?.cancel();
    final run = ++_previewRun;
    if (!messageStale) return;
    _previewTimer = Timer(wait, () => unawaited(_write(run)));
  }

  Future<void> _write(int run) async {
    final asked = _out;
    try {
      final message =
          await _service.preview(jobId, asked, conversationId: conversationId);
      if (_disposed || run != _previewRun) return;
      if (message == null || message.seen != _quote?.message.seen) {
        // Otra persona cambió el presupuesto: se vuelve a leer.
        await _reload();
        return;
      }
      _message = message;
      _messageOut = asked;
      _notify();
    } catch (error) {
      // Sin conexión, el mensaje queda atenuado: igual lo escribe la base al
      // enviarlo.
      debugPrint('[JobQuoteAdjust] preview failed: $error');
    }
  }

  Future<void> _reload() async {
    await load();
    if (_quote != null) {
      _notice = 'Alguien cambió el presupuesto recién. Se volvió a cargar.';
      _notify();
    }
  }

  /// Envía, anota el sí o guarda. Devuelve lo que quedó, o nulo si no se
  /// hizo: entonces [notice] dice por qué.
  Future<JobQuoteAdjustResult?> apply(
    JobQuoteThen then, {
    JobApprovalChannel? channel,
  }) async {
    final quote = _quote;
    if (quote == null || _applying != null) return null;
    final order =
        [then.code, channel?.code, quote.message.seen, _out.toJson()].join('|');
    if (_order != order) {
      _order = order;
      _operationKey = const Uuid().v4();
    }
    _previewTimer?.cancel();
    _applying = then;
    _notice = null;
    _notify();
    final result = await _service.apply(
      jobId: jobId,
      out: _out,
      seen: quote.message.seen,
      then: then,
      channel: channel,
      conversationId: conversationId,
      operationKey: _operationKey!,
    );
    _applying = null;
    if (result.ok) {
      _notify();
      return result;
    }
    _notice = result.message ?? JobQuoteAdjustResult.fallbackMessage;
    _notify();
    if (result.changedMeanwhile) {
      await _reload();
    } else if (messageStale) {
      _writeSoon(Duration.zero);
    }
    return null;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _previewTimer?.cancel();
    super.dispose();
  }
}
