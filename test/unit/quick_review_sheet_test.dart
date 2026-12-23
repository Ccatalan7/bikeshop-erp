import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/models/quick_review_sheet.dart';

void main() {
  final empty = QuickReviewSheet({});

  test('XC 270 a medio revisar conserva dos de seis partes pendientes', () {
    final sheet = empty
        .toggle('drive', 'dirty')
        .toggle('brake', 'clear', 'front')
        .toggle('brake', 'low_power', 'rear')
        .toggle('brake', 'rubbing', 'rear')
        .toggle('wheel', 'ok', 'front')
        .toggle('wheel', 'uneven', 'rear')
        .toggle('chain', 'm75');
    final saved = QuickReviewSheet(sheet.json);
    const keys = ['drive', 'brake', 'wheel', 'chain', 'gears', 'shift'];
    expect(keys.where((key) => !saved.done(key)), ['gears', 'shift']);
    expect(saved.summary('brake'), 'Atrás · frena poco, roza');
    expect(saved.summary('wheel'), 'Atrás · descentrada');
    final tab = MechanicJobDiagnosisSheet.fromJson(saved.json);
    expect(tab.drivetrain.chainLubricationStatus, 'dirty');
    expect(tab.drivetrain.chainWearPercent, 75);
    expect(tab.frontBrake.noSymptoms, isTrue);
    expect(tab.rearBrake.symptomKeys, ['low_power', 'rubbing']);
    expect(tab.frontWheel.rimCondition, 'ok');
    expect(tab.rearWheel.spokeCondition, 'uneven');
    expect(tab.rearWheel.rimCondition, isNull);
    expect(tab.drivetrain.cassetteCondition, isNull);
    expect(tab.drivetrain.shiftsSmoothly, isFalse);
    expect(tab.drivetrain.cableCondition, isNull);
    expect(tab.drivetrain.rearDerailleurCondition, isNull);
    expect(tab.rearWheel.hubBearingCondition, isNull);
    expect(tab.frontWheel.hubBearingCondition, isNull);
  });

  test('cada respuesta toca sólo su campo y un segundo toque la quita', () {
    // Un dato faltante no se completa con los valores por defecto de la ficha.
    const expected = {
      'drive': {
        'ok': ('chain_lubrication_status', 'ok'),
        'dirty': ('chain_lubrication_status', 'dirty'),
        'dry': ('chain_lubrication_status', 'dry'),
      },
      'brake': {
        'clear': ('symptom_keys', ['none']),
        'low_power': ('symptom_keys', ['low_power']),
        'rubbing': ('symptom_keys', ['rubbing']),
        'noise': ('symptom_keys', ['noise']),
        'worn': ('pad_wear_percent', 60),
      },
      'wheel': {
        'ok': ('rim_condition', 'ok'),
        'uneven': ('spoke_condition', 'uneven'),
        'loose': ('spoke_condition', 'loose'),
        'broken': ('spoke_condition', 'broken'),
      },
      'tire': {
        'ok': ('tire_condition', 'ok'),
        'worn': ('tire_condition', 'worn'),
        'damaged': ('tire_condition', 'damaged'),
        'flat': ('tube_condition', 'flat'),
      },
      'chain': {
        'below': ('chain_wear_band', 'below_50'),
        'm50': ('chain_wear_percent', 50),
        'm75': ('chain_wear_percent', 75),
        'm100': ('chain_wear_percent', 100),
      },
      'gears': {
        'ok': ('cassette_condition', 'ok'),
        'worn': ('cassette_condition', 'worn'),
      },
      'shift': {
        'smooth': ('shifting_condition', 'ok'),
        'attention': ('rear_derailleur_condition', 'attention'),
        'high_friction': ('cable_condition', 'high_friction'),
        'frayed': ('cable_condition', 'frayed'),
      },
      'hub': {
        'ok': ('hub_bearing_condition', 'ok'),
        'play': ('hub_bearing_condition', 'play'),
        'rough': ('hub_bearing_condition', 'rough'),
      },
    };
    expect(quickReviewParts.keys, expected.keys);
    expected.forEach((key, answers) {
      final seat = switch (key) {
        'brake' => 'front_brake',
        'hub' || 'wheel' || 'tire' => 'front_wheel',
        _ => 'drivetrain',
      };
      final side = seat == 'drivetrain' ? '' : 'front';
      expect(quickReviewParts[key]!.options.keys, answers.keys);
      answers.forEach((code, answer) {
        final marked = empty.toggle(key, code, side);
        expect(
            marked.json,
            {
              seat: {answer.$1: answer.$2}
            },
            reason: code);
        final fromTab = MechanicJobDiagnosisSheet.fromJson(marked.json);
        final reread = QuickReviewSheet(fromTab.toJson());
        expect(reread.marks(key, side), [code]);
        expect(marked.toggle(key, code, side).json, isEmpty);
      });
    });
  });

  for (final (key, good, front, rear) in [
    ('brake', 'clear', 'delantero', 'trasero'),
    ('wheel', 'ok', 'delantera', 'trasera'),
    ('tire', 'ok', 'delantero', 'trasero'),
    ('hub', 'ok', 'delantera', 'trasera'),
  ]) {
    test('$key exige ambos lados e identifica el que falta', () {
      expect(empty.summary(key), 'Falta revisar');
      final one = empty.toggle(key, good, 'front');
      expect(one.done(key), isFalse);
      expect(one.summary(key), 'Falta $rear');
      final both = one.toggle(key, good, 'rear');
      expect(both.done(key), isTrue);
      expect(both.bothGood(key), isTrue);
      expect(both.json, empty.toggle(key, good, 'both').json);
      expect(both.toggle(key, good, 'front').summary(key), 'Falta $front');
      expect(both.toggle(key, good, 'both').json, isEmpty);
      expect(one.summary(key), 'Falta $rear');
    });
  }

  test('un freno gastado se suma a su síntoma y quita Sin síntomas', () {
    final front = empty
        .toggle('brake', 'low_power', 'front')
        .toggle('brake', 'worn', 'front');
    expect(front.marks('brake', 'front'), ['low_power', 'worn']);
    expect(front.summary('brake'), 'Falta trasero');
    // Con sólo el desgaste ya se miró.
    final worn = front.toggle('brake', 'worn', 'rear');
    expect(worn.done('brake'), isTrue);
    expect(worn.summary('brake'),
        'Adelante · frena poco, gastado / Atrás · gastado');
    final good = worn.toggle('brake', 'clear', 'both');
    expect(good.bothGood('brake'), isTrue);
    expect(good.json['rear_brake'], {
      'symptom_keys': ['none'],
    });
    // Sin síntomas y gastado: lo que se ve es el desgaste.
    final both = good.toggle('brake', 'worn', 'rear');
    expect(both.marks('brake', 'rear'), ['worn']);
    expect(both.bothGood('brake'), isFalse);
    // Lo medido en la hoja larga se respeta, y lo bueno no se toca.
    final measured = QuickReviewSheet({
      'front_brake': {'pad_wear_percent': 85},
      'rear_brake': {'pad_wear_percent': 25},
    });
    expect(measured.marks('brake', 'front'), ['worn']);
    expect(measured.marks('brake', 'rear'), isEmpty);
    expect(measured.toggle('brake', 'clear', 'rear').json['rear_brake'], {
      'pad_wear_percent': 25,
      'symptom_keys': ['none'],
    });
  });

  test('un neumático gastado también se pincha, y Bueno los quita', () {
    final flat = empty
        .toggle('tire', 'ok', 'both')
        .toggle('tire', 'flat', 'rear')
        .toggle('tire', 'worn', 'rear');
    expect(flat.marks('tire', 'rear'), ['worn', 'flat']);
    expect(flat.summary('tire'), 'Atrás · gastado, pinchado');
    expect(flat.json['rear_wheel'],
        {'tube_condition': 'flat', 'tire_condition': 'worn'});
    // Entre gastado y dañado se elige uno; el pinchazo se queda.
    final damaged = flat.toggle('tire', 'damaged', 'rear');
    expect(damaged.marks('tire', 'rear'), ['damaged', 'flat']);
    expect(damaged.toggle('tire', 'flat', 'rear').marks('tire', 'rear'),
        ['damaged']);
    expect(damaged.toggle('tire', 'ok', 'rear').json['rear_wheel'],
        {'tire_condition': 'ok'});
    // Sólo pinchado ya es haberlo mirado; una cámara buena, no.
    expect(
        empty.toggle('tire', 'flat', 'front').summary('tire'), 'Falta trasero');
    final fine = QuickReviewSheet(const {
      'front_wheel': {'tube_condition': 'ok'}
    });
    expect(fine.summary('tire'), 'Falta revisar');
    expect(fine.marks('tire', 'front'), isEmpty);
  });

  test('quitar Pinchado de una hoja del formulario lo deja vacío, no ausente',
      () {
    // Sin la clave, la base repone la marca: cree que escribe una app que no
    // conoce la cámara.
    final form = QuickReviewSheet(const MechanicJobDiagnosisSheet(
      rearWheel: WheelDiagnosisSheet(tubeCondition: 'flat'),
    ).toJson());
    expect(form.marks('tire', 'rear'), ['flat']);
    for (final after in [
      form.toggle('tire', 'flat', 'rear'),
      form.toggle('tire', 'ok', 'rear'),
    ]) {
      expect(after.marks('tire', 'rear'), isNot(contains('flat')));
      expect(after.json['rear_wheel'], containsPair('tube_condition', null));
    }
  });

  test('los síntomas se combinan por lado y excluyen Sin síntomas', () {
    final front = empty
        .toggle('brake', 'clear', 'both')
        .toggle('brake', 'rubbing', 'front')
        .toggle('brake', 'noise', 'front');
    expect(front.marks('brake', 'front'), ['rubbing', 'noise']);
    expect(front.marks('brake', 'rear'), ['clear']);
    expect(front.toggle('brake', 'clear', 'front').bothGood('brake'), isTrue);
    final last = front.toggle('brake', 'rubbing', 'front');
    expect(last.marks('brake', 'front'), ['noise']);
    expect(last.toggle('brake', 'noise', 'front').summary('brake'),
        'Falta delantero');
  });

  test('el intervalo, los cambios y el centrado reemplazan su alternativa', () {
    final first = empty
        .toggle('wheel', 'loose', 'rear')
        .toggle('hub', 'play', 'rear')
        .toggle('chain', 'm100')
        .toggle('shift', 'attention');
    final second = first
        .toggle('wheel', 'ok', 'both')
        .toggle('chain', 'below')
        .toggle('shift', 'frayed')
        .toggle('shift', 'smooth');
    final tab = MechanicJobDiagnosisSheet.fromJson(second.json);
    expect(tab.rearWheel.hubBearingCondition, 'play');
    expect(tab.rearWheel.rimCondition, 'ok');
    expect(tab.rearWheel.spokeCondition, isNull);
    expect(tab.drivetrain.chainWearBelow50, isTrue);
    expect(tab.drivetrain.chainWearPercent, isNull);
    expect(tab.drivetrain.shiftsSmoothly, isTrue);
    expect(tab.drivetrain.rearDerailleurCondition, isNull);
    expect(tab.drivetrain.cableCondition, isNull);
    final third = second
        .toggle('chain', 'm50')
        .toggle('shift', 'high_friction')
        .toggle('wheel', 'uneven', 'rear');
    expect(third.json['drivetrain'], {
      'chain_wear_percent': 50,
      'cable_condition': 'high_friction',
    });
    expect(third.json['rear_wheel'], {
      'hub_bearing_condition': 'play',
      'spoke_condition': 'uneven',
    });
  });

  test('una piola buena, el vacío y desconocido no cuentan como revisados', () {
    final sheet = QuickReviewSheet({
      'drivetrain': {
        'cable_condition': 'ok',
        'chain_lubrication_status': 'unknown',
        'cassette_condition': '',
        'chain_wear_percent': null,
      },
      'front_brake': {'symptom_keys': []},
      'rear_brake': {
        'symptom_keys': ['none']
      },
    });
    expect(quickReviewParts.keys.where(sheet.done), isEmpty);
    expect(sheet.summary('brake'), 'Falta delantero');
    expect(
        sheet.toggle('shift', 'smooth').json['drivetrain']['cable_condition'],
        'ok');
  });

  test('el historial preserva la medición antigua y los campos no preguntados',
      () {
    final notes = ['Dato adicional'];
    final input = {
      'drivetrain': {'chain_wear_percent': 0.75, 'shifter_condition': 'sticky'},
      'rear_brake': {'rotor_thickness_mm': 1.8, 'notes': 'Revisado'},
      'other': {'details': notes},
    };
    final before = QuickReviewSheet(input);
    notes.clear();
    final after = before.toggle('drive', 'ok').toggle('brake', 'noise', 'rear');
    expect(before.json['drivetrain'], input['drivetrain']);
    expect(after.marks('chain'), ['m75']);
    expect(after.json['drivetrain']['chain_wear_percent'], 0.75);
    expect(after.json['drivetrain']['shifter_condition'], 'sticky');
    expect(after.json['other']['details'], ['Dato adicional']);
    expect(after.json['rear_brake']['rotor_thickness_mm'], 1.8);
    expect(after.json['rear_brake']['notes'], 'Revisado');
    expect(
        () => after.json['other']['details'].clear(), throwsUnsupportedError);
    expect(
        () => after.json['rear_brake']['notes'] = null, throwsUnsupportedError);
  });

  test('los atajos no borran hallazgos exclusivos de Diagnóstico', () {
    final detailed = QuickReviewSheet({
      'front_brake': {
        'symptom_keys': ['spongy_lever']
      },
      'front_wheel': {'rim_condition': 'cracked'},
      'rear_wheel': {'hub_bearing_condition': 'replace'},
      'drivetrain': {
        'rear_derailleur_condition': 'bent',
        'chain_wear_percent': 61
      },
    });
    expect(detailed.summary('brake'), 'Falta trasero');
    expect(detailed.summary('wheel'), 'Falta trasera');
    expect(detailed.summary('hub'), 'Falta delantera');
    expect(detailed.summary('shift'), 'Anotado en Diagnóstico');
    expect(detailed.summary('chain'), 'Anotado en Diagnóstico');
    expect(detailed.toggle('brake', 'clear', 'both'), same(detailed));
    expect(detailed.toggle('wheel', 'ok', 'both'), same(detailed));
    expect(detailed.toggle('hub', 'ok', 'both'), same(detailed));
    expect(detailed.toggle('shift', 'smooth'), same(detailed));
    expect(detailed.toggle('chain', 'below'), same(detailed));
    final more = detailed.toggle('brake', 'noise', 'front');
    expect(more.json['front_brake']['symptom_keys'], ['spongy_lever', 'noise']);
  });

  test('un rango dicho en un servicio se ve y cede ante la medición', () {
    final sheet = QuickReviewSheet(const {
      'drivetrain': {'chain_wear_band': '50_to_75', 'cable_condition': 'ok'},
    });
    expect(sheet.done('chain'), isTrue);
    expect(sheet.summary('chain'), 'Entre 0,50 y 0,75');
    expect(sheet.toggle('chain', 'm75').json['drivetrain'],
        {'chain_wear_percent': 75, 'cable_condition': 'ok'});
    expect(sheet.toggle('chain', 'below').json['drivetrain'],
        {'chain_wear_band': 'below_50', 'cable_condition': 'ok'});
  });
}
