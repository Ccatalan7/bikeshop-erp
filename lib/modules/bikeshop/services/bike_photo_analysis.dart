import 'dart:convert';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/bikeshop_models.dart';

enum PhotoField {
  brand('Marca'),
  model('Modelo'),
  years('Año'),
  type('Tipo'),
  color('Color'),
  wheel('Aro'),
  material('Cuadro'),
  brakes('Frenos'),
  groupset('Grupo');

  const PhotoField(this.label);
  final String label;
}

class BikePhotoFact {
  const BikePhotoFact(this.field, this.value, this.high, this.evidence);
  final PhotoField field;
  final String value;
  final bool high;
  final String evidence;
  bool get range => field == PhotoField.years && value.contains('-');
  bool get automatic => high && !range && evidence.isNotEmpty;
  String get display => switch (field) {
        PhotoField.type => BikeType.fromDbValue(value)?.displayName ?? value,
        PhotoField.brakes => switch (value) {
            'hydraulic_disc' => 'Disco hidráulico',
            'mechanical_disc' => 'Disco mecánico',
            'rim' => 'Llanta',
            _ => value
          },
        _ => value
      };
}

class BikePhotoReading {
  const BikePhotoReading(this.clear, this.values);
  final bool clear;
  final List<BikePhotoFact> values;
  factory BikePhotoReading.parse(Map data) {
    if (data['clear'] == false) return const BikePhotoReading(false, []);
    if (data['clear'] != true) throw const FormatException();
    final values = <BikePhotoFact>[];
    for (final field in PhotoField.values) {
      final fact = data[field.name];
      if (fact is! Map || !const ['low', 'high'].contains(fact['confidence'])) {
        continue;
      }
      final raw = fact['value'];
      if (raw is! String ||
          raw.trim().isEmpty ||
          raw.length > 100 ||
          raw.contains(RegExp(r'[\x00-\x1F]'))) {
        continue;
      }
      final value = raw.trim();
      if (field == PhotoField.years) {
        if (!RegExp(r'^\d{4}(-\d{4})?$').hasMatch(value)) continue;
        final bounds = value.split('-').map(int.parse);
        if (bounds.first < 1950 ||
            bounds.last > DateTime.now().year + 1 ||
            bounds.last < bounds.first) {
          continue;
        }
      }
      if (field == PhotoField.type &&
          !BikeType.values.any((t) => t.dbValue == value)) {
        continue;
      }
      values.add(BikePhotoFact(field, value, fact['confidence'] == 'high',
          fact['evidence']?.toString().trim() ?? ''));
    }
    return BikePhotoReading(true, values);
  }
  static Future<BikePhotoReading> analyze(
      Uint8List photo, Map<String, String> facts) async {
    final client = Supabase.instance.client;
    final user = client.auth.currentUser?.id;
    if (user == null) throw StateError('Sin sesión');
    final response =
        await client.functions.invoke('bike-photo-analysis', body: {
      'photo': base64Encode(photo),
      'facts': {
        for (final k in PhotoField.values)
          if (facts[k.name]?.trim().isNotEmpty == true) k.name: facts[k.name]
      },
    }).timeout(const Duration(seconds: 45));
    if (client.auth.currentUser?.id != user ||
        response.status != 200 ||
        response.data is! Map) {
      throw StateError('Sin análisis');
    }
    return BikePhotoReading.parse(response.data as Map);
  }
}

/// A deleted value is also a deliberate edit. A second photo supersedes
/// any pending analysis, without waiting for the network request.
class PhotoRevision {
  int generation = 0;
  final _written = <String>{};
  void start(Map<String, String> facts) {
    generation++;
    _written
      ..clear()
      ..addAll(facts.keys.where((k) => facts[k]!.trim().isNotEmpty));
  }

  void edited(String field) => _written.add(field);
  bool canFill(String key, Map<String, String> current) =>
      !_written.contains(key) && (current[key]?.trim().isEmpty ?? true);
}

/// Keep photo-only details distinct from workshop-confirmed measurements.
Map<String, String> photoObservations(BikeProfile? profile) {
  final values = profile?.technicalProfile['photoObservations'];
  if (values is! Map) return {};
  return {
    for (final key in PhotoField.values)
      if (values[key.name] is String) key.name: values[key.name] as String
  };
}

extension PhotoDestination on BikePhotoFact {
  BikeType? get persistableType => BikeType.values
      .where((t) => t.supportedByWorkshop && t.dbValue == value)
      .firstOrNull;
  bool get canonicalBrake =>
      const {'hydraulic_disc', 'mechanical_disc', 'rim'}.contains(value);
}
