import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show ImageProvider, NetworkImage;
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/models/bike_catalog_models.dart';
import '../../../shared/services/image_service.dart';
import '../../../shared/services/tenant_service.dart';
import 'bike_framing.dart';
import 'bike_identity_draft.dart' show kBikeImagesBucket;
import 'bike_photo_analysis.dart';
import 'bike_photo_luma.dart';
import 'bike_wheels.dart';

/// Si el ingreso ofrece la cámara: `company_settings.bike_camera_mode`. `on` la
/// muestra a todos; `test`, sólo en la app de prueba; sin fila, apagada.
class BikeCameraSwitch extends ChangeNotifier {
  BikeCameraSwitch._();
  static final instance = BikeCameraSwitch._();

  static const settingKey = 'bike_camera_mode';

  /// Lo fija una prueba, sin leer la base.
  @visibleForTesting
  static bool? forced;

  bool _on = false;
  String? _tenant;
  bool get on => forced ?? (_on && _tenant == TenantService().currentTenantId);

  static bool shows(Object? mode, {bool debug = kDebugMode}) =>
      mode == 'on' || (mode == 'test' && debug);

  /// Se relee cada vez que se abre una ficha: es una fila, y así apagarla vale al
  /// tiro. Si no se puede leer, queda como estaba.
  Future<void> load() async {
    if (forced != null) return;
    try {
      final tenant = await TenantService().getTenantId();
      if (tenant == null) return;
      final row = await Supabase.instance.client
          .from('company_settings')
          .select('value')
          .eq('tenant_id', tenant)
          .eq('key', settingKey)
          .maybeSingle();
      final next = shows(row?['value']);
      if (next == _on && tenant == _tenant) return;
      _on = next;
      _tenant = tenant;
      notifyListeners();
    } on Object catch (error) {
      debugPrint('No se leyó si la cámara está encendida: $error');
    }
  }
}

/// Lo que salió de la cámara, o la foto elegida de la galería.
class BikeCapture {
  const BikeCapture(this.photos);
  BikeCapture.single(Uint8List photo) : photos = {BikeShot.full: photo};
  final Map<BikeShot, Uint8List> photos;
  Uint8List get full => photos[BikeShot.full]!;
}

/// Las fotos originales de una bici, de una vez que se fotografió.
@immutable
class BikePhotoSet {
  const BikePhotoSet({required this.id, required this.at, required this.shots});

  final String id;
  final DateTime at;

  /// Las que sacó la persona. Los recortes son de la completa.
  final List<BikeShot> shots;

  static List<BikePhotoSet> listFrom(Object? raw) => [
        if (raw is List)
          for (final row in raw)
            if (row is Map && row['id'] is String && row['files'] is List)
              if (DateTime.tryParse('${row['created_at']}') case final at?)
                BikePhotoSet(id: row['id'] as String, at: at, shots: [
                  for (final shot in BikeShot.values)
                    if ((row['files'] as List).contains(shot.file)) shot,
                ]),
      ];
}

/// Las fotos listas para mandar, por nombre, y dónde quedó la bici.
typedef BikePhotoFiles = ({Map<String, Uint8List> jpegs, WheelPair? wheels});

/// El servidor de las fotos del ingreso (20261222110000) y de la imagen de
/// catálogo que hace con ellas (20261222120000).
abstract class BikeIntakeGateway {
  Future<void> upload(String setId, String name, Uint8List jpeg);

  /// [bikeId] es el número que tendrá la bici: su imagen vive en su carpeta y
  /// suele estar lista antes de que la guarden.
  Future<Map<String, dynamic>> start(
      String setId, List<String> names, String bikeId);
  Future<Map<String, dynamic>> read(
      String setId, String stage, Map<String, String> facts);
  Future<Map<String, dynamic>?> look(String setId);
  Future<void> attach(String setId, String bikeId);

  /// Lo que terminó de leerse después de [savedAt], cuando la bici ya estaba
  /// guardada: todavía no está en ella.
  Future<({String setId, BikePhotoReading reading})?> unread(
      String bikeId, DateTime savedAt);

  /// Las fotos originales de una bici, la última vez primero.
  Future<List<BikePhotoSet>> photoSets(String bikeId);

  /// Una foto original, tal como se subió.
  Future<Uint8List> photo(String setId, [BikeShot shot = BikeShot.full]);
  ImageProvider portrait(String path);
}

class SupabaseBikeIntakeGateway implements BikeIntakeGateway {
  const SupabaseBikeIntakeGateway();
  static const _bucket = 'vinabike-files';
  SupabaseClient get _client => Supabase.instance.client;

  /// Van al depósito privado del taller: en la foto cruda puede salir una
  /// persona.
  @override
  Future<void> upload(String setId, String name, Uint8List jpeg) async {
    final tenant = await TenantService().getTenantId();
    if (tenant == null) throw StateError('Sin taller');
    try {
      await _client.storage.from(_bucket).uploadBinary(
          '$tenant/bike-intake/$setId/$name.jpg', jpeg,
          fileOptions: const FileOptions(contentType: 'image/jpeg'));
    } on StorageException catch (error) {
      // Ya había llegado: la respuesta se perdió en el camino.
      if (error.statusCode != '409') rethrow;
    }
  }

  @override
  Future<Map<String, dynamic>> start(
          String setId, List<String> names, String bikeId) =>
      _call('bike_photo_set_start_v1',
          {'p_set_id': setId, 'p_files': names, 'p_bike_id': bikeId});

  @override
  Future<List<BikePhotoSet>> photoSets(String bikeId) async {
    final tenant = await TenantService().getTenantId();
    if (tenant == null) return const [];
    return BikePhotoSet.listFrom(await _client
        .from('bike_photo_sets')
        .select('id, created_at, files')
        .eq('tenant_id', tenant)
        .eq('bike_id', bikeId)
        .order('created_at', ascending: false)
        .limit(5));
  }

  @override
  Future<Uint8List> photo(String setId, [BikeShot shot = BikeShot.full]) async {
    final tenant = await TenantService().getTenantId();
    if (tenant == null) throw StateError('Sin taller');
    return _client.storage
        .from(_bucket)
        .download('$tenant/bike-intake/$setId/${shot.file}.jpg');
  }

  @override
  ImageProvider portrait(String path) =>
      NetworkImage(ImageService.publicUrlFor(kBikeImagesBucket, path));

  @override
  Future<Map<String, dynamic>?> look(String setId) =>
      _client.rpc<Map<String, dynamic>?>('bike_photo_set_v1',
          params: {'p_set_id': setId});

  @override
  Future<void> attach(String setId, String bikeId) async {
    await _call(
        'bike_photo_set_attach_v1', {'p_set_id': setId, 'p_bike_id': bikeId});
  }

  @override
  Future<({String setId, BikePhotoReading reading})?> unread(
      String bikeId, DateTime savedAt) async {
    final tenant = await TenantService().getTenantId();
    if (tenant == null) return null;
    final row = await _client
        .from('bike_photo_sets')
        .select('id, reading')
        .eq('tenant_id', tenant)
        .eq('bike_id', bikeId)
        .eq('reading_status', 'done')
        .gt('reading_at', savedAt.toUtc().toIso8601String())
        .order('reading_at', ascending: false)
        .limit(1)
        .maybeSingle();
    return row == null
        ? null
        : (
            setId: row['id'] as String,
            reading: BikePhotoReading.parse(row['reading'] as Map)
          );
  }

  Future<Map<String, dynamic>> _call(
      String name, Map<String, dynamic> params) async {
    final answer =
        await _client.rpc<Map<String, dynamic>>(name, params: params);
    if (answer['error'] case final String error) throw StateError(error);
    return answer;
  }

  @override
  Future<Map<String, dynamic>> read(
      String setId, String stage, Map<String, String> facts) async {
    final response = await _client.functions.invoke('bike-intake-read', body: {
      'setId': setId,
      'stage': stage,
      'facts': facts,
    }).timeout(const Duration(seconds: 150));
    final data = response.data;
    if (data is! Map) throw StateError('Sin lectura');
    if (data['error'] case final String error) throw StateError(error);
    return Map<String, dynamic>.from(data);
  }
}

enum BikeIntakeStep {
  idle(''),
  sending('Enviando foto'),
  seeing('Leyendo la foto'),
  searching('Buscando la ficha'),
  done('');

  const BikeIntakeStep(this.label);
  final String label;
}

/// Las fotos de un ingreso, desde que se sacan hasta que quedan con su bici. La
/// tiene el formulario y no la pantalla: nada de esto se espera para guardar.
class BikeIntakeSession extends ChangeNotifier {
  BikeIntakeSession(
      {BikeIntakeGateway? gateway,
      Future<BikePhotoFiles> Function(BikeCapture capture)? prepare,
      this.patience = const Duration(seconds: 4)})
      : gateway = gateway ?? defaultGateway,
        prepare = prepare ?? debugPrepare ?? bikePhotoFiles;

  /// Lo que pone una prueba en las sesiones que abre una pantalla.
  @visibleForTesting
  static BikeIntakeGateway? debugGateway;
  static BikeIntakeGateway get defaultGateway =>
      debugGateway ?? const SupabaseBikeIntakeGateway();
  @visibleForTesting
  static Future<BikePhotoFiles> Function(BikeCapture capture)? debugPrepare;
  @visibleForTesting
  static Future<Uint8List?> Function()? debugPick;

  /// Una foto elegida en este equipo.
  static Future<Uint8List?> pick() async {
    final choose = debugPick;
    if (choose != null) return choose();
    return (await ImageService.pickImage())?.bytes;
  }

  /// Una foto recién sacada con la cámara del teléfono, entera: achicarla pierde
  /// las letras de las piezas.
  static Future<Uint8List?> shoot() async {
    final choose = debugPick;
    if (choose != null) return choose();
    final photo = await ImagePicker().pickImage(source: ImageSource.camera);
    return photo?.readAsBytes();
  }

  final BikeIntakeGateway gateway;
  final Future<BikePhotoFiles> Function(BikeCapture capture) prepare;

  /// Cada cuánto se pregunta por una búsqueda que sigue en el servidor.
  final Duration patience;

  /// La última bici que recibió su imagen, y cuántas van: quien la muestra la
  /// vuelve a leer.
  static final portraits = ValueNotifier<(String, int)?>(null);

  BikeCapture? _capture;
  String? _setId, _bikeId;
  int _turn = 0;
  bool _started = false, _closed = false;

  /// Las fotos de [capture] ya están en el servidor y quien las espera lo sabe.
  bool _sent = false;

  BikeIntakeStep step = BikeIntakeStep.idle;
  String? problem;

  /// La foto poco clara se repite; una lectura que falló se reintenta.
  bool unclear = false;
  WheelPair? wheels;
  BikeCapture? get capture => _capture;
  Uint8List? get photo => _capture?.full;

  /// El juego de fotos de este ingreso, desde que se elige.
  String? get setId => _setId;
  bool get working =>
      step != BikeIntakeStep.idle && step != BikeIntakeStep.done;

  /// El servidor está haciendo su imagen de catálogo. No se espera para guardar.
  bool drawing = false;

  /// La imagen, cuando llega. Reemplaza a la foto en todas partes.
  ImageProvider? portrait;

  Map<PhotoField, BikePhotoFact> facts = const {};

  /// Lo que la foto puso en el formulario y sigue ahí.
  final _put = <PhotoField, String>{};

  /// Lo que tocó una persona: la foto no lo vuelve a tocar.
  final _touched = <PhotoField>{};
  Set<PhotoField> get applied => _put.keys.toSet();

  /// Lo visto que no tiene campo propio en el formulario; va a la ficha. De ésos,
  /// [fromSheet] son los que dice la ficha del modelo y no la foto.
  final observations = <String, String>{};
  final fromSheet = <String>{};

  void observe(BikePhotoFact fact) {
    observations[fact.field.code] = fact.value;
    fact.fromSheet
        ? fromSheet.add(fact.field.code)
        : fromSheet.remove(fact.field.code);
  }

  void unobserve(PhotoField field) {
    observations.remove(field.code);
    fromSheet.remove(field.code);
  }

  /// Lo que una persona miró y confirmó, o escribió: ya no es una duda.
  final confirmed = <PhotoField>{};

  /// Una persona dice qué es: lo confirma como está o lo corrige. Vacío es que no
  /// va.
  void say(PhotoField field, String value) {
    final listed = !field.hasBox || observations.containsKey(field.code);
    edited(field);
    if (listed && value.isNotEmpty) observations[field.code] = value;
    confirmed.add(field);
    _tell();
  }

  /// Lo que la persona dijo en el teléfono, una vez cada cosa. Lo que ya escribió
  /// alguien aquí se queda.
  final _heard = <PhotoField, String>{};
  void hear(Map<String, String> said,
      void Function(PhotoField field, String value) apply) {
    for (final MapEntry(key: code, :value) in said.entries) {
      final field = PhotoField.byCode(code);
      if (field == null || _heard[field] == value) continue;
      if (_touched.contains(field) && !_heard.containsKey(field)) continue;
      _heard[field] = value;
      apply(field, value);
    }
  }

  /// El modelo del catálogo que la foto prueba que es la bici.
  BikeCatalogEntry? model;

  void edited(PhotoField field) {
    _touched.add(field);
    _put.remove(field);
    unobserve(field);
  }

  /// Si el dato llena algo vacío o corrige lo que puso la misma foto.
  bool canFill(BikePhotoFact fact, Map<String, String> form) {
    if (_touched.contains(fact.field)) return false;
    final now = form[fact.field.code]?.trim() ?? '';
    // Ya está escrito, igual o distinto: no hay nada que poner.
    if (now == fact.value) return false;
    if (now.isNotEmpty && now != _put[fact.field]) return false;
    final brand = form[PhotoField.brand.code]?.trim().toLowerCase() ?? '';
    return switch (fact.field) {
      // El modelo es de una marca: sin ella, o con otra escrita, no se pone.
      PhotoField.model => brand.isNotEmpty &&
          brand == (facts[PhotoField.brand]?.value.toLowerCase() ?? brand),
      PhotoField.brand => (form[PhotoField.model.code] ?? '').trim().isEmpty ||
          _put.containsKey(PhotoField.model),
      _ => true,
    };
  }

  /// Manda las fotos y las lee: primero lo que se ve y después la ficha de ese
  /// modelo. [form] dice lo que hay escrito y [fill] pone un dato en su campo;
  /// [bikeId] es el número que tiene o tendrá la bici.
  ///
  /// En el teléfono que sigue un ingreso del computador, [onStarted] cuenta qué
  /// juego es y [outlives] termina de leer aunque la persona ya haya salido: lo
  /// está esperando la otra pantalla.
  ///
  /// Con la misma [capture] que ya llegó, sólo la lee de nuevo: el 2026-12-28 cada
  /// «Reintentar» volvía a subir las ocho fotos.
  Future<void> begin(
    BikeCapture capture, {
    required String bikeId,
    required Map<String, String> Function() form,
    required bool Function(BikePhotoFact fact) fill,
    Future<void> Function(String setId)? onStarted,
    bool outlives = false,
  }) async {
    final turn = ++_turn;
    bool gone() => turn != _turn || (_closed && _bikeId == null && !outlives);
    final arrived = _sent && identical(capture, _capture) ? _setId : null;
    final id = _setId = arrived ?? const Uuid().v4();
    final framed = wheels;
    _reset(capture);
    if (arrived != null) {
      _started = _sent = true;
      wheels = framed;
    } else {
      _go(BikeIntakeStep.sending);
      try {
        final ready = await prepare(capture);
        if (gone()) return;
        wheels = ready.wheels;
        _tell();
        await Future.wait([
          for (final photo in ready.jpegs.entries)
            gateway.upload(id, photo.key, photo.value)
        ]);
        if (gone()) return;
        await gateway.start(id, ready.jpegs.keys.toList(), bikeId);
        _started = true;
        if (_bikeId case final bike?) await gateway.attach(id, bike);
        if (onStarted != null) await onStarted(id);
        _sent = true;
        if (gone()) return;
      } on Object catch (error) {
        debugPrint('Las fotos del ingreso no se enviaron: $error');
        if (turn == _turn) _stop('No se pudo enviar la foto');
        return;
      }
    }
    try {
      _go(BikeIntakeStep.seeing);
      final seen = await _see(id, _written(form()), gone);
      if (gone()) return;
      if (!seen.clear) {
        unclear = true;
        return _stop('Foto poco clara');
      }
      _take(seen, form, fill);
      unawaited(_followPortrait(id, gone));
      _go(BikeIntakeStep.searching);
      final found = await _search(id, _written(form()), gone);
      if (gone()) return;
      if (found != null) _take(found, form, fill);
      _go(BikeIntakeStep.done);
    } on Object catch (error) {
      debugPrint('No se leyeron las fotos del ingreso: $error');
      // Con lo que se vio basta para seguir: la búsqueda es un extra.
      if (turn != _turn) return;
      _stop(facts.isEmpty ? 'No se pudo leer la foto' : null);
    }
  }

  /// Las fotos que sacó otro equipo (`phone_handoffs`): se ven y llenan el
  /// formulario igual que si fueran de aquí. El que las sacó las manda a leer.
  Future<void> follow(
    String setId, {
    required Map<String, String> Function() form,
    required bool Function(BikePhotoFact fact) fill,
  }) async {
    final turn = ++_turn;
    bool gone() => turn != _turn || (_closed && _bikeId == null);
    _setId = setId;
    _reset(null);
    _started = true;
    _go(BikeIntakeStep.seeing);
    unawaited(gateway.photo(setId).then((photo) async {
      if (gone()) return;
      _capture = BikeCapture.single(photo);
      _sent = true;
      _tell();
      final found = await wheelsInPhoto(photo);
      if (gone() || found == null) return;
      wheels = found;
      _tell();
    }).catchError((Object error) {
      debugPrint('No se vio la foto del teléfono: $error');
    }));
    if (_bikeId case final bike?) unawaited(attach(bike));
    // Entre ver y buscar pasan unos 30 segundos; a los 5 minutos ya no viene.
    for (var i = 0; i < 150; i++) {
      try {
        final set = await gateway.look(setId);
        if (gone()) return;
        final reading = set?['reading'];
        final status = set?['readingStatus'];
        if (reading is Map && (status == 'seen' || status == 'done')) {
          final seen = BikePhotoReading.parse(reading);
          if (!seen.clear) {
            unclear = true;
            return _stop('Foto poco clara');
          }
          if (step == BikeIntakeStep.seeing) {
            unawaited(_followPortrait(setId, gone));
          }
          _take(seen, form, fill);
          if (status == 'done') return _go(BikeIntakeStep.done);
          if (step != BikeIntakeStep.searching) _go(BikeIntakeStep.searching);
        } else if (status == 'failed') {
          return _stop(facts.isEmpty ? 'No se pudo leer la foto' : null);
        }
      } on Object catch (error) {
        debugPrint('No se supo de la foto del teléfono: $error');
      }
      await Future<void>.delayed(patience ~/ 2);
      if (gone()) return;
    }
    _stop(facts.isEmpty ? 'No se pudo leer la foto' : null);
  }

  void _reset(BikeCapture? capture) {
    _capture = capture;
    _started = _sent = false;
    wheels = null;
    problem = null;
    unclear = false;
    facts = const {};
    model = null;
    drawing = false;
    portrait = null;
  }

  /// El servidor contestó que no. Lo demás es la conexión: él sigue leyendo.
  static bool _refused(Object error) =>
      error is FunctionException || error is StateError;

  /// Lo que se ve en las fotos. Con el teléfono en un bolsillo la conexión se corta y el
  /// servidor lee igual (2026-12-28): al volver se recoge de ahí, en vez de decir que no
  /// se pudo.
  Future<BikePhotoReading> _see(
      String id, Map<String, String> form, bool Function() gone) async {
    try {
      return BikePhotoReading.parse(await gateway.read(id, 'see', form));
    } on Object catch (error) {
      if (_refused(error)) rethrow;
      debugPrint('Se cortó la lectura; se recoge del servidor: $error');
      for (var i = 0; i < 15 && !gone(); i++) {
        await Future<void>.delayed(patience);
        final set = await _lookQuietly(id);
        final status = set?['readingStatus'];
        if (set?['reading'] case final Map reading when status != 'pending') {
          return BikePhotoReading.parse(reading);
        }
        if (status == 'failed') break;
      }
      rethrow;
    }
  }

  /// La busca el servidor solo, al terminar de ver las fotos: pedirla aquí dice que ya
  /// está en eso, o parte una si no alcanzó.
  Future<BikePhotoReading?> _search(
      String id, Map<String, String> form, bool Function() gone) async {
    try {
      final answer = await gateway.read(id, 'lookup', form);
      if (answer['pending'] != true) return BikePhotoReading.parse(answer);
    } on Object catch (error) {
      if (_refused(error)) rethrow;
      debugPrint('Se cortó la búsqueda; se recoge del servidor: $error');
    }
    for (var i = 0; i < 60 && !gone(); i++) {
      await Future<void>.delayed(patience);
      final set = await _lookQuietly(id);
      switch (set?['readingStatus']) {
        case 'done' when set?['reading'] is Map:
          return BikePhotoReading.parse(set!['reading'] as Map);
        case 'failed':
          return null;
      }
    }
    return null;
  }

  Future<Map<String, dynamic>?> _lookQuietly(String id) async {
    try {
      return await gateway.look(id);
    } on Object catch (error) {
      debugPrint('No se supo del juego de fotos: $error');
      return null;
    }
  }

  /// La imagen la pide el servidor apenas la foto sirve; aquí se espera para
  /// mostrarla. Si no sale o no hay saldo, no se avisa: la bici queda con su
  /// dibujo y el servidor sigue intentando.
  Future<void> _followPortrait(String id, bool Function() gone) async {
    asking:
    for (var i = 0; i < 75; i++) {
      try {
        final set = await gateway.look(id);
        if (gone()) return;
        final path = set?['portraitPath'];
        switch (set?['portraitStatus']) {
          case 'done' when path is String:
            drawing = false;
            portrait = gateway.portrait(path);
            _tell();
            return _placed();
          case 'queued' || 'making':
            if (!drawing) {
              drawing = true;
              _tell();
            }
          default:
            break asking;
        }
      } on Object catch (error) {
        debugPrint('No se supo de la imagen de la bici: $error');
        if (gone()) return;
      }
      await Future<void>.delayed(patience);
      if (gone()) return;
    }
    drawing = false;
    _tell();
  }

  /// El servidor junta la imagen con su bici apenas están las dos.
  void _placed() {
    final bike = _bikeId;
    if (bike == null || portrait == null) return;
    portraits.value = (bike, (portraits.value?.$2 ?? 0) + 1);
  }

  /// Sólo lo que escribió una persona: lo que puso la foto no es evidencia de sí
  /// mismo.
  Map<String, String> _written(Map<String, String> form) => {
        for (final field in PhotoField.values)
          if (form[field.code]?.trim() case final value?
              when value.isNotEmpty && value != _put[field])
            field.code: value
      };

  void _take(BikePhotoReading reading, Map<String, String> Function() form,
      bool Function(BikePhotoFact fact) fill) {
    facts = {for (final fact in reading.values) fact.field: fact};
    model = reading.model;
    if (_closed) return;
    for (final fact in reading.values) {
      if (canFill(fact, form()) && fill(fact)) _put[fact.field] = fact.value;
    }
  }

  /// La bici se guardó. Si las fotos todavía van en camino, quedan con ella al
  /// llegar.
  Future<void> attach(String bikeId) async {
    _bikeId = bikeId;
    final id = _setId;
    if (id == null || !_started) return;
    try {
      await gateway.attach(id, bikeId);
      _placed();
    } on Object catch (error) {
      debugPrint('Las fotos no quedaron con su bici: $error');
    }
  }

  void forget() {
    _turn++;
    _setId = null;
    _reset(null);
    _go(BikeIntakeStep.idle);
  }

  void _go(BikeIntakeStep next) {
    step = next;
    _tell();
  }

  void _stop(String? why) {
    problem = why;
    _go(BikeIntakeStep.done);
  }

  void _tell() {
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}

/// Deja las fotos listas para mandar: derechas, sin datos del teléfono ni del
/// lugar, la completa a 1600 y recortes a tamaño real de donde van las letras. Al
/// achicar la completa se pierde justo lo que dice el modelo.
Future<BikePhotoFiles> bikePhotoFiles(BikeCapture capture) async {
  final wheels = await wheelsInPhoto(capture.full);
  final jpegs = <String, Future<Uint8List>>{};
  // Comprimir va aparte y varias a la vez; dibujar los recortes, de a uno.
  Future<void> add(String name, ui.Image photo, ui.Rect from, int side) async {
    final cut = await _cut(photo, from, side);
    jpegs[name] = compute(_jpeg, cut);
  }

  final full = await _open(capture.full);
  try {
    final size = ui.Size(full.width.toDouble(), full.height.toDouble());
    await add('full', full, ui.Offset.zero & size, 1600);
    if (size.longestSide > 1900) {
      for (final (i, zoom) in bikeCloseUps(wheels, size).indexed) {
        await add('zoom-${i + 1}', full, zoom, 1200);
      }
    }
  } finally {
    full.dispose();
  }
  for (final shot in const [BikeShot.drivetrain, BikeShot.cockpit]) {
    final bytes = capture.photos[shot];
    if (bytes == null) continue;
    final photo = await _open(bytes);
    try {
      final size = ui.Size(photo.width.toDouble(), photo.height.toDouble());
      // Lo más grande que mira el lector: lo que se busca son letras de pocos
      // milímetros en una manilla o en el cambio.
      await add(shot.file, photo, ui.Offset.zero & size, 2200);
    } finally {
      photo.dispose();
    }
  }
  final names = jpegs.keys.toList();
  final ready = await Future.wait(jpegs.values);
  return (jpegs: Map.fromIterables(names, ready), wheels: wheels);
}

/// Dónde se lee una bici de lado: el cuadro, el piñón, los platos, la horquilla y
/// el manubrio. Sin ruedas a la vista, la foto en cinco partes.
List<ui.Rect> bikeCloseUps(WheelPair? wheels, ui.Size size) {
  final page = ui.Offset.zero & size;
  ui.Rect box(double x, double y, double w, double h) =>
      ui.Rect.fromCenter(center: ui.Offset(x, y), width: w, height: h)
          .intersect(page);
  final w = size.width, h = size.height;
  if (wheels == null) {
    return [
      box(w * .5, h * .5, w * .5, h * .5),
      for (final y in const [.29, .71])
        for (final x in const [.27, .73]) box(w * x, h * y, w * .54, h * .54),
    ];
  }
  final r = wheels.radius * w, span = wheels.span * w;
  final ax = wheels.left.x * w, ay = wheels.left.y * w;
  final bx = wheels.right.x * w, by = wheels.right.y * w;
  final mx = (ax + bx) / 2, my = (ay + by) / 2;
  return [
    box(mx, my - r * .75, span * .95, r * 1.9),
    box(ax + r * .15, ay + r * .1, r * 1.7, r * 1.7),
    box(mx - span * .03, my + r * .15, r * 1.7, r * 1.4),
    box(bx - r * .15, by - r * .6, r * 1.7, r * 2.1),
    box(bx - r * .7, by - r * 1.95, r * 2.1, r * 1.5),
  ];
}

Future<ui.Image> _open(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

/// Un pedazo de la foto. Lo dibuja el teléfono, que es rápido.
Future<(Uint8List, int, int)> _cut(
    ui.Image photo, ui.Rect from, int side) async {
  final k = math.min(1.0, side / from.longestSide);
  final w = math.max(1, (from.width * k).round());
  final h = math.max(1, (from.height * k).round());
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder)
    ..drawColor(const ui.Color(0xFFFFFFFF), ui.BlendMode.src)
    ..drawImageRect(
        photo,
        from,
        ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
        ui.Paint()..filterQuality = ui.FilterQuality.medium);
  final picture = recorder.endRecording();
  final cut = await picture.toImage(w, h);
  picture.dispose();
  try {
    return ((await cut.toByteData())!.buffer.asUint8List(), w, h);
  } finally {
    cut.dispose();
  }
}

Uint8List _jpeg((Uint8List, int, int) cut) => img.encodeJpg(
    img.Image.fromBytes(
        width: cut.$2, height: cut.$3, bytes: cut.$1.buffer, numChannels: 4),
    quality: 88);
