/// Los datos de la bici que compara el motor de compatibilidad y que la ficha
/// no dejaba anotar: el largo del eje, la forma de la pastilla, el tubo del
/// asiento por dentro. Las opciones son las que acepta
/// `bike_fact_valid_internal`; una medida se elige, no se escribe.
library;

/// Cómo se guarda el valor elegido.
enum BikeFitFactKind { number, text, yesNo }

class BikeFitFact {
  const BikeFitFact(this.options, [this.kind = BikeFitFactKind.text]);

  /// Lo que se guarda → cómo lo dice el taller.
  final Map<String, String> options;
  final BikeFitFactKind kind;

  Object? stored(String? value) => value == null
      ? null
      : switch (kind) {
          BikeFitFactKind.number => num.tryParse(value),
          BikeFitFactKind.yesNo => value == 'true',
          BikeFitFactKind.text => value,
        };

  /// Lo guardado, como lo escribe la lista: 54.0 es «54».
  String? shown(Object? raw) {
    final text = raw?.toString().trim() ?? '';
    if (text.isEmpty) return null;
    if (kind != BikeFitFactKind.number) return text;
    final number = num.tryParse(text.replaceAll(',', '.'));
    if (number == null) return text;
    return number == number.truncate() ? '${number.toInt()}' : '$number';
  }
}

final Map<String, BikeFitFact> kBikeFitFacts = {
  'rearDerailleurMount': const BikeFitFact({
    'Pata/postiza estándar': 'A la postiza',
    'Con uña / claw': 'Con uña',
    'Direct mount': 'Direct Mount',
  }),
  'largestCogTeeth': _measures(_cogTeeth, 'dientes'),
  'frontDerailleurTubeMm': _measures(const ['28.6', '31.8', '34.9'], 'mm'),
  'shiftActuationFamily': const BikeFitFact({
    'shimano_sis_6_9': 'Shimano 6 a 9 velocidades',
    'shimano_dynasys_10': 'Shimano 10 de cerro',
    'shimano_dynasys_11_12': 'Shimano 11 y 12 de cerro',
    'shimano_linkglide': 'Shimano LinkGlide',
    'shimano_road': 'Shimano de ruta',
    'sram_exact': 'SRAM Exact Actuation',
    'sram_x_actuation': 'SRAM X-Actuation',
    'sram_axs_road': 'SRAM AXS de ruta',
    'sram_t_type': 'SRAM T-Type',
    'campagnolo': 'Campagnolo',
    'microshift_advent': 'microSHIFT Advent',
    'friction_universal': 'Fricción',
  }),
  'chainringBcdMm': _measures(_bolts, 'mm'),
  'spindleLengthMm': _measures(_spindles, 'mm'),
  'pedalThread': const BikeFitFact({'9/16': '9/16″', '1/2': '1/2″'}),
  for (final side in ['front', 'rear']) ...{
    '${side}BrakeMount': const BikeFitFact({
      'International Standard': 'IS',
      'Post Mount': 'Post Mount',
      'Flat Mount': 'Flat Mount',
    }),
    '${side}BrakePadShape': BikeFitFact({
      for (final shape in _padShapes) shape: shape,
    }),
    '${side}RotorPadCompounds': const BikeFitFact({
      'Sólo resina': 'Sólo resina',
      'Resina o metálica': 'Resina o metálica',
    }),
    '${side}RimPadStudType': const BikeFitFact({
      'Espárrago roscado': 'Espárrago con hilo',
      'Poste liso': 'Poste liso',
      'Perno de ruta': 'Perno de ruta',
    }),
    '${side}BrakeCablePull': const BikeFitFact({
      'Tiro largo (V-brake / disco mecánico tiro largo)': 'Largo (V-brake)',
      'Tiro corto (ruta / cantilever / caliper)': 'Corto (ruta, cantilever)',
    }),
    '${side}BrakeCableHead': const BikeFitFact({
      'Barril (MTB / manillas planas)': 'Barril (cerro)',
      'Pera (ruta)': 'Pera (ruta)',
    }),
    '${side}TireWidthMm': BikeFitFact({
      for (final width in _tireWidths)
        '$width': '$width mm · ${_comma((width / 25.4).toStringAsFixed(1))}″',
    }, BikeFitFactKind.number),
    '${side}SpokeHead': const BikeFitFact({
      'J-Bend': 'Con codo',
      'Straight Pull': 'Recta',
    }),
  },
  'steererThreaded': const BikeFitFact(
      {'false': 'Sin hilo', 'true': 'Con hilo'}, BikeFitFactKind.yesNo),
  'quillDiameterMm':
      _measures(const ['21.1', '22', '22.2', '25.4', '28.6'], 'mm'),
  'seatTubeBoreMm': _measures(_seatTubes, 'mm'),
  'seatTubeOuterDiameterMm': _measures(const [
    '25.4',
    '28.6',
    '29.8',
    '30',
    '31.8',
    '34.9',
    '36.4',
    '38.6',
    '40',
  ], 'mm'),
};

BikeFitFact _measures(List<String> values, String unit) => BikeFitFact(
    {for (final value in values) value: '${_comma(value)} $unit'},
    BikeFitFactKind.number);

String _comma(String value) => value.replaceAll('.', ',');

final _cogTeeth = [
  for (var teeth = 14; teeth <= 30; teeth++) '$teeth',
  for (final teeth in [32, 34, 36, 38, 40, 42, 44, 46, 48, 50, 51, 52])
    '$teeth',
];

const _bolts = [
  '58',
  '64',
  '68',
  '74',
  '76',
  '80',
  '88',
  '94',
  '96',
  '104',
  '107',
  '110',
  '120',
  '130',
  '135',
];

const _spindles = [
  '103',
  '107',
  '108',
  '109',
  '109.5',
  '110',
  '110.5',
  '111',
  '113',
  '113.5',
  '115',
  '116',
  '117.5',
  '118',
  '118.5',
  '119',
  '120',
  '121',
  '122',
  '122.5',
  '123',
  '124',
  '124.5',
  '125',
  '125.5',
  '126',
  '127',
  '127.5',
  '128',
  '131',
];

const _padShapes = [
  'B01S',
  'Shimano D03S',
  'Shimano G03S y J04C',
  'A01S',
  'MJ-944',
  'Avid BB5',
  'Avid BB7 y Juicy',
  'SRAM Level y DB',
  'SRAM Guide y G2',
  'Magura MT de 2 pistones',
  'Zoom',
  'Redonda de 23,5 mm',
  'Shimano K05S',
  'SRAM Code',
  'SRAM HRD',
  'Tektro N11.11',
  'Tektro IOX.11',
  'Hayes CX y MX',
  'Hayes HFX-9',
  'Hayes Ryde',
];

const _tireWidths = [
  18, 20, 23, 25, 26, 28, 30, 32, 33, 35, 37, 38, 40, 42, 44, 45, 47, 50, 52, //
  54, 55, 56, 57, 58, 59, 60, 61, 62, 64, 65,
];

const _seatTubes = [
  '22',
  '22.2',
  '24',
  '25',
  '25.4',
  '25.6',
  '25.8',
  '26',
  '26.2',
  '26.4',
  '26.6',
  '26.8',
  '27',
  '27.2',
  '27.4',
  '27.6',
  '27.8',
  '28',
  '28.6',
  '29.4',
  '29.6',
  '29.8',
  '30',
  '30.2',
  '30.4',
  '30.6',
  '30.8',
  '30.9',
  '31.4',
  '31.6',
  '31.8',
  '32',
  '33.9',
  '34.9',
];
