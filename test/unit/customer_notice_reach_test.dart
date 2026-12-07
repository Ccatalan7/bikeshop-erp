import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/customer_notice_reach.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_stage.dart';

void main() {
  group('workshopNoticePhone, igual que normalize_whatsapp_phone', () {
    test('deja los dígitos y completa el código de Chile', () {
      expect(workshopNoticePhone('+56 9 1111 2222'), '56911112222');
      expect(workshopNoticePhone('9 1111 2222'), '56911112222');
      expect(workshopNoticePhone('1111 2222'), '56911112222');
      expect(workshopNoticePhone('2 2345 6789'), '223456789');
    });

    test('sin dígitos no hay número', () {
      expect(workshopNoticePhone(null), isNull);
      expect(workshopNoticePhone(''), isNull);
      expect(workshopNoticePhone(' - '), isNull);
    });
  });

  group('reachesByWorkshopWhatsapp', () {
    test('un celular chileno recibe el aviso', () {
      expect(reachesByWorkshopWhatsapp('+56 9 1111 2222'), isTrue);
      expect(reachesByWorkshopWhatsapp('911112222'), isTrue);
    });

    test('vacío, fijo, incompleto o extranjero no lo recibe', () {
      expect(reachesByWorkshopWhatsapp(null), isFalse);
      expect(reachesByWorkshopWhatsapp(''), isFalse);
      expect(reachesByWorkshopWhatsapp('+56 2 2345 6789'), isFalse);
      expect(reachesByWorkshopWhatsapp('1111 222'), isFalse);
      expect(reachesByWorkshopWhatsapp('+54 9 11 2345 6789'), isFalse);
    });
  });

  group('jobRowShowsMissingMobile', () {
    bool shows({
      JobStage? stage = JobStage.reception,
      bool hasCustomer = true,
      String? phone,
      bool sale = false,
      bool standaloneQuote = false,
    }) =>
        jobRowShowsMissingMobile(
          stage: stage,
          hasCustomer: hasCustomer,
          customerPhone: phone,
          isSaleWorkflow: sale,
          isStandaloneQuotation: standaloneQuote,
        );

    test('en Recepción, sin celular', () {
      expect(shows(phone: null), isTrue);
      expect(shows(phone: '22 345 6789'), isTrue);
    });

    test('con celular no dice nada', () {
      expect(shows(phone: '+56 9 1111 2222'), isFalse);
    });

    test('sólo en Recepción', () {
      expect(shows(stage: JobStage.workshop, phone: null), isFalse);
      expect(shows(stage: null, phone: null), isFalse);
    });

    test('ni sin cliente, ni en una venta, ni en una cotización suelta', () {
      expect(shows(hasCustomer: false), isFalse);
      expect(shows(sale: true), isFalse);
      expect(shows(standaloneQuote: true), isFalse);
    });
  });
}
