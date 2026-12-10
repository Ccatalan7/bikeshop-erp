import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:vinabike_erp/modules/bikeshop/models/workshop_operation_metrics.dart';

import '../support/workshop_operation_metrics_fixtures.dart';

/// Las métricas del taller (20261210081853): la app lee lo que da la base y
/// sólo lo escribe; ninguna hora se calcula aquí.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('es_CL');
  });

  group('cómo se escriben las cifras', () {
    test('horas de taller: un decimal bajo 100, enteras desde ahí', () {
      expect(formatOpenHours(0.9), '0,9 h');
      expect(formatOpenHours(12.73), '12,7 h');
      expect(formatOpenHours(64.6), '64,6 h');
      expect(formatOpenHours(207.04), '207 h');
      expect(formatOpenHours(1550.5), '1.551 h');
      expect(formatOpenHours(-3), '0,0 h');
      expect(formatOpenHours(null), '—');
    });

    test('días calendario, con el singular', () {
      expect(formatDays(4.06), '4,1 días');
      expect(formatDays(1.0), '1,0 día');
      expect(formatDays(0.6), '0,6 días');
    });

    test('las fechas van en la hora del taller', () {
      // 17:27 UTC del viernes 4 de diciembre son las 14:27 en Chile.
      expect(formatShopMoment(DateTime.utc(2026, 12, 4, 17, 27)),
          'vie 4-dic 14:27');
      expect(formatShopAsOf(DateTime.utc(2026, 12, 10, 7, 34)),
          'jue 10-dic, 04:34');
      expect(formatShopDay(DateTime(2026, 10, 12)), '12 oct');
      expect(formatShopDayShort(DateTime(2026, 11, 5)), '5-nov');
    });

    test('la semana del taller junta los días con el mismo horario', () {
      expect(
        formatWeekHours(const [
          WorkshopWeekHours(dow: 6, opens: '10:30:00', closes: '15:30:00'),
          WorkshopWeekHours(dow: 1, opens: '10:30:00', closes: '19:00:00'),
          WorkshopWeekHours(dow: 2, opens: '10:30:00', closes: '19:00:00'),
          WorkshopWeekHours(dow: 3, opens: '10:30:00', closes: '19:00:00'),
          WorkshopWeekHours(dow: 4, opens: '10:30:00', closes: '19:00:00'),
          WorkshopWeekHours(dow: 5, opens: '10:30:00', closes: '19:00:00'),
        ]),
        'lun–vie 10:30–19:00 · sáb 10:30–15:30',
      );
    });

    test('un porcentaje sin base no se inventa', () {
      expect(formatPercent(15, 18), '83 %');
      expect(formatPercent(3, 0), '—');
    });
  });

  group('lo que da la base', () {
    test('los agregados de la sección', () {
      final metrics = WorkshopOperationMetrics.fromJson(metricsJson());

      expect(metrics.registrySince, DateTime(2026, 8, 5));
      expect(metrics.quotesSince, DateTime(2026, 11, 5));
      expect(metrics.dayHours, 8.5);
      expect(metrics.segment('respuesta').n, 20);
      expect(metrics.segment('respuesta').median, 12.73);
      expect(metrics.segment('decision').p75, 18.14);
      expect(metrics.segment('no-existe').n, 0);
      expect(metrics.deliveryWeeks, hasLength(19));
      expect(metrics.deliveryWeeks.first.partial, isTrue);
      expect(metrics.deliveryWeeks.last.partial, isTrue);
      expect(metrics.deliveryAverage, 11.82);
      expect(metrics.completeDeliveryWeeks, 17);
      expect(metrics.stayBins.first.key, 'lt1');
      expect(metrics.quotesDecided, 19);
      expect(metrics.quoteWeeks.first.week, DateTime(2026, 11, 2));
      expect(metrics.coverage.startsInvented, 104);
      expect(metrics.coverage.laborHours, 0);
    });

    test('el detalle de un trabajo, con sus tramos y sus hitos', () {
      final detail = JobStageDetail.fromJson(stageDetailJson());

      expect(detail.current?.kind, WorkshopTramoKind.queue);
      expect(detail.events.map((event) => event.kind), [
        'recibida',
        'comenzar',
        'presupuesto_enviado',
        'aprobado',
      ]);
      expect(detail.events[1].beforeDecision, isTrue);
      expect(
          detail.segments.first.closedDays.single.day, DateTime(2026, 12, 8));
      expect(detail.splitsOwners, isTrue);
      expect(detail.workshopHours, 22.78);
    });

    test('el tramo corre sólo mientras el taller está abierto', () {
      final tramo = JobTramo.fromJson(const {
        'job_id': 'job-1',
        'kind': 'cola',
        'owner': 'taller',
        'since': '2026-12-09T19:16:42Z',
        'open_hours': 2.0,
        'source': 'medido',
        'as_of': '2026-12-10T14:00:00Z',
        'open_until': '2026-12-10T22:00:00Z',
      });

      expect(tramo.hoursAt(DateTime.utc(2026, 12, 10, 14)), 2.0);
      expect(tramo.hoursAt(DateTime.utc(2026, 12, 10, 15, 30)), 3.5);
      // Cerrado el turno, no suma más hasta que la base lo vuelva a leer.
      expect(tramo.hoursAt(DateTime.utc(2026, 12, 11, 2)), 10.0);

      final closed = JobTramo.fromJson(const {
        'job_id': 'job-1',
        'kind': 'pausa',
        'owner': 'taller',
        'since': '2026-11-28T16:33:00Z',
        'open_hours': 66.4,
        'source': 'medido',
        'as_of': '2026-12-10T07:34:39Z',
        'open_until': null,
      });
      expect(closed.hoursAt(DateTime.utc(2026, 12, 10, 9)), 66.4);
    });

    test('un tramo inferido lo dice', () {
      final tramo = JobTramo.fromJson(const {
        'job_id': 'job-2',
        'kind': 'en_curso',
        'owner': 'taller',
        'since': '2026-12-09T13:30:00Z',
        'open_hours': 8.5,
        'source': 'inferido',
        'as_of': '2026-12-10T07:34:39Z',
      });
      expect(tramo.isInferred, isTrue);
      expect(tramo.kind.label, 'En curso');
    });
  });
}
