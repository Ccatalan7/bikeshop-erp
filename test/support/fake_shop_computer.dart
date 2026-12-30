import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart' show Session, User;
import 'package:vinabike_erp/modules/hr/models/staff_clock.dart';
import 'package:vinabike_erp/modules/shop_computer/models/shop_computer.dart';
import 'package:vinabike_erp/modules/shop_computer/services/shop_computer_controller.dart';
import 'package:vinabike_erp/modules/shop_computer/services/shop_computer_gateway.dart';
import 'package:vinabike_erp/modules/shop_computer/services/shop_computer_vault.dart';
import 'package:vinabike_erp/modules/shop_computer/services/shop_sessions.dart';

/// El computador del taller sin servidor: la base, las sesiones y lo que guarda el
/// equipo, en memoria. Las reglas de la base se prueban en pgTAP
/// (`supabase/tests/the_shop_computer_knows_who_uses_it.sql`); aquí se imita lo justo.
class FakeShopBase implements ShopComputerGateway {
  FakeShopBase({required this.now});

  final DateTime Function() now;

  bool on = true, isNew = false;
  String? secretHash;
  String? desk;
  ShopEntry? how;
  DateTime? deskSince, confirmedAt, closedAt;
  String? closedBy;
  bool keeps = false, offline = false;
  final Map<String, DateTime> inside = {};
  List<ShopPerson> crew = const [];

  /// Con qué sesión llama la app.
  String? Function() caller = () => null;

  /// Cómo contesta el teléfono, cuando la pantalla pregunta.
  ShopAskState phone = const ShopAskState(state: 'asked');
  ShopAsk? askAnswer;
  String? claimHash;
  int asks = 0;

  final List<String> calls = [];

  void _call(String what) {
    calls.add(what);
    if (offline) throw TimeoutException('sin red');
  }

  ShopPerson person(String userId) =>
      crew.firstWhere((person) => person.userId == userId);

  DateTime? _leftOf(String? userId) {
    final since = deskSince;
    if (userId == null || since == null) return null;
    final left = person(userId).left;
    return left != null && left.isAfter(since) ? left : null;
  }

  ShopComputer get _now {
    if (!on) return ShopComputer.off;
    final at = desk;
    return ShopComputer(
      on: true,
      isShop: true,
      known: true,
      id: 'equipo',
      name: 'Computador del taller',
      shopName: 'Viñabike',
      opens: DateTime.utc(2026, 12, 29, 13, 30),
      closes: DateTime.utc(2026, 12, 29, 22),
      keeps: keeps,
      desk: at == null
          ? null
          : ShopAtDesk(
              userId: at,
              name: person(at).firstName,
              employeeId: person(at).employeeId,
              since: deskSince,
              how: how,
              confirmedAt: confirmedAt,
              left: _leftOf(at),
              away: !person(at).isHere &&
                  crew.any((other) => other.isHere && other.userId != at),
            ),
      mine: at != null && caller() == at,
      closed: closedAt != null || at == null,
      closedAt: closedAt,
      closedBy: closedBy,
      entered: [
        for (final MapEntry(:key, :value) in inside.entries)
          ShopEntered(userId: key, name: person(key).firstName, since: value),
      ],
      crew: crew,
    );
  }

  @override
  Future<ShopComputer> read(String key, String? secret) async {
    _call('read');
    if (secret == null) {
      return on
          ? ShopComputer(on: true, isShop: isNew, isNew: isNew)
          : ShopComputer.off;
    }
    return _now;
  }

  @override
  Future<ShopComputer> add(String key, String name, String hash) async {
    _call('add');
    secretHash = hash;
    isNew = false;
    return _now;
  }

  @override
  Future<ShopAsk> ask(ShopComputerKey computer,
      {required String userId,
      required String claimHash,
      bool confirm = false}) async {
    _call('ask ${confirm ? 'confirm ' : ''}$userId');
    this.claimHash = claimHash;
    asks++;
    return askAnswer ?? ShopAsked(id: 'pedido-$asks', number: 47);
  }

  @override
  Future<ShopAskState> state(ShopComputerKey computer, String id) async {
    _call('state');
    return phone;
  }

  @override
  Future<String?> claim(ShopComputerKey computer,
      {required String id, required String claim}) async {
    _call('claim $id');
    return phone.state == 'approved' ? 'ingreso-de-$id' : null;
  }

  @override
  Future<String?> email(ShopComputerKey computer, String userId) async {
    _call('email $userId');
    return '$userId@example.invalid';
  }

  @override
  Future<ShopComputer> entered(ShopComputerKey computer, ShopEntry how,
      {String? signInId}) async {
    _call('entered ${how.name} ${caller()}');
    final me = caller();
    if (me == null ||
        how == ShopEntry.touch &&
            (!inside.containsKey(me) || _leftOf(me) != null)) {
      throw const ShopNotConfirmed();
    }
    final before = desk;
    if (before != null && before != me && _leftOf(before) != null) {
      inside.remove(before);
    }
    desk = me;
    this.how = how;
    deskSince = now();
    confirmedAt = const {ShopEntry.phone, ShopEntry.password}.contains(how)
        ? now()
        : null;
    closedAt = null;
    closedBy = null;
    inside.putIfAbsent(me, now);
    return _now;
  }

  @override
  Future<ShopComputer> confirmed(ShopComputerKey computer,
      {required String id, required String claim}) async {
    _call('confirmed $id');
    confirmedAt = now();
    return _now;
  }

  @override
  Future<({ClockMark mark, ShopComputer computer})> mark(
      ShopComputerKey computer, String employeeId,
      {required bool leaving, DateTime? leftAt}) async {
    _call([
      'mark ${leaving ? 'out' : 'in'} $employeeId',
      if (leftAt != null) leftAt.toIso8601String(),
    ].join(' '));
    final before =
        crew.firstWhere((person) => person.employeeId == employeeId).forgot;
    crew = [
      for (final person in crew)
        if (person.employeeId == employeeId)
          _with(person,
              since: leaving ? null : now(), left: leaving ? now() : null)
        else
          person,
    ];
    final gone = crew.firstWhere((person) => person.employeeId == employeeId);
    if (leaving && gone.userId != desk) inside.remove(gone.userId);
    return (
      mark: ClockMark(
        employeeId: employeeId,
        leaving: leaving,
        at: now(),
        left: leaving || before == null
            ? null
            : (since: before.since, at: leftAt),
      ),
      computer: _now,
    );
  }

  static ShopPerson _with(ShopPerson person,
          {DateTime? since, DateTime? left}) =>
      ShopPerson(
        employeeId: person.employeeId,
        firstName: person.firstName,
        name: person.name,
        jobTitle: person.jobTitle,
        userId: person.userId,
        hasPhone: person.hasPhone,
        comesAt: person.comesAt,
        remote: person.remote,
        since: since,
        left: left,
      );

  @override
  Future<ShopComputer> close(ShopComputerKey computer) async {
    _call('close');
    closedAt = now();
    closedBy = desk == null ? null : person(desk!).firstName;
    confirmedAt = null;
    return _now;
  }

  @override
  Future<ShopComputer> out(ShopComputerKey computer, String userId) async {
    _call('out $userId');
    inside.remove(userId);
    if (desk == userId) {
      desk = null;
      closedAt = now();
    }
    return _now;
  }
}

/// La sesión abierta y las que se consiguen aparte.
class FakeShopSessions implements ShopSessions {
  FakeShopSessions(this.vault, {String? open})
      : current = open == null ? null : session(open);

  final ShopVault vault;

  @override
  Session? current;

  /// Quién confirmó en su teléfono.
  String phoneOf = 'nadie';

  /// Los que ya no sirven.
  final Set<String> dead = {};
  String password = 'la clave';
  Object? failsWith;
  void Function()? onPut;
  final List<String> steps = [];

  static Session session(String userId) => Session(
        accessToken: 'acceso-$userId',
        refreshToken: 'llave-$userId',
        tokenType: 'bearer',
        user: User(
          id: userId,
          appMetadata: const {},
          userMetadata: const {},
          aud: 'authenticated',
          createdAt: '2026-01-01T00:00:00Z',
        ),
      );

  Future<Session> _made(String userId) async {
    await vault.keepSession(userId, 'llave-$userId');
    return session(userId);
  }

  @override
  Future<Session> fromPhone(String tokenHash) {
    steps.add('del teléfono');
    return _made(phoneOf);
  }

  @override
  Future<Session> fromPassword(String email, String typed) {
    steps.add('con clave');
    if (typed != password) throw const ShopWrongPassword();
    return _made(email.split('@').first);
  }

  @override
  Future<Session?> kept(String userId) async {
    if (current?.user.id == userId) return current;
    steps.add('guardada $userId');
    if (await vault.session(userId) == null || dead.contains(userId)) {
      await vault.forgetSession(userId);
      return null;
    }
    return _made(userId);
  }

  @override
  Future<void> put(Session next, {required bool keep}) async {
    if (failsWith case final error?) throw error;
    final before = current?.user.id;
    if (before != null && before != next.user.id) {
      steps.add('$before ${keep ? 'queda' : 'se olvida'}');
      keep
          ? await vault.keepSession(before, 'llave-$before')
          : await vault.forgetSession(before);
    }
    steps.add('abre ${next.user.id}');
    current = next;
    onPut?.call();
  }
}

class FakeShopVault implements ShopVault {
  FakeShopVault({this.secret_, this.closed = false});

  String? secret_;
  bool closed;

  /// El equipo no deja leer lo que guardó.
  Object? broken;
  final Map<String, String> sessions = {};

  @override
  Future<String?> secret() async {
    if (broken case final error?) throw error;
    return secret_;
  }

  @override
  Future<void> keepSecret(String? secret) async => secret_ = secret;
  @override
  Future<String?> session(String userId) async => sessions[userId];
  @override
  Future<void> keepSession(String userId, String refreshToken) async =>
      sessions[userId] = refreshToken;
  @override
  Future<void> forgetSession(String userId) async => sessions.remove(userId);
  @override
  Future<void> forgetOthers(Set<String> userIds) async =>
      sessions.removeWhere((userId, _) => !userIds.contains(userId));
  @override
  Future<bool> wasClosed() async => closed;
  @override
  Future<void> keepClosed(bool value) async => closed = value;
}

/// Lo que la app hace al cambiar, anotado en orden.
class FakeShopHandover implements ShopHandover {
  FakeShopHandover(this.log);

  final List<String> log;
  Object? refuses;
  List<String> losing = const [];

  @override
  List<String> wouldLose() => losing;

  @override
  Future<void> leave(String userId) async {
    log.add('deja $userId');
    if (refuses case final error?) throw error;
  }

  @override
  Future<void> left(String userId) async => log.add('recoge $userId');
  @override
  Future<void> settle(String userId) async => log.add('espera $userId');
  @override
  void arrive(ShopPerson person, ShopEntry how) =>
      log.add('llega ${person.userId} ${how.name}');
  @override
  void stay() => log.add('sigue');
}
