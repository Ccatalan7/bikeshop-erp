import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_intake.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_intake_service.dart';

JobSubject _subject(String id, String name,
        {String category = 'Ruedas', int sortOrder = 0}) =>
    JobSubject(
      id: id,
      tenantId: 't',
      name: name,
      category: category,
      sortOrder: sortOrder,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

void main() {
  test('Recibir y revisión rápida se encienden por separado', () {
    expect(JobIntakeService.settingsFromRows([]).quickReview, isFalse);
    for (final value in [null, 'off', 'shadow', ' ON ', 'on']) {
      final settings = JobIntakeService.settingsFromRows([
        {'key': 'job_intake_mode', 'value': 'on'},
        {'key': 'quick_review', 'value': value},
      ]);
      expect(settings.intake, JobIntakeMode.on);
      expect(settings.quickReview, value == 'on');
    }
    final onlyReview = JobIntakeService.settingsFromRows([
      {'key': 'quick_review', 'value': 'on'},
    ]);
    expect(onlyReview.intake, JobIntakeMode.off);
    expect(onlyReview.quickReview, isTrue);
    expect(onlyReview.askedPrice, isFalse);
    final withPrice = JobIntakeService.settingsFromRows([
      {'key': 'intake_asked_price', 'value': 'on'},
    ]);
    expect(withPrice.askedPrice, isTrue);
    expect(withPrice.quickReview, isFalse);
  });

  group('JobIntakeMode', () {
    test('sólo «on» abre Recibir; sin fila o con otro valor, el formulario',
        () {
      expect(JobIntakeMode.fromCode('on'), JobIntakeMode.on);
      expect(JobIntakeMode.fromCode(' ON '), JobIntakeMode.on);
      expect(JobIntakeMode.fromCode('off'), JobIntakeMode.off);
      expect(JobIntakeMode.fromCode('shadow'), JobIntakeMode.off);
      expect(JobIntakeMode.fromCode(null), JobIntakeMode.off);
      expect(JobIntakeMode.settingKey, 'job_intake_mode');
    });
  });

  group('JobIntakeLeaves', () {
    test('lo que deja decide el tipo con que se guarda', () {
      expect(JobIntakeLeaves.bike.jobType, JobType.service);
      expect(JobIntakeLeaves.component.jobType, JobType.itemService);
      expect(JobIntakeLeaves.quoteOnly.jobType, JobType.quotation);
      expect(JobIntakeLeaves.warranty.jobType, JobType.warranty);
    });

    test('un alta que llega con tipo abre en lo que corresponde', () {
      for (final leaves in JobIntakeLeaves.values) {
        expect(JobIntakeLeaves.fromJobType(leaves.jobType), leaves);
      }
      // Una venta ya no nace en el taller: parte como bicicleta.
      expect(JobIntakeLeaves.fromJobType(JobType.sale), JobIntakeLeaves.bike);
      expect(JobIntakeLeaves.fromJobType(null), JobIntakeLeaves.bike);
    });

    test('el sí del mesón vale para bicicleta y componente', () {
      expect(JobIntakeLeaves.bike.takesCounterApproval, isTrue);
      expect(JobIntakeLeaves.component.takesCounterApproval, isTrue);
      expect(JobIntakeLeaves.quoteOnly.takesCounterApproval, isFalse);
      expect(JobIntakeLeaves.warranty.takesCounterApproval, isFalse);
    });

    test('una cotización se guarda; lo demás se recibe', () {
      expect(JobIntakeLeaves.quoteOnly.submitLabel, 'Guardar cotización');
      expect(JobIntakeLeaves.bike.submitLabel, 'Recibir');
      expect(JobIntakeLeaves.component.submitLabel, 'Recibir');
      expect(JobIntakeLeaves.warranty.submitLabel, 'Recibir');
    });
  });

  group('la entrega', () {
    test('el próximo día del taller salta el domingo', () {
      // 2026-12-14 es lunes.
      expect(jobIntakeNextWorkshopDay(DateTime(2026, 12, 14, 22, 40)),
          DateTime(2026, 12, 15));
      // Viernes → sábado: el sábado se abre.
      expect(jobIntakeNextWorkshopDay(DateTime(2026, 12, 18)),
          DateTime(2026, 12, 19));
      // Sábado → lunes.
      expect(jobIntakeNextWorkshopDay(DateTime(2026, 12, 19, 15)),
          DateTime(2026, 12, 21));
      // Domingo → lunes.
      expect(jobIntakeNextWorkshopDay(DateTime(2026, 12, 20)),
          DateTime(2026, 12, 21));
    });

    test('un feriado y un cierre del taller no se ofrecen', () {
      final christmas = DateTime(2026, 12, 25);
      expect(
          jobIntakeNextWorkshopDay(DateTime(2026, 12, 24, 17),
              closed: {christmas}),
          DateTime(2026, 12, 26));
      // El sábado cerrado y el domingo: pasa al lunes.
      expect(
          jobIntakeNextWorkshopDay(DateTime(2026, 12, 24, 17),
              closed: {christmas, DateTime(2026, 12, 26)}),
          DateTime(2026, 12, 28));
      expect(
          jobIntakeNextWorkshopDay(DateTime(2026, 12, 31),
              closed: {DateTime(2027)}),
          DateTime(2027, 1, 2));
    });

    test('el día se dice como en el mesón', () {
      expect(jobIntakeDayLabel(DateTime(2026, 12, 15)), 'Martes 15');
      expect(jobIntakeDayLabel(DateTime(2026, 12, 19)), 'Sábado 19');
      expect(jobIntakeHeaderDate(DateTime(2026, 12, 14)), 'lunes 14/12');
      expect(jobIntakeHeaderDate(DateTime(2027, 1, 4)), 'lunes 04/01');
    });

    test('la fecha elegida es la del chip si cae el mismo día', () {
      final day = DateTime(2026, 12, 15);
      expect(jobIntakeSameDay(DateTime(2026, 12, 15, 18, 30), day), isTrue);
      expect(jobIntakeSameDay(DateTime(2026, 12, 16), day), isFalse);
      expect(jobIntakeSameDay(null, day), isFalse);
    });
  });

  group('los componentes que más se reciben', () {
    final subjects = [
      _subject('front', 'Rueda delantera', sortOrder: 10),
      _subject('rear', 'Rueda trasera', sortOrder: 20),
      _subject('tube', 'Cámara de neumático', sortOrder: 60),
      _subject('fork', 'Horquilla delantera',
          category: 'Suspensión', sortOrder: 10),
      _subject('pads', 'Pastillas de freno', category: 'Frenos', sortOrder: 30),
    ];

    test('van por uso, hasta tres, y uno sin uso no ocupa lugar', () {
      final top = jobIntakeTopSubjects(subjects, {
        'rear': 12,
        'front': 5,
        'tube': 2,
        'pads': 1,
      });
      expect(top.map((subject) => subject.id), ['rear', 'front', 'tube']);

      final few = jobIntakeTopSubjects(subjects, {'pads': 1});
      expect(few.map((subject) => subject.id), ['pads']);
      expect(jobIntakeTopSubjects(subjects, const {}), isEmpty);
    });

    test('a igual uso, el orden del catálogo', () {
      final top = jobIntakeTopSubjects(subjects, {
        'fork': 3,
        'rear': 3,
        'front': 3,
      });
      expect(top.map((subject) => subject.id), ['front', 'rear', 'fork']);
    });

    test('el uso se cuenta desde las filas de los trabajos', () {
      final usage = jobIntakeSubjectUsage([
        {'subject_id': 'rear'},
        {'subject_id': 'rear'},
        {'subject_id': 'front'},
        {'subject_id': null},
        {'subject_id': ''},
        'no es una fila',
      ]);
      expect(usage, {'rear': 2, 'front': 1});
    });
  });

  test('sin celular es lo mismo que dice la base: un teléfono sin dígitos', () {
    expect(jobIntakeHasReachablePhone('+56 9 1020 2020'), isTrue);
    expect(jobIntakeHasReachablePhone('56910092009'), isTrue);
    expect(jobIntakeHasReachablePhone(null), isFalse);
    expect(jobIntakeHasReachablePhone(''), isFalse);
    expect(jobIntakeHasReachablePhone('  '), isFalse);
    expect(jobIntakeHasReachablePhone('sin teléfono'), isFalse);
  });
}
