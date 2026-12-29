import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/services/device_identity.dart';
import '../../../shared/services/phone_links.dart';
import '../../../shared/services/tenant_service.dart';
import '../../../shared/services/tenant_table_changes.dart';
import '../../../shared/utils/notification_deep_link.dart';

/// Un teléfono al que se le puede pasar una tarea. [mine] es el de la misma
/// cuenta que está abierta en este equipo. [away] es el de quien manda, que vive
/// afuera: se puede elegir, pero nunca viene puesto, porque un ingreso del taller
/// le sonaría de madrugada. [gone] es el de quien ya marcó su salida: el
/// computador del taller sigue con su cuenta y la bici la tiene otra persona. Con
/// [linkId] es un aparato vinculado con este computador (`phone_links`), con la
/// cuenta que tenga.
@immutable
class PhoneTarget {
  const PhoneTarget(
      {required this.userId,
      required this.name,
      this.device,
      required this.mine,
      this.away = false,
      this.gone = false,
      this.rings = true,
      this.linkId});

  factory PhoneTarget.fromJson(Map json) => PhoneTarget(
      userId: json['userId'] as String,
      name: json['name'] as String? ?? 'Equipo',
      device: json['device'] as String?,
      mine: json['mine'] == true,
      away: json['away'] == true,
      gone: json['gone'] == true);

  /// Nulo si a ese celular hoy no se le puede mandar nada.
  static PhoneTarget? linked(PhoneLink link) => link.person == null
      ? null
      : PhoneTarget(
          userId: link.person!,
          name: link.personName ?? 'Equipo',
          device: link.phoneName,
          mine: false,
          gone: link.gone,
          rings: link.rings,
          linkId: link.id);

  final String userId, name;
  final String? device, linkId;
  final bool mine, away, gone;

  /// Le llega la notificación. Si no, la tarea se abre con el código QR.
  final bool rings;

  String get id => linkId ?? userId;

  String get label => mine || linkId != null
      ? device ?? (mine ? 'Tu celular' : 'Celular')
      : 'Celular de $name';
}

enum PhoneHandoffState {
  /// Salió del computador; nadie lo ha abierto.
  sent,

  /// Abierto en el teléfono.
  open,

  /// Las fotos ya están arriba.
  photo,

  /// En el teléfono pidieron seguir con el diagnóstico o con la firma: falta
  /// guardar el trabajo.
  review,
  done,

  /// Se trajo de vuelta al computador, o venció.
  back;

  bool get over => this == done || this == back;
}

/// Cómo le fue a la notificación que salió hacia el teléfono. A uno que no las
/// recibe ([silent]) no le llega ninguna: lee el código.
enum PhoneRing { sending, sent, lost, silent }

/// Una tarea que pasó del computador al teléfono (`phone_handoffs`,
/// 20261222130000).
@immutable
class PhoneHandoff {
  const PhoneHandoff({
    required this.id,
    required this.bikeId,
    required this.state,
    this.customerName,
    this.setId,
    this.jobBikeId,
    this.jobId,
    this.rang,
    this.said = const {},
    this.canReview = false,
    this.canSign = false,
    this.isReview = false,
  });

  factory PhoneHandoff.fromJson(Map json) => PhoneHandoff(
      id: json['id'] as String,
      bikeId: json['bikeId'] as String,
      state: PhoneHandoffState.values.asNameMap()[json['state']] ??
          PhoneHandoffState.back,
      customerName: json['customerName'] as String?,
      setId: json['setId'] as String?,
      jobBikeId: json['jobBikeId'] as String?,
      jobId: json['jobId'] as String?,
      rang: (json['rang'] as num?)?.toInt(),
      said: Map<String, String>.from(json['said'] as Map? ?? const {}),
      canReview: json['canReview'] == true,
      canSign: json['canSign'] == true,
      isReview: json['kind'] == 'quick_review');

  final String id, bikeId;
  final PhoneHandoffState state;
  final String? customerName;

  /// Las fotos que sacó el teléfono (`bike_photo_sets`).
  final String? setId;

  /// La bici del trabajo, cuando el computador ya lo guardó.
  final String? jobBikeId;

  /// El trabajo de esa bici.
  final String? jobId;

  /// A cuántos teléfonos llegó la notificación: lo anota quien la manda
  /// (20261222180000). Nulo mientras no se sabe.
  final int? rang;

  /// Lo que se confirmó o se corrigió en el teléfono, por `PhotoField.code`
  /// (20261222234000). Vacío es que la bici no lo tiene.
  final Map<String, String> said;
  final bool canReview;

  /// El cliente puede firmar aquí las condiciones con que la deja
  /// (`workshop_reception_mode`, 20261224020000).
  final bool canSign;

  /// Va directo al diagnóstico de un trabajo ya guardado.
  final bool isReview;

  String get route => '$phoneHandoffRoutePrefix$id';

  /// El título con que suena en el teléfono (`phone_handoff_push.ts`).
  String get title {
    final task = isReview ? 'Diagnóstico rápido' : 'Foto de la bici';
    final name = customerName?.trim() ?? '';
    return name.isEmpty ? task : '$task · $name';
  }
}

abstract class PhoneHandoffGateway {
  Future<List<PhoneTarget>> targets();

  /// Con [jobBikeId] va directo al diagnóstico, y la bici y el cliente salen de
  /// ese trabajo.
  Future<PhoneHandoff> start(String id,
      {required PhoneTarget to,
      String? bikeId,
      String? customerId,
      bool canReview = false,
      String? jobBikeId});
  Future<PhoneHandoff?> look(String id);

  /// Lo que se abre solo en este celular: lo que esta persona se mandó hace un rato y
  /// nadie ha abierto (20261228190000).
  Future<PhoneHandoff?> waiting();

  /// Anota lo confirmado o corregido en el teléfono, sin mover la tarea.
  Future<PhoneHandoff> say(String id, Map<String, String> said);

  /// [to] es un estado, o `saved` con [jobBikeId] cuando el computador guardó.
  Future<PhoneHandoff> move(String id, String to,
      {String? setId, String? jobBikeId});

  /// Avisa cuando algo de [id] cambió en el servidor. Devuelve cómo dejar de
  /// escuchar.
  Future<Future<void> Function()> listen(String id, VoidCallback changed);
}

class SupabasePhoneHandoffGateway implements PhoneHandoffGateway {
  const SupabasePhoneHandoffGateway();
  SupabaseClient get _client => Supabase.instance.client;

  /// Los vinculados con este computador, y después los de quienes no tienen uno.
  @override
  Future<List<PhoneTarget>> targets() async {
    final (links, people) = await (
      DeviceIdentity.key().then(SupabasePhoneLinks.shared.of),
      _client.rpc<List<dynamic>>('phone_handoff_targets_v2',
          params: {'p_gone': true}),
    ).wait;
    final linked = links.map(PhoneTarget.linked).nonNulls.toList();
    final known = {for (final phone in linked) phone.userId};
    return [
      ...linked,
      for (final phone in people)
        if (!known.contains((phone as Map)['userId']))
          PhoneTarget.fromJson(phone),
    ];
  }

  @override
  Future<PhoneHandoff> start(String id,
          {required PhoneTarget to,
          String? bikeId,
          String? customerId,
          bool canReview = false,
          String? jobBikeId}) =>
      _call('phone_handoff_start_v2', {
        'p_id': id,
        'p_to_user': to.userId,
        'p_link_id': to.linkId,
        'p_bike_id': bikeId,
        'p_customer_id': customerId,
        'p_can_review': canReview,
        'p_job_bike_id': jobBikeId,
      });

  @override
  Future<PhoneHandoff?> look(String id) async {
    final answer = await _client
        .rpc<Map<String, dynamic>?>('phone_handoff_v1', params: {'p_id': id});
    return answer == null ? null : PhoneHandoff.fromJson(answer);
  }

  @override
  Future<PhoneHandoff?> waiting() async {
    final answer = await _client.rpc<Map<String, dynamic>?>(
        'phone_handoff_waiting_v1',
        params: {'p_device_key': await DeviceIdentity.key()});
    return answer == null ? null : PhoneHandoff.fromJson(answer);
  }

  @override
  Future<PhoneHandoff> say(String id, Map<String, String> said) =>
      _call('phone_handoff_say_v1', {'p_id': id, 'p_said': said});

  @override
  Future<PhoneHandoff> move(String id, String to,
          {String? setId, String? jobBikeId}) =>
      _call('phone_handoff_move_v1', {
        'p_id': id,
        'p_to': to,
        'p_set_id': setId,
        'p_job_bike_id': jobBikeId,
      });

  Future<PhoneHandoff> _call(String name, Map<String, dynamic> params) async {
    final answer =
        await _client.rpc<Map<String, dynamic>>(name, params: params);
    if (answer['error'] case final String error) throw StateError(error);
    return PhoneHandoff.fromJson(answer);
  }

  @override
  Future<Future<void> Function()> listen(
      String id, VoidCallback changed) async {
    final tenant = await TenantService().getTenantId();
    if (tenant == null) throw StateError('Sin taller');
    final subscription = await TenantTableChanges.instance.listen(
      client: _client,
      tenantId: tenant,
      table: 'phone_handoffs',
      readRows: false,
      onChange: (payload) {
        final row = payload.newRecord['id'];
        if (row == null || row == id) changed();
      },
      onReload: changed,
    );
    return subscription.unsubscribe;
  }
}

/// Un traspaso, visto desde cualquiera de las dos pantallas. El aviso en vivo
/// adelanta la noticia; el reloj la asegura si el aviso se pierde.
class PhoneHandoffSession extends ChangeNotifier {
  PhoneHandoffSession(
      {PhoneHandoffGateway? gateway,
      this.patience = const Duration(seconds: 6),
      this.ringPatience = const Duration(seconds: 12)})
      : gateway =
            gateway ?? debugGateway ?? const SupabasePhoneHandoffGateway();

  @visibleForTesting
  static PhoneHandoffGateway? debugGateway;

  final PhoneHandoffGateway gateway;
  final Duration patience;

  /// Pasado esto sin saber si la notificación llegó, se da por perdida.
  final Duration ringPatience;

  List<PhoneTarget> targets = const [];

  /// Ya se supo a qué celulares se puede mandar, aunque sea a ninguno.
  bool loaded = false;

  /// El último al que se le mandó desde este equipo, o el vinculado, o el propio, o
  /// el único que está en el taller. Nulo si hay que elegir.
  PhoneTarget? target;
  PhoneHandoff? current;
  bool sending = false;
  String? problem;

  bool get waiting => current != null && !current!.state.over;

  PhoneRing get ring {
    if (problem != null) return PhoneRing.lost;
    if (target?.rings == false) return PhoneRing.silent;
    final now = current;
    if (sending || now == null) return PhoneRing.sending;
    if (now.rang case final phones?) {
      return phones > 0 ? PhoneRing.sent : PhoneRing.lost;
    }
    return _ringOverdue ? PhoneRing.lost : PhoneRing.sending;
  }

  Future<void> Function()? _again;

  /// Manda otra vez lo último: el servidor deja sin efecto el anterior y en el
  /// teléfono la notificación nueva reemplaza a la que ya estaba.
  Future<void> again() async => _again?.call();

  Timer? _ringClock;
  bool _ringOverdue = false;
  Timer? _clock;
  Future<void> Function()? _silence;
  bool _closed = false, _looking = false;

  /// Con [link], el recién vinculado queda puesto.
  Future<void> loadTargets({PhoneLink? link}) async {
    try {
      final found = await gateway.targets();
      final last =
          (await SharedPreferences.getInstance()).getString(lastPhoneKey);
      if (_closed) return;
      targets = found;
      loaded = true;
      final here = found.where((phone) => !phone.away && !phone.gone);
      target = found.where((phone) => phone.id == link?.id).firstOrNull ??
          found.where((phone) => phone.id == last && !phone.gone).firstOrNull ??
          here.where((phone) => phone.linkId != null).firstOrNull ??
          here.where((phone) => phone.mine).firstOrNull ??
          (here.length == 1 ? here.single : null);
      notifyListeners();
    } on Object catch (error) {
      debugPrint('No se supo a qué teléfonos se puede mandar: $error');
    }
  }

  Future<void> send(PhoneTarget phone,
      {String? bikeId,
      String? customerId,
      bool canReview = false,
      String? jobBikeId}) async {
    if (sending) return;
    _stop();
    current = null;
    _again = () => _send(
        phone,
        (id) => gateway.start(id,
            to: phone,
            bikeId: bikeId,
            customerId: customerId,
            canReview: canReview,
            jobBikeId: jobBikeId));
    await _again!();
  }

  Future<void> _send(
      PhoneTarget phone, Future<PhoneHandoff> Function(String id) start) async {
    if (sending) return;
    sending = true;
    problem = null;
    target = phone;
    _ringOverdue = false;
    notifyListeners();
    try {
      final id = const Uuid().v4();
      final sent = await start(id);
      unawaited(SharedPreferences.getInstance()
          .then((prefs) => prefs.setString(lastPhoneKey, phone.id)));
      if (_closed) return;
      _take(sent);
      // También el de un trabajo ya guardado: hay que saber si sonó.
      _follow(id);
      _ringClock = Timer(ringPatience, () {
        _ringOverdue = true;
        if (!_closed) notifyListeners();
      });
    } on Object catch (error) {
      debugPrint('No se pasó la tarea al teléfono: $error');
      problem = 'No se pudo enviar al celular';
    } finally {
      sending = false;
      if (!_closed) notifyListeners();
    }
  }

  /// El teléfono abre lo que le mandaron. Falso si ya no está esperando.
  Future<bool> open(String id) async {
    final found = await gateway.look(id);
    if (_closed) return false;
    if (found == null || found.state.over) {
      current = found;
      notifyListeners();
      return false;
    }
    _take(await gateway.move(id, PhoneHandoffState.open.name));
    _follow(id);
    return waiting;
  }

  Future<void> move(PhoneHandoffState to, {String? setId}) =>
      _move(to.name, setId: setId);

  /// Lo que dijo la persona con la bici al frente: aparece en el computador.
  Future<void> say(Map<String, String> said) async {
    final id = current?.id;
    if (id == null || !waiting) return;
    _take(await gateway.say(id, said));
  }

  /// El computador guardó el trabajo: el teléfono ya puede revisar esa bici.
  Future<void> saved(String jobBikeId) => _move('saved', jobBikeId: jobBikeId);

  Future<void> _move(String to, {String? setId, String? jobBikeId}) async {
    final id = current?.id;
    if (id == null || !waiting) return;
    _take(await gateway.move(id, to, setId: setId, jobBikeId: jobBikeId));
  }

  /// La tarea vuelve al computador.
  void bringBack() => _end(PhoneHandoffState.back);

  /// El computador terminó con la bici: la guardó, o la dejó.
  void close({required bool saved}) =>
      _end(saved ? PhoneHandoffState.done : PhoneHandoffState.back);

  /// Aquí vale al tiro, aunque el servidor no conteste: el traspaso vence solo.
  void _end(PhoneHandoffState how) {
    final id = current?.id;
    if (id == null || !waiting) return;
    _stop();
    current = null;
    if (!_closed) notifyListeners();
    unawaited(gateway.move(id, how.name).then<void>((_) {},
        onError: (Object error) =>
            debugPrint('El teléfono no supo que terminó: $error')));
  }

  void _follow(String id) {
    _stop();
    _clock = Timer.periodic(patience, (_) => _look(id));
    unawaited(gateway.listen(id, () => _look(id)).then((silence) {
      if (_closed || current?.id != id || !waiting) {
        unawaited(silence());
      } else {
        _silence = silence;
      }
    }, onError: (Object error) {
      debugPrint('Sin aviso en vivo del traspaso: $error');
    }));
  }

  Future<void> _look(String id) async {
    // Al mandarlo de nuevo, el anterior queda sin efecto: eso no es que terminó.
    bool mine() => !_closed && !sending && current?.id == id;
    if (_looking || !mine()) return;
    _looking = true;
    try {
      final now = await gateway.look(id);
      if (mine() && now != null) _take(now);
    } on Object catch (error) {
      debugPrint('No se supo del traspaso: $error');
    } finally {
      _looking = false;
    }
  }

  void _take(PhoneHandoff now) {
    final before = current;
    current = now;
    if (now.state.over) _stop();
    if (!_closed &&
        (before?.id != now.id ||
            before?.state != now.state ||
            before?.setId != now.setId ||
            before?.rang != now.rang ||
            before?.jobBikeId != now.jobBikeId ||
            !mapEquals(before?.said, now.said))) {
      notifyListeners();
    }
  }

  void _stop() {
    _clock?.cancel();
    _clock = null;
    _ringClock?.cancel();
    _ringClock = null;
    final silence = _silence;
    _silence = null;
    if (silence != null) unawaited(silence());
  }

  @override
  void dispose() {
    _closed = true;
    _stop();
    super.dispose();
  }
}

/// Los celulares que siguen con una bici de un ingreso que todavía no se guarda.
/// Cuando el computador lo guarda, les contesta con qué bici de qué trabajo.
class IntakePhones {
  final _byBike = <String, PhoneHandoffSession>{};
  bool _saved = false;

  /// Se queda con [phone] si sigue esperando por la bici que se acaba de
  /// guardar, y si no, lo termina. [bikeId] es nulo cuando no se guardó ninguna.
  /// [gone] llega cuando el formulario ya salió de la pantalla: mientras se cierra
  /// lo sigue mirando, y soltarlo antes lo dejaba mirando uno que ya no existe.
  void keep(PhoneHandoffSession phone,
      {required String? bikeId, required bool canReview, Future<void>? gone}) {
    if (bikeId != null &&
        canReview &&
        phone.waiting &&
        phone.current!.bikeId == bikeId) {
      _byBike.remove(bikeId)?.dispose();
      _byBike[bikeId] = phone;
    } else {
      phone.close(saved: bikeId != null);
      gone == null
          ? phone.dispose()
          : unawaited(gone.whenComplete(phone.dispose));
    }
  }

  /// En el celular de esa bici pidieron el diagnóstico y están esperando.
  bool wantsReview(String? bikeId) =>
      _byBike[bikeId]?.current?.state == PhoneHandoffState.review;

  /// El trabajo quedó guardado. Devuelve las bicis del trabajo que ya se están
  /// abriendo en un celular que las esperaba.
  Future<Set<String>> jobSaved(
      Future<Iterable<({String bikeId, String? jobBikeId})>> Function()
          jobBikes) async {
    final reviewing = <String>{};
    if (_byBike.isEmpty) return reviewing;
    _saved = true;
    try {
      for (final (:bikeId, :jobBikeId) in await jobBikes()) {
        final phone = _byBike[bikeId];
        if (phone == null || jobBikeId == null) continue;
        try {
          await phone.saved(jobBikeId);
          if (wantsReview(bikeId)) reviewing.add(jobBikeId);
        } on Object catch (error) {
          debugPrint('Un celular no supo que el trabajo se guardó: $error');
        }
      }
    } on Object catch (error) {
      debugPrint('No se supo qué bicis quedaron en el trabajo: $error');
    }
    return reviewing;
  }

  /// El formulario se cerró. Al que ya tiene su bici del trabajo no se le quita.
  void release() {
    for (final phone in _byBike.values) {
      if (phone.current?.jobBikeId == null) phone.close(saved: _saved);
      phone.dispose();
    }
    _byBike.clear();
  }
}
