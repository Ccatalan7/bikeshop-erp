import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/config/brake_canonical_data.dart';
import 'package:vinabike_erp/modules/bikeshop/config/drivetrain_canonical_data.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';

void main() {
  test('los tres resultados positivos sobreviven al guardado por bici', () {
    const sheet = MechanicJobDiagnosisSheet(
      frontBrake: BrakeDiagnosisSheet(symptomKeys: ['none']),
      drivetrain: DrivetrainDiagnosisSheet(
        chainWearBand: 'below_50',
        shiftsSmoothly: true,
      ),
    );
    final row = MechanicJobBike(
      tenantId: 't',
      jobId: 'j',
      bikeId: 'b',
      diagnosisSheet: sheet,
    ).toJson(forUpdate: true);
    final data = row['diagnosis_sheet_data'] as Map<String, dynamic>;
    expect(data['front_brake']['symptom_keys'], ['none']);
    expect(data['rear_brake']['symptom_keys'], isEmpty);
    expect(data['drivetrain']['chain_wear_band'], 'below_50');
    expect(data['drivetrain']['chain_wear_percent'], isNull);
    expect(data['drivetrain']['shifting_condition'], 'ok');
    expect(data['drivetrain']['rear_derailleur_condition'], isNull);
    expect(data['drivetrain']['cable_condition'], isNull);
    final read = MechanicJobBike.fromJson(row).diagnosisSheet;
    expect(read.frontBrake.noSymptoms, isTrue);
    expect(read.frontBrake.hasMeaningfulData, isTrue);
    expect(read.rearBrake.hasMeaningfulData, isFalse);
    expect(read.drivetrain.copyWith(notes: 'medida').chainWearBelow50, isTrue);
    expect(read.drivetrain.shiftsSmoothly, isTrue);
    expect(read.toJson(), data);
  });

  test('un intervalo y una medición se sustituyen sin inventar cifras', () {
    final old = DrivetrainDiagnosisSheet.fromJson(const {
      'chain_wear_percent': 0.75,
      'cable_condition': 'ok',
    });
    expect(old.chainWearPercent, 75);
    expect(old.toJson().containsKey('chain_wear_band'), isFalse);
    expect(old.toJson().containsKey('shifting_condition'), isFalse);
    final band = old.copyWith(chainWearBand: 'below_50');
    expect(band.chainWearPercent, isNull);
    expect(band.copyWith(chainWearPercent: 50).chainWearBelow50, isFalse);
    final cleared = band.copyWith(clearChainWear: true);
    expect((cleared.chainWearPercent, cleared.chainWearBand), (null, null));
    expect(
        const DrivetrainDiagnosisSheet(chainWearBand: 'below_50')
            .hasMeaningfulData,
        isTrue);
  });

  // «Configurar» pregunta por un rango y la hoja guardaba 60 % u 85 %: al 2026-12-22,
  // 22 de los 48 desgastes guardados eran cifras que nadie midió.
  test('una respuesta por rango guarda ese rango y no una cifra', () {
    String? band(String? answer, {String? now, bool reviewed = false}) =>
        chainWearBandFromAnswer(answer, now: now, reviewed: reviewed);
    expect(band('ok'), 'below_50');
    expect(band('worn'), '50_to_75');
    expect(band('replace'), 'over_75');
    expect(band(null), isNull);
    expect(band('worn', now: 'worn'), isNull,
        reason: 'la medición que ya dice eso se queda');
    expect(band('replace', now: 'worn'), 'over_75');
    expect(band('ok', reviewed: true), isNull,
        reason: 'no acredita el rango de la revisión rápida');

    final worn = DrivetrainDiagnosisSheet.fromJson(
        const {'chain_wear_band': '50_to_75', 'chain_wear_percent': null});
    expect((worn.chainWear, worn.chainWearPercent), ('worn', null));
    expect(worn.toJson()['chain_wear_band'], '50_to_75');
    expect(worn.toJson()['chain_wear_percent'], isNull);
    expect(worn.hasMeaningfulData, isTrue);
    for (final (percent, wear) in [
      (80.0, 'replace'),
      (60.0, 'worn'),
      (30.0, 'ok')
    ]) {
      expect(
          DrivetrainDiagnosisSheet(chainWearPercent: percent).chainWear, wear);
    }
    expect(
        DrivetrainDiagnosisSheet.fromJson(const {'chain_wear_band': 'raro'})
            .chainWear,
        isNull);
  });

  test('Pasan bien se quita al marcar una falla y al deshacer', () {
    const ok = DrivetrainDiagnosisSheet(shiftsSmoothly: true);
    expect(ok.hasMeaningfulData, isTrue);
    expect(ok.copyWith(shiftsSmoothly: false).hasMeaningfulData, isFalse);
    final fault = ok.copyWith(rearDerailleurCondition: 'attention');
    expect(fault.shiftsSmoothly, isFalse);
    expect(
        DrivetrainDiagnosisSheet.fromJson({
          ...ok.toJson(),
          'rear_derailleur_condition': 'attention',
        }).shiftsSmoothly,
        isFalse);
    expect(
        fault.copyWith(shiftsSmoothly: true).rearDerailleurCondition, isNull);
    for (final condition in ['frayed', 'high_friction']) {
      final cable = ok.copyWith(cableCondition: condition);
      expect(cable.shiftsSmoothly, isFalse);
      expect(cable.copyWith(shiftsSmoothly: true).cableCondition, isNull);
    }
  });

  test('Sin síntomas es exclusivo y no es un síntoma del servicio', () {
    expect(brakeDiagnosisSymptoms(['none']), ['none']);
    expect(brakeDiagnosisSymptoms(['none', 'roza', 'suena']),
        ['noise', 'rubbing']);
    expect(brakeDiagnosisSymptoms([]), isEmpty);
    expect(canonicalizeBrakeWizardAnswerValue('symptom', ['none']), isNull);
    expect(kBrakeSymptomLabels.containsKey('none'), isFalse);
  });

  test(
      'job bike update payload does not clear structured diagnosis on narrative-only update',
      () {
    final jobBike = MechanicJobBike(
      id: 'job-bike-1',
      tenantId: 'tenant-1',
      jobId: 'job-1',
      bikeId: 'bike-1',
      diagnosis: 'Ficha narrativa actualizada',
    );

    final payload = jobBike.toJson(forUpdate: true);

    expect(payload['diagnosis'], 'Ficha narrativa actualizada');
    expect(payload.containsKey('diagnosis_sheet_key'), isFalse);
    expect(payload.containsKey('diagnosis_sheet_data'), isFalse);
    expect(payload.containsKey('diagnosis_sheet_updated_at'), isFalse);
  });

  test('job bike update payload includes meaningful structured diagnosis', () {
    final jobBike = MechanicJobBike(
      id: 'job-bike-1',
      tenantId: 'tenant-1',
      jobId: 'job-1',
      bikeId: 'bike-1',
      diagnosis: 'Ficha narrativa actualizada',
      diagnosisSheet: const MechanicJobDiagnosisSheet(
        drivetrain: DrivetrainDiagnosisSheet(
          overallStatus: BikeSystemOverallStatus.attention,
          cableCondition: 'frayed',
        ),
      ),
    );

    final payload = jobBike.toJson(forUpdate: true);

    expect(payload['diagnosis'], 'Ficha narrativa actualizada');
    expect(payload['diagnosis_sheet_key'], 'basic_workshop_v1');
    expect(payload['diagnosis_sheet_data']['drivetrain']['overall_status'],
        'attention');
    expect(payload['diagnosis_sheet_data']['drivetrain']['cable_condition'],
        'frayed');
    expect(payload['diagnosis_sheet_updated_at'], isNotNull);
  });

  test('diagnosis sheet round-trips structured wheel sections', () {
    const sheet = MechanicJobDiagnosisSheet(
      frontWheel: WheelDiagnosisSheet(
        overallStatus: BikeSystemOverallStatus.attention,
        rimCondition: 'bent',
        spokeCondition: 'loose',
      ),
      rearWheel: WheelDiagnosisSheet(
        overallStatus: BikeSystemOverallStatus.critical,
        tireCondition: 'replace',
        tubelessStatus: 'leaking',
        tubeCondition: 'flat',
        notes: 'Pierde aire durante la prueba.',
      ),
      bottomBracket: BottomBracketDiagnosisSheet(
        overallStatus: BikeSystemOverallStatus.attention,
        bearingCondition: 'rough',
        noiseStatus: 'creaking',
        notes: 'Ruido al pedalear en carga.',
      ),
      suspension: SuspensionDiagnosisSheet(
        overallStatus: BikeSystemOverallStatus.attention,
        forkCondition: 'seal_leak',
        forkNoiseStatus: 'creaking',
        rearShockCondition: 'service',
        notes: 'Se ve aceite en el sello.',
      ),
      cockpit: CockpitDiagnosisSheet(
        overallStatus: BikeSystemOverallStatus.attention,
        headsetBearingCondition: 'play',
        headsetNoiseStatus: 'clicking',
        notes: 'Golpe al frenar o en baches.',
      ),
    );

    final json = sheet.toJson();

    expect(json['front_wheel']['overall_status'], 'attention');
    expect(json['front_wheel']['rim_condition'], 'bent');
    expect(json['front_wheel']['spoke_condition'], 'loose');
    expect(json['rear_wheel']['overall_status'], 'critical');
    expect(json['rear_wheel']['tire_condition'], 'replace');
    expect(json['rear_wheel']['tubeless_status'], 'leaking');
    expect(json['rear_wheel']['tube_condition'], 'flat');
    // Vacío, pero presente: así la base sabe que esta app la conoce.
    expect(json['front_wheel'], containsPair('tube_condition', null));
    expect(json['bottom_bracket']['overall_status'], 'attention');
    expect(json['bottom_bracket']['bearing_condition'], 'rough');
    expect(json['bottom_bracket']['noise_status'], 'creaking');
    expect(json['suspension']['overall_status'], 'attention');
    expect(json['suspension']['fork_condition'], 'seal_leak');
    expect(json['suspension']['fork_noise_status'], 'creaking');
    expect(json['suspension']['rear_shock_condition'], 'service');
    expect(json['cockpit']['overall_status'], 'attention');
    expect(json['cockpit']['headset_bearing_condition'], 'play');
    expect(json['cockpit']['headset_noise_status'], 'clicking');

    final restored = MechanicJobDiagnosisSheet.fromJson(
      Map<String, dynamic>.from(json),
    );

    expect(restored.hasMeaningfulData, isTrue);
    expect(restored.frontWheel.hasMeaningfulData, isTrue);
    expect(
      restored.frontWheel.overallStatus,
      BikeSystemOverallStatus.attention,
    );
    expect(restored.frontWheel.rimCondition, 'bent');
    expect(restored.frontWheel.spokeCondition, 'loose');
    expect(restored.rearWheel.hasMeaningfulData, isTrue);
    expect(
      restored.rearWheel.overallStatus,
      BikeSystemOverallStatus.critical,
    );
    expect(restored.rearWheel.tireCondition, 'replace');
    expect(restored.rearWheel.tubelessStatus, 'leaking');
    expect(restored.rearWheel.tubeCondition, 'flat');
    expect(restored.rearWheel.copyWith(clearTubeCondition: true).tubeCondition,
        isNull);
    expect(const WheelDiagnosisSheet(tubeCondition: 'flat').hasMeaningfulData,
        isTrue);
    expect(restored.rearWheel.notes, 'Pierde aire durante la prueba.');
    expect(restored.bottomBracket.hasMeaningfulData, isTrue);
    expect(
      restored.bottomBracket.overallStatus,
      BikeSystemOverallStatus.attention,
    );
    expect(restored.bottomBracket.bearingCondition, 'rough');
    expect(restored.bottomBracket.noiseStatus, 'creaking');
    expect(restored.bottomBracket.notes, 'Ruido al pedalear en carga.');
    expect(restored.suspension.hasMeaningfulData, isTrue);
    expect(
        restored.suspension.overallStatus, BikeSystemOverallStatus.attention);
    expect(restored.suspension.forkCondition, 'seal_leak');
    expect(restored.suspension.forkNoiseStatus, 'creaking');
    expect(restored.suspension.rearShockCondition, 'service');
    expect(restored.suspension.notes, 'Se ve aceite en el sello.');
    expect(restored.cockpit.hasMeaningfulData, isTrue);
    expect(restored.cockpit.overallStatus, BikeSystemOverallStatus.attention);
    expect(restored.cockpit.headsetBearingCondition, 'play');
    expect(restored.cockpit.headsetNoiseStatus, 'clicking');
    expect(restored.cockpit.notes, 'Golpe al frenar o en baches.');
  });
}
