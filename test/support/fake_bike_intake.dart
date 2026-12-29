import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/painting.dart' show ImageProvider, MemoryImage;
import 'package:vinabike_erp/modules/bikeshop/services/bike_framing.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_intake_photos.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_photo_analysis.dart';

/// El servidor de las fotos del ingreso, de mentira: anota lo que recibe y
/// contesta lo que se le diga, cuando se le diga.
class FakeBikeIntake implements BikeIntakeGateway {
  final uploads = <String, List<String>>{};
  final started = <String>[];
  final attached = <(String, String)>[];
  final asked = <(String, Map<String, String>)>[];

  /// Contesta esto, o espera la respuesta que se complete.
  FutureOr<Map<String, dynamic>> Function(String stage) answer =
      (_) => {'clear': true, 'source': null, 'facts': <String, dynamic>{}};
  Future<void> Function()? onUpload;
  Map<String, dynamic>? set;
  Map<String, dynamic>? Function()? onLook;

  /// Para qué bici partió cada juego, y la imagen que se le hizo.
  final startedFor = <String>[];
  Uint8List portraitBytes = Uint8List(0);

  static Map<String, dynamic> facts(Map<String, String> high,
          {Map<String, String> low = const {}, String from = 'foto'}) =>
      {
        'clear': true,
        'source': null,
        'facts': {
          for (final (facts, confidence) in [(high, 'high'), (low, 'low')])
            for (final fact in facts.entries)
              fact.key: {
                'value': fact.value,
                'confidence': confidence,
                'from': confidence == 'low' ? 'ficha' : from,
                'evidence': 'a la vista'
              }
        }
      };

  @override
  Future<void> upload(String setId, String name, Uint8List jpeg) async {
    await onUpload?.call();
    uploads.putIfAbsent(setId, () => []).add(name);
  }

  @override
  Future<Map<String, dynamic>> start(
      String setId, List<String> names, String bikeId) async {
    started.add(setId);
    startedFor.add(bikeId);
    return {'id': setId};
  }

  @override
  Future<Map<String, dynamic>> read(
      String setId, String stage, Map<String, String> facts) async {
    asked.add((stage, facts));
    return answer(stage);
  }

  @override
  Future<Map<String, dynamic>?> look(String setId) async =>
      onLook == null ? set : onLook!();

  /// La foto que subió otro equipo.
  Uint8List remotePhoto = Uint8List.fromList([1, 2, 3]);

  /// Las fotos originales de la bici, y las que se pidieron.
  List<BikePhotoSet> sets = const [];
  final opened = <String>[];
  Object? photoFailure;

  @override
  Future<List<BikePhotoSet>> photoSets(String bikeId) async => sets;

  @override
  Future<Uint8List> photo(String setId, [BikeShot shot = BikeShot.full]) async {
    opened.add('$setId/${shot.file}');
    if (photoFailure case final failure?) throw failure;
    return remotePhoto;
  }

  @override
  ImageProvider portrait(String path) => MemoryImage(portraitBytes);

  @override
  Future<void> attach(String setId, String bikeId) async =>
      attached.add((setId, bikeId));

  /// Lo que se terminó de leer con la bici ya guardada, y cuándo.
  (String, DateTime)? late;

  @override
  Future<({String setId, BikePhotoReading reading})?> unread(
      String bikeId, DateTime savedAt) async {
    final (id, at) = late ?? ('', DateTime(0));
    return at.isAfter(savedAt)
        ? (setId: id, reading: BikePhotoReading.parse(set!['reading'] as Map))
        : null;
  }
}

Future<BikePhotoFiles> plainPhotos(BikeCapture capture) async => (
      jpegs: {
        for (final photo in capture.photos.entries) photo.key.file: photo.value
      },
      wheels: null
    );
