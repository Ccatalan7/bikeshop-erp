import 'package:flutter/foundation.dart';

import '../../../shared/utils/shop_time.dart';
import '../../purchases/models/stock_need_copy.dart';
import 'job_parts.dart';

// Cómo se lee en qué va un repuesto: la línea de la tarjeta de estado, y el
// recorrido con sus fechas. Etiquetas y estados, nunca frases.

enum JobPartsTone { plain, urgent, good }

/// `Volante · llega el vie 27`.
@immutable
class JobPartsLine {
  const JobPartsLine(this.subject, this.state, this.tone);

  final String subject;
  final String state;
  final JobPartsTone tone;

  /// En la columna caben unas 27 letras, y lo que importa va al final: si no
  /// alcanza, la pieza va sin su apellido. `Pastillas · llega el lun 30`.
  String get text {
    final fits = subject.length + state.length <= 24;
    return '${fits ? subject : _plain(subject)} · $state';
  }

  static String _plain(String subject) {
    final words = subject.split(' ');
    return switch (words.first) {
      // «Pata» sola es tres cosas, y «2» no es ninguna.
      'Pata' || 'Tubo' => subject,
      'Juego' => '${words.last[0].toUpperCase()}${words.last.substring(1)}',
      final first when first.contains(RegExp('[0-9]')) => subject,
      final first => first,
    };
  }
}

/// Lo que dice la tarjeta de estado de un trabajo. [inQueue]: todavía no se
/// empieza, así que importa saber que lo suyo ya llegó.
JobPartsLine? jobPartsLine(
  JobParts? job, {
  required DateTime now,
  bool inQueue = true,
}) {
  if (job == null) return null;
  final waiting = job.waiting.toList();
  if (waiting.isEmpty) {
    if (job.unknown) {
      return const JobPartsLine(
          'Repuesto', 'sin anotar cuál', JobPartsTone.urgent);
    }
    if (job.parts.isEmpty || !inQueue) return null;
    return job.parts.length == 1
        ? JobPartsLine(
            job.parts.single.label,
            'ya llegó',
            JobPartsTone.good,
          )
        : JobPartsLine(
            '${job.parts.length} repuestos',
            'ya llegaron',
            JobPartsTone.good,
          );
  }
  final many = waiting.length > 1;
  final subject = many ? '${waiting.length} repuestos' : waiting.first.label;
  final unasked =
      waiting.where((part) => part.step == JobPartStep.missing).toList();
  final missing = unasked.where((part) => part.heard == null).toList();
  if (missing.isEmpty && unasked.isNotEmpty) {
    // El taller ya le dijo al cliente que los pidió.
    return JobPartsLine(
      subject,
      unasked.length < waiting.length
          ? '${unasked.length} por confirmar'
          : 'por confirmar',
      JobPartsTone.urgent,
    );
  }
  if (missing.isNotEmpty) {
    if (missing.length < waiting.length) {
      return JobPartsLine(
          subject, '${missing.length} por pedir', JobPartsTone.urgent);
    }
    final days = jobPartDays(
      missing.map((part) => part.since).reduce((a, b) => a.isBefore(b) ? a : b),
      now: now,
    );
    return JobPartsLine(
      subject,
      switch (days) {
        <= 0 => 'por pedir',
        1 => '1 día sin pedir',
        _ => '$days días sin pedir',
      },
      JobPartsTone.urgent,
    );
  }
  // Manda el último en llegar: sin él no se termina.
  final late = waiting.map((part) => part.order?.lateDays ?? 0).fold(0, _max);
  if (late > 0) {
    return JobPartsLine(
      subject,
      late == 1 ? 'atrasado 1 día' : 'atrasado $late días',
      JobPartsTone.urgent,
    );
  }
  final coming =
      waiting.where((part) => part.step != JobPartStep.arrived).toList();
  if (coming.isEmpty) {
    return JobPartsLine(subject, 'llegó la caja', JobPartsTone.good);
  }
  DateTime? on;
  for (final part in coming) {
    final day = part.order?.on;
    if (day == null) {
      on = null;
      break;
    }
    if (on == null || day.isAfter(on)) on = day;
  }
  return JobPartsLine(
    subject,
    on == null
        ? many
            ? 'ya pedidos'
            : 'ya pedido'
        : '${many ? 'llegan' : 'llega'} ${jobPartDay(on, now: now)}',
    JobPartsTone.plain,
  );
}

int _max(int a, int b) => a > b ? a : b;

// ── Los días ───────────────────────────────────────────────────────────────

/// Cuántos días del calendario del taller pasaron desde [from].
int jobPartDays(DateTime from, {required DateTime now}) =>
    _dayOf(shopTime(now)).difference(_dayOf(_local(from))).inDays;

/// `hoy`, `mañana`, `el vie 27`, `el 27 nov`.
String jobPartDay(DateTime day, {required DateTime now}) {
  final days = -jobPartDays(day, now: now);
  return switch (days) {
    0 => 'hoy',
    1 => 'mañana',
    _ => 'el ${jobPartShortDay(day, now: now)}',
  };
}

/// `vie 27` si está a una semana; si no, `27 nov`.
String jobPartShortDay(DateTime day, {required DateTime now}) {
  final local = _local(day);
  return jobPartDays(day, now: now).abs() < 7
      ? '${_weekdays[local.weekday - 1]} ${local.day}'
      : '${local.day} ${_months[local.month - 1]}';
}

/// `viernes 27` si está a una semana; si no, `viernes 27 de noviembre`. Así se le
/// dice a un cliente o a un proveedor.
String jobPartLongDay(DateTime day, {required DateTime now}) {
  final local = _local(day);
  final name = '${_weekdaysLong[local.weekday - 1]} ${local.day}';
  return jobPartDays(day, now: now).abs() < 7
      ? name
      : '$name de ${_monthsLong[local.month - 1]}';
}

/// Una fecha sola ya es del taller; un instante viene en UTC.
DateTime _local(DateTime at) => at.isUtc ? shopTime(at) : at;

DateTime _dayOf(DateTime at) => DateTime.utc(at.year, at.month, at.day);

// ── El recorrido ───────────────────────────────────────────────────────────

enum JobPartMomentState { done, now, late, next }

/// Un punto del recorrido de un repuesto.
@immutable
class JobPartMoment {
  const JobPartMoment(this.label, this.state, {this.at, this.detail});

  final String label;
  final JobPartMomentState state;
  final DateTime? at;
  final String? detail;
}

/// De que faltó a que se pone, con lo que ya pasó y lo que viene. Uno que nadie
/// ha pedido todavía no tiene recorrido.
List<JobPartMoment> jobPartMoments(JobPart part, {String? who}) {
  const done = JobPartMomentState.done;
  final order = part.order;
  final here = part.step == JobPartStep.here;
  return [
    JobPartMoment(
      part.productId == null ? 'Anotado' : 'No hay en el taller',
      done,
      at: part.since,
    ),
    if (order != null)
      JobPartMoment(
        order.supplier == null ? 'Pedido' : 'Pedido a ${order.supplier}',
        done,
        at: order.askedAt,
        detail: jobPartUnits(part, who: who),
      ),
    if (order?.shippedAt case final at?)
      JobPartMoment(
        order?.carrier == null
            ? 'Despachado'
            : 'Despachado por ${order!.carrier}',
        done,
        at: at,
        detail: order?.freight,
      ),
    if (here)
      JobPartMoment('En el taller', done, at: part.hereAt)
    else if (order?.arrivedAt case final at?)
      JobPartMoment(
        'Llegó la caja',
        JobPartMomentState.now,
        at: at,
        detail: 'Sin ingresar',
      )
    else if ((order?.lateDays ?? 0) > 0)
      JobPartMoment(
        'Debía llegar',
        JobPartMomentState.late,
        at: order?.on,
        detail: order!.lateDays == 1
            ? 'Atrasado 1 día'
            : 'Atrasado ${order.lateDays} días',
      )
    else
      JobPartMoment('Llega al taller', JobPartMomentState.now, at: order?.on),
    JobPartMoment(
      'Puesto en la bici',
      here ? JobPartMomentState.now : JobPartMomentState.next,
    ),
  ];
}

/// `3 unidades, una es de Marcela`: cuando el pedido trae más que la suya.
String? jobPartUnits(JobPart part, {String? who}) {
  final order = part.order;
  if (order == null || order.units <= part.quantity) return null;
  final others = order.sharedWith.where((name) => name != who).toList();
  final mine = part.quantity == 1
      ? 'una es ${who == null ? 'de este trabajo' : 'de $who'}'
      : '${stockNumber(part.quantity)} son ${who == null ? 'de este trabajo' : 'de $who'}';
  return [
    '${order.units} unidades',
    if (others.isEmpty)
      mine
    else
      'para ${_list([if (who != null) who, ...others])}',
  ].join(', ');
}

String _list(List<String> names) => names.length < 2
    ? names.join()
    : '${names.sublist(0, names.length - 1).join(', ')} y ${names.last}';

/// `Viene de Distribuidora Norte · llega el vie 8`: lo que el taller dijo del
/// pedido, además de que ya lo hizo. Nulo si no dijo más.
String? jobPartHeardTitle(JobPartHeard heard, {required DateTime now}) {
  final said = [
    if (heard.supplier case final supplier?) 'viene de $supplier',
    if (heard.on case final on?)
      '${jobPartDays(on, now: now) > 0 ? 'debía llegar' : 'llega'} '
          '${jobPartDay(on, now: now)}',
  ].join(' · ');
  return said.isEmpty ? null : '${said[0].toUpperCase()}${said.substring(1)}';
}

/// `Elena · ayer 18:30`: quién lo escribió y cuándo.
String jobPartHeardMoment(JobPartHeard heard, {required DateTime now}) => [
      heard.by ?? 'Taller',
      if (heard.at case final at?) _moment(at, now),
    ].join(' · ');

/// `hoy 18:30`, `ayer 18:30`, `el lun 28 18:30`.
String _moment(DateTime at, DateTime now) {
  final local = _local(at);
  final day = switch (jobPartDays(at, now: now)) {
    0 => 'hoy',
    1 => 'ayer',
    _ => 'el ${jobPartShortDay(at, now: now)}',
  };
  return '$day ${local.hour.toString().padLeft(2, '0')}:'
      '${local.minute.toString().padLeft(2, '0')}';
}

/// `Llega en 1 a 5 días`.
String? jobPartBuyDays(JobPartBuy buy) => switch ((buy.fastest, buy.slowest)) {
      (final int fast?, final int slow?) when fast < slow =>
        'Llega en $fast a $slow días',
      (_, 1) => 'Llega en 1 día',
      (_, final int slow?) => 'Llega en $slow días',
      _ => null,
    };

// ── Lo que se escribe ──────────────────────────────────────────────────────

/// Lo que se le dice al cliente cuando lo suyo ya viene, o cuando se atrasó. Lo
/// manda una persona. Nulo si todavía no hay una fecha que prometer.
({String text, String day, DateTime on})? jobPartsCustomerMessage(
  JobParts job, {
  required DateTime now,
}) {
  final on = job.promise;
  if (on == null || jobPartDays(on, now: now) > 0) return null;
  final names = {
    for (final part in job.waiting) part.spoken ?? 'un repuesto',
  }.toList();
  final many = job.waiting.length > 1 ||
      names.single.startsWith('las ') ||
      names.single.startsWith('los ');
  final hello = job.who == null ? 'Hola' : 'Hola ${job.who}';
  final bike = job.bike == null ? 'su bicicleta' : 'su ${job.bike}';
  final day = jobPartLongDay(on, now: now);
  final told = job.told;
  final text = told != null && on.isAfter(told.on)
      ? '$hello, ${_list(names)} de $bike ${many ? 'se atrasaron' : 'se atrasó'}. '
          'Ahora ${many ? 'llegan' : 'llega'} a más tardar el $day. '
          'Disculpe la espera.'
      : '$hello, a $bike ${many ? 'le faltan' : 'le falta'} ${_list(names)}. '
          'Ya hicimos el pedido y ${many ? 'llegan' : 'llega'} a más tardar el '
          '$day. Apenas la bicicleta esté lista le avisamos por aquí.';
  return (text: text, day: day, on: on);
}

/// Lo que se le pregunta al proveedor por un pedido que no llega.
String jobPartsSupplierMessage(
  JobPartOrder order,
  Iterable<JobPart> parts, {
  required DateTime now,
  String? greeting,
}) {
  final hello = greeting == null ? 'Hola' : 'Hola $greeting';
  final what = order.ref == null
      ? 'con lo que le pedimos el ${jobPartLongDay(order.askedAt, now: now)}'
      : 'con el pedido ${order.ref}';
  final late = order.lateDays > 0 && order.on != null
      ? ' Lo esperábamos el ${jobPartLongDay(order.on!, now: now)}.'
      : '';
  final lines = [
    for (final part in parts)
      '• ${stockNumber(part.quantity)} × ${part.name}'
          '${part.sku == null ? '' : ' (${part.sku})'}',
  ].join('\n');
  return '$hello, ¿me ayuda $what?$late\n\n$lines\n\n'
      '¿Sabe cuándo llega? Gracias.';
}

const _weekdays = ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'];

const _weekdaysLong = [
  'lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo', //
];

const _months = [
  'ene', 'feb', 'mar', 'abr', 'may', 'jun', //
  'jul', 'ago', 'sep', 'oct', 'nov', 'dic',
];

const _monthsLong = [
  'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', //
  'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre',
];
