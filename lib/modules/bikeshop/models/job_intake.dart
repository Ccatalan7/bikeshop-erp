// «Recibir» (flujo del trabajo, bloque 3): cómo parte un trabajo en el
// mesón. Se pregunta lo que pasa ahí —quién es, qué deja y qué pide— y el
// documento no se elige: todo trabajo nace con su presupuesto. Esta es la
// lógica de la pantalla, sin widgets; la pantalla es el modo de alta de
// `mechanic_job_form_page.dart`, que sigue siendo el dueño del guardado.

import 'bikeshop_models.dart';

/// El interruptor del taller (`company_settings.job_intake_mode`): con `on`
/// un trabajo nuevo se abre con «Recibir»; apagado o sin fila, con el
/// formulario de antes. Se apaga sin publicar la app.
enum JobIntakeMode {
  off('off'),
  on('on');

  const JobIntakeMode(this.code);

  final String code;

  static const settingKey = 'job_intake_mode';

  static JobIntakeMode fromCode(Object? code) {
    final value = code?.toString().trim().toLowerCase();
    return value == JobIntakeMode.on.code
        ? JobIntakeMode.on
        : JobIntakeMode.off;
  }
}

/// Lo que el cliente deja en el mesón.
enum JobIntakeLeaves {
  bike('Bicicleta'),
  component('Componente'),
  quoteOnly('Sólo cotiza'),
  warranty('Garantía');

  const JobIntakeLeaves(this.label);

  final String label;

  /// El tipo con que lo guarda el formulario de siempre.
  JobType get jobType => switch (this) {
        JobIntakeLeaves.bike => JobType.service,
        JobIntakeLeaves.component => JobType.itemService,
        JobIntakeLeaves.quoteOnly => JobType.quotation,
        JobIntakeLeaves.warranty => JobType.warranty,
      };

  /// Un alta que llega con un tipo (desde la ficha de una bici, la bitácora
  /// del cliente o un enlace viejo) abre en lo que corresponde. Una venta ya
  /// no nace aquí: va al punto de venta.
  static JobIntakeLeaves fromJobType(JobType? type) => switch (type) {
        JobType.itemService => JobIntakeLeaves.component,
        JobType.quotation => JobIntakeLeaves.quoteOnly,
        JobType.warranty => JobIntakeLeaves.warranty,
        _ => JobIntakeLeaves.bike,
      };

  /// El sí del mesón vale cuando el cliente deja algo para trabajar. Una
  /// garantía se decide aparte y una cotización sin objeto no se aprueba en
  /// el mesón: cuando trae la bici, se recibe.
  bool get takesCounterApproval =>
      this == JobIntakeLeaves.bike || this == JobIntakeLeaves.component;

  String get submitLabel =>
      this == JobIntakeLeaves.quoteOnly ? 'Guardar cotización' : 'Recibir';
}

/// Cómo queda el presupuesto al recibir.
enum JobIntakeApproval {
  toSend('Por enviar'),
  atCounter('Aprobó en el mesón');

  const JobIntakeApproval(this.label);

  final String label;
}

/// El taller abre de lunes a sábado: el próximo día de trabajo después de
/// [today] (el sábado lleva al lunes). [closed] son los feriados y los cierres
/// de su calendario: el 24 de diciembre se ofrecía entregar el 25.
DateTime jobIntakeNextWorkshopDay(DateTime today,
    {Set<DateTime> closed = const {}}) {
  var day = DateTime(today.year, today.month, today.day + 1);
  while (day.weekday == DateTime.sunday || closed.contains(day)) {
    day = DateTime(day.year, day.month, day.day + 1);
  }
  return day;
}

const _weekdayNames = [
  'Lunes',
  'Martes',
  'Miércoles',
  'Jueves',
  'Viernes',
  'Sábado',
  'Domingo',
];

/// «Martes 15»: el día de la semana y el número, como se dice en el mesón.
String jobIntakeDayLabel(DateTime day) =>
    '${_weekdayNames[day.weekday - 1]} ${day.day}';

/// «lunes 14/12»: la fecha del alta en el encabezado.
String jobIntakeHeaderDate(DateTime day) {
  final name = _weekdayNames[day.weekday - 1].toLowerCase();
  final dd = day.day.toString().padLeft(2, '0');
  final mm = day.month.toString().padLeft(2, '0');
  return '$name $dd/$mm';
}

/// Si [deadline] cae en el mismo día que [day].
bool jobIntakeSameDay(DateTime? deadline, DateTime day) {
  if (deadline == null) return false;
  final local = deadline.toLocal();
  return local.year == day.year &&
      local.month == day.month &&
      local.day == day.day;
}

/// Los componentes que más recibe el taller, hasta [limit]: los de más uso
/// primero y, a igual uso, el orden del catálogo. Uno que nunca se recibió
/// no ocupa un lugar; se busca con «Otro».
List<JobSubject> jobIntakeTopSubjects(
  List<JobSubject> subjects,
  Map<String, int> usage, {
  int limit = 3,
}) {
  final used = [
    for (final subject in subjects)
      if (subject.id != null && (usage[subject.id] ?? 0) > 0) subject,
  ];
  used.sort((a, b) {
    final byUse = (usage[b.id] ?? 0).compareTo(usage[a.id] ?? 0);
    if (byUse != 0) return byUse;
    final byCategory = a.category.compareTo(b.category);
    if (byCategory != 0) return byCategory;
    return a.sortOrder.compareTo(b.sortOrder);
  });
  return used.take(limit).toList();
}

/// Cuántas veces se recibió cada componente, desde las filas
/// `{subject_id: …}` de los trabajos.
Map<String, int> jobIntakeSubjectUsage(Iterable<Object?> rows) {
  final usage = <String, int>{};
  for (final row in rows) {
    if (row is! Map) continue;
    final id = row['subject_id']?.toString();
    if (id == null || id.isEmpty) continue;
    usage[id] = (usage[id] ?? 0) + 1;
  }
  return usage;
}

/// Si el aviso de WhatsApp tiene a quién escribirle: la misma regla de la
/// base (`normalize_whatsapp_phone`), que sólo descarta un teléfono sin
/// dígitos. Sin celular, el aviso «Trabajo recibido» sale como `no_mobile`.
bool jobIntakeHasReachablePhone(String? phone) =>
    (phone ?? '').replaceAll(RegExp(r'\D'), '').isNotEmpty;
