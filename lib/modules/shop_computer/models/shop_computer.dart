import 'package:flutter/foundation.dart';

import '../../hr/models/staff_clock.dart';

/// Cómo quedó una cuenta en el computador del taller.
enum ShopEntry {
  /// La confirmó en su teléfono.
  phone,

  /// Puso su clave.
  password,

  /// Ya había entrado hoy: un toque. No confirma quién es.
  touch,

  /// Se abrió como quedó, sin que nadie se confirmara.
  kept;

  static ShopEntry? parse(Object? value) =>
      values.where((entry) => entry.name == value).firstOrNull;
}

DateTime? _time(Object? value) =>
    value is String ? DateTime.tryParse(value) : null;

/// Alguien del taller, como lo muestra la pantalla de entrada. Nombre, foto y horas:
/// ni sueldo ni correo.
@immutable
class ShopPerson {
  const ShopPerson({
    required this.employeeId,
    required this.firstName,
    required this.name,
    this.jobTitle,
    this.photo,
    this.userId,
    this.hasPhone = false,
    this.since,
    this.left,
    this.comesAt,
    this.remote = false,
    this.forgot,
  });

  factory ShopPerson.fromJson(Map<String, dynamic> json) {
    final name = json['name'] as String? ?? '';
    final comes = json['comes'];
    return ShopPerson(
      employeeId: json['employee_id'] as String,
      firstName: json['first_name'] as String? ?? name,
      name: name,
      jobTitle: json['job_title'] as String?,
      photo: json['photo'] as String?,
      userId: json['user_id'] as String?,
      hasPhone: json['key'] == true,
      since: _time(json['since']),
      left: _time(json['left']),
      comesAt: comes is Map ? _time(comes['from']) : null,
      remote: json['remote'] == true,
      forgot: ForgottenExit.parse(json['forgot']),
    );
  }

  final String employeeId, firstName, name;
  final String? jobTitle, photo;

  /// Su cuenta. Nula: marca en el reloj y no puede entrar.
  final String? userId;

  /// Ya entró alguna vez con su teléfono.
  final bool hasPhone;

  /// Desde cuándo está adentro, y a qué hora se fue hoy.
  final DateTime? since, left;

  /// Cuándo suele llegar la próxima vez que viene.
  final DateTime? comesAt;

  /// No trabaja en el local.
  final bool remote;

  /// La salida que no marcó otro día. Se pone al marcar la entrada.
  final ForgottenExit? forgot;

  bool get isHere => since != null;
  bool get canEnter => userId != null;
}

/// La cuenta con que está el computador.
@immutable
class ShopAtDesk {
  const ShopAtDesk({
    required this.userId,
    required this.name,
    this.employeeId,
    this.since,
    this.how,
    this.confirmedAt,
    this.away = false,
    this.left,
  });

  factory ShopAtDesk.fromJson(Map<String, dynamic> json) => ShopAtDesk(
        userId: json['user_id'] as String,
        name: json['name'] as String? ?? '',
        employeeId: json['employee_id'] as String?,
        since: _time(json['since']),
        how: ShopEntry.parse(json['how']),
        confirmedAt: _time(json['confirmed_at']),
        away: json['away'] == true,
        left: _time(json['left']),
      );

  final String userId, name;
  final String? employeeId;
  final DateTime? since;
  final ShopEntry? how;

  /// La última vez que se confirmó mientras la usaba. Nulo tras un toque.
  final DateTime? confirmedAt;

  /// Es de alguien que no está, y hay otra persona.
  final bool away;

  /// Marcó su salida a esta hora y sigue en la pantalla.
  final DateTime? left;
}

/// Quien ya entró hoy en este computador y vuelve con un toque.
@immutable
class ShopEntered {
  const ShopEntered({required this.userId, required this.name, this.since});

  factory ShopEntered.fromJson(Map<String, dynamic> json) => ShopEntered(
        userId: json['user_id'] as String,
        name: json['name'] as String? ?? '',
        since: _time(json['since']),
      );

  final String userId, name;
  final DateTime? since;
}

/// Lo que la base sabe de este computador (`shop_computer_v1`).
@immutable
class ShopComputer {
  const ShopComputer({
    this.on = false,
    this.isShop = false,
    this.known = false,
    this.isNew = false,
    this.id,
    this.name = '',
    this.shopName,
    this.opens,
    this.closes,
    this.keeps = false,
    this.desk,
    this.mine = false,
    this.closed = false,
    this.closedAt,
    this.closedBy,
    this.entered = const [],
    this.crew = const [],
  });

  /// Sin interruptor: nada cambia.
  static const off = ShopComputer();

  factory ShopComputer.fromJson(Map<String, dynamic> json) {
    final desk = json['person'];
    final closed = json['closed'];
    return ShopComputer(
      on: json['mode'] == 'on',
      isShop: json['shop'] == true,
      known: json['known'] == true,
      isNew: json['new'] == true,
      id: json['id'] as String?,
      name: json['name'] as String? ?? '',
      shopName: json['shop_name'] as String?,
      opens: _time(json['opens']),
      closes: _time(json['closes']),
      keeps: json['keeps'] == true,
      desk: desk is Map
          ? ShopAtDesk.fromJson(Map<String, dynamic>.from(desk))
          : null,
      mine: json['mine'] == true,
      closed: closed is Map,
      closedAt: closed is Map ? _time(closed['at']) : null,
      closedBy: closed is Map ? closed['by'] as String? : null,
      entered: [
        for (final person in json['people'] as List? ?? const [])
          ShopEntered.fromJson(Map<String, dynamic>.from(person as Map)),
      ],
      crew: [
        for (final person in json['crew'] as List? ?? const [])
          ShopPerson.fromJson(Map<String, dynamic>.from(person as Map)),
      ],
    );
  }

  final bool on;

  /// Está anotado como del taller.
  final bool isShop;

  /// Y es éste de verdad: dijo su secreto.
  final bool known;

  /// Anotado, sin secreto todavía.
  final bool isNew;
  final String? id;
  final String name;
  final String? shopName;

  /// El horario de hoy. Nulos si hoy no se abre.
  final DateTime? opens, closes;

  /// Esta sesión puede abrirlo como quedó, sin que nadie se confirme.
  final bool keeps;
  final ShopAtDesk? desk;

  /// La sesión abierta en la app es la de quien está en la pantalla.
  final bool mine;

  /// Con la pantalla de entrada puesta.
  final bool closed;
  final DateTime? closedAt;
  final String? closedBy;
  final List<ShopEntered> entered;
  final List<ShopPerson> crew;

  bool get works => on && known;

  ShopPerson? personOf(String? userId) => userId == null
      ? null
      : crew.where((person) => person.userId == userId).firstOrNull;

  ShopPerson? employee(String? employeeId) => employeeId == null
      ? null
      : crew.where((person) => person.employeeId == employeeId).firstOrNull;

  bool hasEntered(String? userId) =>
      entered.any((person) => person.userId == userId);

  /// Quién más puede tomar la cuenta ahora: adentro y con cuenta. Primero quien ya
  /// entró hoy, que vuelve con un toque.
  List<ShopPerson> whoCanTakeOver({String? besides}) {
    final here = [
      for (final person in crew)
        if (person.isHere && person.canEnter && person.userId != besides)
          person,
    ];
    int first(ShopPerson person) => hasEntered(person.userId) ? 0 : 1;
    return here..sort((a, b) => first(a).compareTo(first(b)));
  }
}

/// En qué va una entrada pedida al teléfono de alguien.
@immutable
class ShopAskState {
  const ShopAskState({required this.state, this.why, this.rang});

  factory ShopAskState.fromJson(Map<String, dynamic> json) => ShopAskState(
        state: json['state'] as String? ?? 'expired',
        why: json['why'] as String?,
        rang: json['rang'] as int?,
      );

  /// `asked`, `approved`, `used`, `refused` o `expired`.
  final String state;

  /// `person` («No fui yo»), `number` o `proof`.
  final String? why;

  /// Cuántos teléfonos sonaron. Nulo mientras no se sabe.
  final int? rang;
}

/// Lo que espera en el teléfono de quien mira (`shop_sign_in_v1`). No dice cuál es el
/// número: hay que mirarlo en el computador.
@immutable
class PhoneSignIn {
  const PhoneSignIn({
    required this.id,
    required this.confirms,
    required this.askedAt,
    required this.choices,
    required this.state,
    required this.computer,
    required this.name,
    required this.challenge,
    this.keys = const [],
  });

  factory PhoneSignIn.fromJson(Map<String, dynamic> json) => PhoneSignIn(
        id: json['id'] as String,
        confirms: json['kind'] == 'confirm',
        askedAt: DateTime.parse(json['asked_at'] as String),
        choices: [for (final n in json['choices'] as List) (n as num).toInt()],
        state: json['state'] as String,
        computer: json['computer'] as String? ?? 'Computador del taller',
        name: json['name'] as String? ?? '',
        challenge: json['challenge'] as String,
        keys: [
          for (final key in json['keys'] as List? ?? const [])
            (
              kind: (key as Map)['kind'] as String,
              id: key['id'] as String,
            ),
        ],
      );

  final String id;

  /// Ya está adentro y va a ver algo delicado.
  final bool confirms;
  final DateTime askedAt;
  final List<int> choices;

  /// Como en [ShopAskState.state].
  final String state;
  final String computer, name, challenge;

  /// Los teléfonos con que esta persona ya entra.
  final List<({String kind, String id})> keys;

  bool get waits => state == 'asked';
}

/// Un computador del taller, en Configuración.
@immutable
class ShopDesk {
  const ShopDesk({
    required this.id,
    required this.key,
    required this.name,
    this.since,
    this.person,
  });

  factory ShopDesk.fromJson(Map<String, dynamic> json) => ShopDesk(
        id: json['id'] as String,
        key: json['key'] as String,
        name: json['name'] as String? ?? '',
        since: _time(json['since']),
        person: json['person'] as String?,
      );

  final String id, key, name;
  final DateTime? since;

  /// Quién lo está usando. Nulo: está con la pantalla de entrada.
  final String? person;
}

/// Un teléfono con que alguien entra.
@immutable
class ShopPhone {
  const ShopPhone({
    required this.id,
    required this.person,
    required this.mine,
    required this.addedAt,
    this.name,
    this.usedAt,
  });

  factory ShopPhone.fromJson(Map<String, dynamic> json) => ShopPhone(
        id: json['id'] as String,
        person: json['person'] as String? ?? '',
        mine: json['mine'] == true,
        name: json['phone'] as String?,
        addedAt: DateTime.parse(json['added_at'] as String),
        usedAt: _time(json['used_at']),
      );

  final String id, person;
  final String? name;
  final bool mine;
  final DateTime addedAt;
  final DateTime? usedAt;
}

/// Los computadores del taller y los teléfonos con que se entra (`shop_computers_v1`).
/// Cada uno ve los suyos; quien maneja al equipo, todos.
@immutable
class ShopDevices {
  const ShopDevices({
    this.on = false,
    this.started = false,
    this.manages = false,
    this.desks = const [],
    this.phones = const [],
  });

  factory ShopDevices.fromJson(Map<String, dynamic> json) => ShopDevices(
        on: json['mode'] == 'on',
        started: json['started'] == true,
        manages: json['manages'] == true,
        desks: [
          for (final desk in json['computers'] as List? ?? const [])
            ShopDesk.fromJson(Map<String, dynamic>.from(desk as Map)),
        ],
        phones: [
          for (final phone in json['phones'] as List? ?? const [])
            ShopPhone.fromJson(Map<String, dynamic>.from(phone as Map)),
        ],
      );

  /// Se puede mirar. [started] es que está encendido en el taller: la app de prueba lo
  /// mira antes.
  final bool on, started, manages;
  final List<ShopDesk> desks;
  final List<ShopPhone> phones;

  List<ShopPhone> get mine => [
        for (final phone in phones)
          if (phone.mine) phone,
      ];
}
