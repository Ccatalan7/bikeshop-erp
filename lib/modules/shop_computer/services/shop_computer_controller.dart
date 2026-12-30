import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' show ClientException;
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthRetryableFetchException, Session;

import '../../../shared/services/app_activity.dart';
import '../../../shared/services/device_identity.dart';
import '../../hr/models/staff_clock.dart';
import '../models/shop_computer.dart';
import 'shop_computer_gateway.dart';
import 'shop_computer_vault.dart';
import 'shop_sessions.dart';

/// Lo que hace el resto de la app cuando cambia la persona.
abstract class ShopHandover {
  /// Lo que quien está dejaría sin guardar y no le vuelve solo, con su nombre.
  List<String> wouldLose();

  /// [userId] deja la pantalla: espera a que termine lo que se está guardando y anota
  /// sus pestañas.
  Future<void> leave(String userId);

  /// Su pantalla ya se soltó y la sesión todavía es suya: recoge lo que cada parte
  /// guardó al cerrarse.
  Future<void> left(String userId);

  /// La sesión ya es de [userId]: espera a que la app sepa qué puede hacer.
  Future<void> settle(String userId);

  /// Ya está en su pantalla.
  void arrive(ShopPerson person, ShopEntry how);

  /// No se cambió: sigue lo de antes.
  void stay();
}

/// Qué pasa con el computador cuando alguien marca su salida.
sealed class ShopAfterLeaving {
  const ShopAfterLeaving();
}

/// Sigue otra persona, con su cuenta.
class ShopNextPerson extends ShopAfterLeaving {
  const ShopNextPerson(this.person);
  final ShopPerson person;
}

/// Queda alguien que marca en el reloj y no tiene cuenta: no hay a quién cambiar.
class ShopNextWithoutAccount extends ShopAfterLeaving {
  const ShopNextWithoutAccount(this.people);
  final List<ShopPerson> people;
}

/// No queda nadie en el taller.
class ShopNobodyLeft extends ShopAfterLeaving {
  const ShopNobodyLeft();
}

/// Por qué no se pudo entrar.
enum ShopEnterFailure {
  /// «No fui yo», en su teléfono.
  refused,

  /// Tocó otro número.
  number,

  /// El teléfono no pudo confirmar a la persona.
  proof,
  expired,
  tooMany,
  noAccount,
  password,
  offline,
  failed,
}

enum ShopEnterStage {
  /// Quien está tiene algo sin guardar que no le vuelve solo: se ve antes de cambiar.
  leaving,
  asking,

  /// Con el número a la vista, hasta que lo toque en su teléfono.
  waiting,

  /// Escribe su clave.
  password,
  entering,
  failed,
}

/// Alguien entrando, mientras pasa.
@immutable
class ShopEntering {
  const ShopEntering({
    required this.person,
    required this.stage,
    this.confirms = false,
    this.id,
    this.number,
    this.rang,
    this.offline = false,
    this.again = false,
    this.failure,
    this.losing = const [],
    this.withPassword = false,
    this.clocked,
  });

  final ShopPerson person;
  final ShopEnterStage stage;

  /// Ya está en la pantalla y va a ver algo delicado.
  final bool confirms;
  final String? id;

  /// El que hay que tocar en el teléfono.
  final int? number;

  /// Cuántos teléfonos sonaron. Nulo mientras no se sabe.
  final int? rang;
  final bool offline;

  /// Tocó otro número y se le pidió de nuevo: éste es uno nuevo.
  final bool again;
  final ShopEnterFailure? failure;

  /// Lo que se perdería, y si después iba a escribir su clave.
  final List<String> losing;
  final bool withPassword;

  /// Acaba de marcar su entrada en el reloj, a esta hora.
  final DateTime? clocked;

  ShopEntering copyWith({
    ShopEnterStage? stage,
    String? id,
    int? number,
    int? rang,
    bool? offline,
  }) =>
      ShopEntering(
        person: person,
        confirms: confirms,
        stage: stage ?? this.stage,
        id: id ?? this.id,
        number: number ?? this.number,
        rang: rang ?? this.rang,
        offline: offline ?? this.offline,
        again: again,
        clocked: clocked,
      );
}

/// El computador del taller: quién lo está usando, quién entra y cuándo se tapa.
///
/// Vive arriba de toda la app (`ShopComputerGate`) y sólo hace algo en un Mac marcado
/// como del taller, con `shift_session_mode` prendido. Quién puede entrar lo decide la
/// base; aquí se cuida que la app muestre lo de una persona a la vez.
///
/// Contrato: docs/architecture/quien-usa-el-computador.md.
class ShopComputerController extends ChangeNotifier {
  ShopComputerController({
    required ShopComputerGateway gateway,
    required ShopVault vault,
    required ShopSessions sessions,
    required Future<String> Function() deviceKey,
    required Duration Function() idleFor,
    DateTime Function() now = DateTime.now,
    this.askEvery = const Duration(milliseconds: 1200),
    this.lookEvery = const Duration(seconds: 30),
  })  : _gateway = gateway,
        _vault = vault,
        _sessions = sessions,
        _deviceKey = deviceKey,
        _idleFor = idleFor,
        _now = now;

  /// El de este equipo. Nulo fuera de un Mac: el computador del taller es uno, y ahí se
  /// instala el ERP.
  static ShopComputerController? ofThisDevice() {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.macOS) return null;
    const vault = PreferencesShopVault();
    return ShopComputerController(
      gateway: const SupabaseShopComputerGateway(),
      vault: vault,
      sessions: SupabaseShopSessions(vault: vault),
      deviceKey: DeviceIdentity.key,
      idleFor: () => AppActivity.instance.idleFor,
    );
  }

  final ShopComputerGateway _gateway;
  final ShopVault _vault;
  final ShopSessions _sessions;
  final Future<String> Function() _deviceKey;
  final Duration Function() _idleFor;
  final DateTime Function() _now;
  final Duration askEvery, lookEvery;

  /// Lo conecta la app cuando ya existe.
  ShopHandover? handover;

  /// Espera a que la pantalla de quien se va se haya soltado de verdad. La pone quien la
  /// dibuja: contar milisegundos no alcanza con la ventana tapada o el Mac ocupado.
  Future<void> Function()? released;

  /// Marcó su salida: a los dos minutos queda la pantalla de entrada, si nadie la usa.
  static const closesAfter = Duration(minutes: 2);
  static const quietBefore = Duration(minutes: 1);

  /// Con «Dejarlo abierto» se cierra igual, después de un rato largo sin nadie.
  static const quietLong = Duration(minutes: 15);

  /// Con otra persona adentro, lo delicado se vuelve a cerrar si nadie toca el
  /// computador por este rato.
  static const sensitiveRests = Duration(minutes: 5);

  ShopComputer _computer = ShopComputer.off;
  String? _key, _secret;
  bool _covers = false, _switching = false, _leftOpen = false;
  int _turn = 0;

  /// La confirmación que ya descansó: la de esa hora no abre más lo delicado.
  DateTime? _rested;
  ShopEntering? _entering;
  Timer? _clock;
  int _ticks = 0;
  bool _started = false, _answered = false;
  bool _looking = false, _disposed = false;

  ShopComputer get computer => _computer;

  /// La hora con que se cuenta todo lo de aquí.
  DateTime get now => _now();

  /// Este Mac es del taller y el cambio de cuenta está prendido.
  bool get works => _computer.works;

  /// La pantalla de entrada está puesta. Lo de abajo sigue como estaba.
  bool get covers => _covers;

  /// La pantalla de una persona se soltó y la de la otra todavía no se arma.
  bool get isSwitching => _switching;

  /// Cuántas veces ha cambiado la persona: cada una tiene su propia pantalla.
  int get turn => _turn;
  ShopEntering? get entering => _entering;

  /// La cuenta de la pantalla es de alguien que no está, y hay otra persona.
  bool get wrongAccount => works && !_covers && (_computer.desk?.away ?? false);

  /// Sueldos, banco, contabilidad y usuarios: los abre quien se confirmó, no un toque.
  /// Apenas marca su salida se cierran, aunque su cuenta siga abierta.
  bool get opensSensitive {
    // Mientras no se sabe si es del taller, y si lo es quién está, tampoco: al partir la
    // app no se alcanza a ver lo que quedó en una pestaña.
    if (!works) return _started && (_secret == null || _answered);
    final desk = _computer.desk;
    final confirmed = desk?.confirmedAt;
    return confirmed != null && confirmed != _rested && desk?.left == null;
  }

  /// Qué pasa con el computador después de que [employeeId] marcó su salida. Nulo: nada,
  /// la cuenta abierta es de otra persona que sigue ahí.
  ShopAfterLeaving? afterLeaving(String employeeId) {
    if (!works || _covers) return null;
    final here = [
      for (final person in _computer.crew)
        if (person.isHere && person.employeeId != employeeId) person,
    ];
    if (here.isEmpty) return const ShopNobodyLeft();
    final desk = _computer.desk;
    if (here.any((person) => person.userId == desk?.userId)) return null;
    final next = _computer.whoCanTakeOver(besides: desk?.userId).firstOrNull;
    return next == null ? ShopNextWithoutAccount(here) : ShopNextPerson(next);
  }

  /// Quien quedó no tiene cuenta: sigue usando el computador como está.
  bool get _servesSomeoneWithoutAccount {
    final desk = _computer.desk?.userId;
    return _computer.crew
            .any((person) => person.isHere && person.userId != desk) &&
        _computer.whoCanTakeOver(besides: desk).isEmpty;
  }

  ShopPerson? get person => _computer.personOf(_computer.desk?.userId);

  /// Quien tiene la cuenta abierta, también si no está en el personal.
  ShopPerson? get atDesk {
    final desk = _computer.desk;
    if (desk == null) return null;
    return person ??
        ShopPerson(
          employeeId: desk.employeeId ?? desk.userId,
          firstName: desk.name,
          name: desk.name,
          userId: desk.userId,
        );
  }

  ShopComputerKey get _me => (key: _key!, secret: _secret!);

  // ------------------------------------------------------------ Partir y mirar

  /// Al abrir la app. Si la última vez quedó cerrado, se tapa antes de preguntar.
  Future<void> start() async {
    try {
      _key = await _deviceKey();
      _secret = await _vault.secret();
      _covers = _secret != null && await _vault.wasClosed();
    } catch (error) {
      // Sin leer lo suyo no se sabe si es del taller: sigue como cualquier otro
      // equipo, y no con Contabilidad y Personas en blanco.
      debugPrint('No se leyó lo de este computador: ${error.runtimeType}');
    }
    if (_disposed) return;
    _started = true;
    _notify();
    await look();
    _clock?.cancel();
    if (!_disposed) _clock = Timer.periodic(lookEvery, (_) => _tick());
  }

  void _tick() {
    _rest();
    _ticks++;
    if (_closesAlone()) {
      unawaited(close());
    } else if (_secret != null || _ticks % 20 == 0) {
      // Un Mac que no es del taller pregunta de vez en cuando, por si lo marcaron.
      unawaited(look());
    }
  }

  /// Quien estaba ya marcó su salida, y nadie toca el computador.
  bool _closesAlone() {
    final left = _computer.desk?.left;
    if (!works || _covers || _switching || left == null) return false;
    // A quien no puede entrar no se le cierra lo que está usando.
    if (_servesSomeoneWithoutAccount) return false;
    // Esperando el teléfono de quien sigue no se cierra.
    if (const {
      ShopEnterStage.asking,
      ShopEnterStage.waiting,
      ShopEnterStage.entering,
    }.contains(_entering?.stage)) {
      return false;
    }
    return _now().difference(left) >= closesAfter &&
        _idleFor() >= (_leftOpen ? quietLong : quietBefore);
  }

  void _rest() {
    if (!opensSensitive || !works || _idleFor() < sensitiveRests) return;
    final desk = _computer.desk;
    final others = _computer.crew
        .any((person) => person.isHere && person.userId != desk?.userId);
    if (!others) return;
    _rested = desk?.confirmedAt;
    _notify();
  }

  /// Vuelve a leer cómo está este computador. Sin internet queda lo que se sabía.
  Future<void> look() async {
    final key = _key;
    if (key == null || _looking || _switching) return;
    _looking = true;
    try {
      final now = await _gateway.read(key, _secret);
      if (_disposed || _switching) return;
      if (now.on && now.isNew && _secret == null) {
        await _introduce(key, now.name);
      } else {
        _take(now);
      }
    } catch (error) {
      debugPrint('No se supo cómo está el computador: ${error.runtimeType}');
    } finally {
      _looking = false;
    }
  }

  /// Este equipo ya estaba anotado como del taller: dice su secreto por primera vez. Sólo
  /// lo puede hacer la cuenta de quien maneja al equipo.
  Future<void> _introduce(String key, String name) async {
    try {
      await mark(name);
    } catch (error) {
      // Con otra cuenta no se puede: sigue como siempre hasta que entre quien puede.
      debugPrint('El computador no quedó marcado: ${error.runtimeType}');
    }
  }

  /// Marca este computador como del taller, con la sesión de quien maneja al equipo.
  Future<void> mark(String name) async {
    final secret = _random();
    final now =
        await _gateway.add(_key ??= await _deviceKey(), name, _hash(secret));
    await _vault.keepSecret(secret);
    _secret = secret;
    if (!_disposed) _take(now);
  }

  void _take(ShopComputer now) {
    _computer = now;
    _answered = true;
    if (!now.works) {
      // Se apagó, o dejó de ser del taller: todo vuelve a como era.
      _covers = false;
      _entering = null;
    } else {
      _covers = now.closed || !now.mine;
      if (now.desk?.left == null) _leftOpen = false;
      unawaited(_vault.forgetOthers({
        for (final person in now.entered) person.userId,
        if (now.desk case final desk?) desk.userId,
      }));
    }
    unawaited(_vault.keepClosed(_covers));
    _notify();
  }

  // ------------------------------------------------------------ Entrar

  /// Tocar el nombre: con un toque si ya entró hoy; si no, con su teléfono. Si quien
  /// está perdería algo, primero se muestra; [anyway] es que ya lo vio.
  Future<void> enter(ShopPerson person,
      {bool anyway = false, DateTime? clocked}) async {
    final userId = person.userId;
    if (!works || userId == null || _busy) return;
    if (!anyway && _losesSomething(person, clocked: clocked)) return;
    if (_computer.hasEntered(userId)) {
      _set(ShopEntering(
          person: person, stage: ShopEnterStage.entering, clocked: clocked));
      try {
        final session = await _sessions.kept(userId);
        if (session != null) {
          await _become(person, session, ShopEntry.touch);
          return;
        }
      } on ShopNotConfirmed {
        // Marcó su salida, o ya es otro día.
      } catch (error) {
        return _fail(person, error);
      }
    }
    await _ask(person, confirms: false, clocked: clocked);
  }

  bool _losesSomething(ShopPerson person,
      {bool withPassword = false, DateTime? clocked}) {
    final before = _sessions.current?.user.id;
    if (before == null || before == person.userId) return false;
    final losing = handover?.wouldLose() ?? const <String>[];
    if (losing.isEmpty) return false;
    _set(ShopEntering(
      person: person,
      stage: ShopEnterStage.leaving,
      losing: losing,
      withPassword: withPassword,
      clocked: clocked,
    ));
    return true;
  }

  /// Vio lo que se pierde y cambia igual.
  void changeAnyway() {
    final entering = _entering;
    if (entering == null || entering.stage != ShopEnterStage.leaving) return;
    if (entering.withPassword) {
      usePassword(entering.person, anyway: true);
    } else {
      unawaited(
          enter(entering.person, anyway: true, clocked: entering.clocked));
    }
  }

  bool get _busy =>
      _switching ||
      _entering?.stage == ShopEnterStage.asking ||
      _entering?.stage == ShopEnterStage.entering;

  /// Le pide a [person] que se confirme en su teléfono. Con [confirms], para lo delicado:
  /// no cambia la cuenta.
  Future<void> ask(ShopPerson person, {bool confirms = false}) =>
      _ask(person, confirms: confirms, clocked: _clockedOf(person));

  /// Cuántas veces se pide solo tras un número equivocado.
  static const _newNumbers = 2;

  Future<void> _ask(ShopPerson person,
      {required bool confirms, int misses = 0, DateTime? clocked}) async {
    final asked = ShopEntering(
      person: person,
      stage: ShopEnterStage.asking,
      confirms: confirms,
      again: misses > 0,
      clocked: clocked,
    );
    _set(asked);
    // Se inventa aquí y se muestra recién al cobrar: quien vea pasar el pedido no puede
    // cobrarlo.
    final claim = _random();
    final ShopAsk answer;
    try {
      answer = await _gateway.ask(_me,
          userId: person.userId!, claimHash: _hash(claim), confirm: confirms);
    } catch (error) {
      if (identical(_entering, asked)) _fail(person, error, confirms: confirms);
      return;
    }
    if (!identical(_entering, asked)) return;
    switch (answer) {
      case ShopAskRefused(:final why):
        _failWith(
          person,
          switch (why) {
            'refused' => ShopEnterFailure.refused,
            'too_many' => ShopEnterFailure.tooMany,
            _ => ShopEnterFailure.noAccount,
          },
          confirms: confirms,
        );
      case ShopAsked(:final id, :final number):
        _set(asked.copyWith(
            stage: ShopEnterStage.waiting, id: id, number: number));
        await _follow(id, claim, misses);
    }
  }

  /// Pregunta en qué va mientras la pantalla espera. Preguntar es lo que lo mantiene vivo.
  Future<void> _follow(String id, String claim, int wrong) async {
    var misses = 0;
    while (true) {
      await Future<void>.delayed(askEvery);
      final asked = _entering;
      if (_disposed || asked?.id != id) return;
      final ShopAskState now;
      try {
        now = await _gateway.state(_me, id);
        misses = 0;
      } on ShopComputerUnknown {
        cancel();
        return look();
      } catch (_) {
        if (++misses == 3 && _entering?.id == id) {
          _set(_entering!.copyWith(offline: true));
        }
        continue;
      }
      final current = _entering;
      if (_disposed || current == null || current.id != id) return;
      final person = current.person, confirms = current.confirms;
      switch (now.state) {
        case 'asked':
          if (now.rang != current.rang || current.offline) {
            _set(current.copyWith(rang: now.rang, offline: false));
          }
        case 'approved':
          _set(current.copyWith(stage: ShopEnterStage.entering));
          return _redeem(person, id, claim, confirms: confirms);
        case 'refused' when now.why == 'number' && wrong < _newNumbers:
          // En su teléfono aparecen los números nuevos sin que nadie apriete nada.
          return _ask(person,
              confirms: confirms, misses: wrong + 1, clocked: current.clocked);
        case 'refused':
          return _failWith(
            person,
            switch (now.why) {
              'person' => ShopEnterFailure.refused,
              'number' => ShopEnterFailure.number,
              _ => ShopEnterFailure.proof,
            },
            confirms: confirms,
          );
        default:
          return _failWith(person, ShopEnterFailure.expired,
              confirms: confirms);
      }
    }
  }

  /// Ya se confirmó: el computador cobra lo que pidió.
  Future<void> _redeem(ShopPerson person, String id, String claim,
      {required bool confirms}) async {
    try {
      if (confirms) {
        final now =
            await _again(() => _gateway.confirmed(_me, id: id, claim: claim));
        _entering = null;
        return _take(now);
      }
      final hash =
          await _again(() => _gateway.claim(_me, id: id, claim: claim));
      if (hash == null) return _failWith(person, ShopEnterFailure.expired);
      await _become(person, await _sessions.fromPhone(hash), ShopEntry.phone,
          signInId: id);
    } catch (error) {
      _fail(person, error, confirms: confirms);
    }
  }

  /// Sin su teléfono: va a escribir su clave.
  void usePassword(ShopPerson person,
      {bool confirms = false, bool anyway = false}) {
    if (_busy) return;
    if (!confirms && !anyway && _losesSomething(person, withPassword: true)) {
      return;
    }
    _set(ShopEntering(
      person: person,
      stage: ShopEnterStage.password,
      confirms: confirms,
      clocked: _clockedOf(person),
    ));
  }

  /// La entrada que [person] acaba de marcar, mientras siga entrando.
  DateTime? _clockedOf(ShopPerson person) =>
      _entering?.person.employeeId == person.employeeId
          ? _entering?.clocked
          : null;

  /// Con su clave. Vale también para lo delicado.
  Future<void> enterWithPassword(ShopPerson person, String password,
      {bool confirms = false}) async {
    if (!works || person.userId == null || _busy) return;
    _set(ShopEntering(
      person: person,
      stage: ShopEnterStage.entering,
      confirms: confirms,
      clocked: _clockedOf(person),
    ));
    try {
      final email = await _gateway.email(_me, person.userId!);
      if (email == null) {
        return _failWith(person, ShopEnterFailure.noAccount,
            confirms: confirms);
      }
      await _become(person, await _sessions.fromPassword(email, password),
          ShopEntry.password,
          confirms: confirms);
    } catch (error) {
      _fail(person, error, confirms: confirms);
    }
  }

  /// Se intentó y no se pudo: se abre con la cuenta que quedó. A su dueña le llega un
  /// aviso, y lo delicado sigue cerrado. Falso si la base no lo aceptó.
  Future<bool> openAsItWas() async {
    if (!works || _busy) return false;
    try {
      final now = await _gateway.entered(_me, ShopEntry.kept);
      _entering = null;
      _take(now);
      return true;
    } catch (error) {
      debugPrint('No se abrió como quedó: ${error.runtimeType}');
      unawaited(look());
      return false;
    }
  }

  /// Deja la app con la sesión de [person].
  Future<void> _become(ShopPerson person, Session session, ShopEntry how,
      {String? signInId, bool confirms = false}) async {
    final before = _sessions.current?.user.id;
    final changes = before != session.user.id;
    // Quien se va del computador y sigue en el taller vuelve con un toque.
    final desk = _computer.desk;
    final stays = before != null &&
        _computer.hasEntered(before) &&
        !(desk?.userId == before && desk?.left != null);
    try {
      if (changes && before != null) {
        await handover?.leave(before);
        // Todavía con su sesión: lo que cada formulario guarda al cerrarse queda a nombre
        // de quien lo escribió.
        _switching = true;
        _turn++;
        _notify();
        await released?.call();
        await handover?.left(before);
      }
      if (!identical(_sessions.current, session)) {
        await _sessions.put(session, keep: stays);
      }
      final now =
          await _again(() => _gateway.entered(_me, how, signInId: signInId));
      if (changes) await handover?.settle(session.user.id);
      if (_disposed) return;
      _switching = false;
      _entering = null;
      _take(now);
      // Quien vuelve a su propia pantalla con un toque la encuentra como la dejó, y quien
      // se confirmó para ver algo delicado sigue en eso.
      if (changes || how != ShopEntry.touch && !confirms) {
        handover?.arrive(now.personOf(session.user.id) ?? person, how);
      }
    } catch (_) {
      handover?.stay();
      // Si la app alcanzó a quedar con una sesión que la base no reconoce aquí, la
      // pantalla de entrada queda puesta.
      if (_sessions.current?.user.id != before) _covers = true;
      _switching = false;
      _notify();
      rethrow;
    }
  }

  /// Deja de esperar.
  void cancel() {
    if (_entering == null || _entering?.stage == ShopEnterStage.entering) {
      return;
    }
    _entering = null;
    _notify();
  }

  // ------------------------------------------------------------ Salir y cerrar

  /// Marca la entrada o la salida de cualquiera, con la cuenta que esté o sin ninguna.
  /// Con [leftAt], la entrada cierra también la jornada de otro día que quedó sin salida.
  Future<ClockMark> clock(String employeeId,
      {required bool leaving, DateTime? leftAt}) async {
    final answer =
        await _gateway.mark(_me, employeeId, leaving: leaving, leftAt: leftAt);
    // Marcar no tapa la pantalla: quien sale todavía tiene que pasar lo suyo.
    _computer = answer.computer;
    _notify();
    return answer.mark;
  }

  /// Queda la pantalla de entrada. Sin internet se tapa igual.
  Future<void> close() async {
    if (!works || _switching) return;
    _entering = null;
    _covers = true;
    unawaited(_vault.keepClosed(true));
    _notify();
    try {
      final now = await _gateway.close(_me);
      if (!_disposed) _take(now);
    } catch (error) {
      debugPrint('Se cerró sin avisarle a la base: ${error.runtimeType}');
    }
  }

  /// «Dejarlo abierto»: quien marcó su salida todavía lo ocupa.
  void leaveOpen() => _leftOpen = true;

  /// Alguien cerró su sesión desde su perfil: en este equipo eso es irse.
  Future<void> signedOut(String userId) async {
    if (!works) return;
    _covers = true;
    _notify();
    try {
      _take(await _gateway.out(_me, userId));
    } catch (error) {
      debugPrint('Se fue sin avisarle a la base: ${error.runtimeType}');
    }
  }

  // ------------------------------------------------------------ Por dentro

  void _fail(ShopPerson person, Object error, {bool confirms = false}) {
    // El motivo no se escribe con el error: podría traer lo que se mandó.
    debugPrint('No se entró: ${error.runtimeType}');
    _failWith(
      person,
      switch (error) {
        ShopWrongPassword() => ShopEnterFailure.password,
        ShopNotConfirmed() => ShopEnterFailure.expired,
        AuthRetryableFetchException() ||
        ClientException() ||
        TimeoutException() =>
          ShopEnterFailure.offline,
        _ => ShopEnterFailure.failed,
      },
      confirms: confirms,
    );
  }

  void _failWith(ShopPerson person, ShopEnterFailure failure,
      {bool confirms = false}) {
    _set(ShopEntering(
      person: person,
      stage: ShopEnterStage.failed,
      confirms: confirms,
      failure: failure,
      clocked: _clockedOf(person),
    ));
  }

  void _set(ShopEntering value) {
    if (_disposed) return;
    _entering = value;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Un corte de un segundo no bota lo que la persona ya confirmó.
  static Future<T> _again<T>(Future<T> Function() call) async {
    for (var turn = 0;; turn++) {
      try {
        return await call();
      } on ShopNotConfirmed {
        rethrow;
      } on ShopComputerUnknown {
        rethrow;
      } catch (_) {
        if (turn == 2) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 600 * (turn + 1)));
      }
    }
  }

  static String _random() {
    final dice = Random.secure();
    return base64Url.encode(
        [for (var i = 0; i < 32; i++) dice.nextInt(256)]).replaceAll('=', '');
  }

  static String _hash(String text) =>
      sha256.convert(utf8.encode(text)).toString();

  @override
  void dispose() {
    _disposed = true;
    _clock?.cancel();
    super.dispose();
  }
}
