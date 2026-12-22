import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../../shared/services/image_service.dart';
import '../services/bike_photo_analysis.dart';
import '../services/bike_photo_studio.dart';

typedef EvidenceReader = Future<BikePhotoReading> Function(
    Uint8List, Map<String, String>);

/// Held by the editor, not by a tab. A result belongs to one photo, one
/// draft and one generation. Saving never waits for the remote reader.
class BikePhotoSession {
  BikePhotoSession(
      {this.read = BikePhotoReading.analyze,
      this.choose,
      this.prepare = prepareForReading,
      this.frame = frameOriginal});

  /// Apagado: el ingreso no pide foto, y la de «Notas y fotos» se adjunta sin
  /// leerla. El dueño quiere que la foto se convierta en una imagen de catálogo
  /// (2026-12-21: con la foto cruda la lista «se va a ver muy desordenado»), y
  /// ni esa conversión ni la lectura están publicadas. Se enciende con ellas.
  static bool enabled = false;

  final Future<Uint8List> Function(Uint8List) prepare;
  final Future<StudioPhoto> Function(Uint8List) frame;
  final Future<Uint8List?> Function(bool camera)? choose;
  final EvidenceReader read;
  final revision = PhotoRevision();
  bool preparing = false, reading = false;
  String? status;
  Uint8List? photo;
  bool removed = false;
  List<BikePhotoFact> facts = const [];
  final applied = <PhotoField>{};
  final observations = <String, String>{};
  void edited(PhotoField field) {
    revision.edited(field.name);
    applied.remove(field);
    observations.remove(field.name);
  }

  void finishReading() {
    if (!reading) return;
    revision.start({});
    reading = false;
    status = 'Foto lista';
  }

  void invalidate({bool reset = true}) {
    if (reset) observations.clear();
    revision.start({});
    facts = const [];
    applied.clear();
    photo = null;
    preparing = false;
    reading = false;
    status = null;
  }

  Future<void> pick({
    required bool camera,
    required VoidCallback refresh,
    required bool Function() current,
    required Map<String, String> Function() contextFacts,
    required void Function(Uint8List) attach,
    required bool Function(BikePhotoFact) accept,
  }) async {
    if (preparing) return;
    final picking = revision.generation;
    preparing = true;
    refresh();
    try {
      final Uint8List? bytes;
      if (choose != null) {
        bytes = await choose!(camera);
      } else if (camera) {
        final file = await ImagePicker().pickImage(
            source: ImageSource.camera,
            preferredCameraDevice: CameraDevice.rear,
            maxWidth: 2400,
            maxHeight: 2400,
            imageQuality: 96);
        bytes = await file?.readAsBytes();
      } else {
        bytes = (await ImageService.pickImage())?.bytes;
      }
      if (bytes == null || !current() || picking != revision.generation) return;
      await ingest(bytes,
          refresh: refresh,
          current: current,
          contextFacts: contextFacts,
          attach: attach,
          accept: accept);
    } on Exception {
      if (current() && picking == revision.generation) {
        status = 'No se pudo abrir la foto';
      }
    } finally {
      if (picking == revision.generation) {
        preparing = false;
        if (current()) refresh();
      }
    }
  }

  Future<void> ingest(
    Uint8List bytes, {
    required VoidCallback refresh,
    required bool Function() current,
    required Map<String, String> Function() contextFacts,
    required void Function(Uint8List) attach,
    required bool Function(BikePhotoFact) accept,
  }) async {
    invalidate(reset: false);
    preparing = true;
    final version = revision.generation;
    bool active() => current() && version == revision.generation;
    refresh();
    try {
      final clean = await prepare(bytes);
      if (!active()) return;
      final context = contextFacts();
      for (final key in context.keys) {
        if (context[key]!.trim().isNotEmpty) revision.edited(key);
      }
      reading = enabled;
      refresh();
      // Start both tasks together. A failed reader must never lose the photo.
      final remote = enabled
          ? Future.sync(() => read(clean, context))
              .then<BikePhotoReading?>((r) => r, onError: (_) => null)
          : Future<BikePhotoReading?>.value();
      final result = await frame(clean);
      if (!active()) return;
      photo = result.jpeg;
      removed = result.removed;
      attach(result.jpeg);
      preparing = false;
      refresh();
      final answer = await remote;
      if (!active()) return;
      reading = false;
      if (!enabled) {
        status = 'Foto lista';
      } else if (answer == null) {
        status = 'Foto lista · Análisis no disponible';
      } else if (!answer.clear) {
        status = 'Foto poco clara';
      } else {
        facts = answer.values;
        for (final fact in facts) {
          if (fact.automatic && canFill(fact, contextFacts()) && accept(fact)) {
            applied.add(fact.field);
          }
        }
        status = facts.isEmpty ? 'Sin datos visibles' : 'Lectura de la foto';
      }
      refresh();
    } on Object {
      if (active()) {
        preparing = false;
        reading = false;
        status = 'Foto poco clara';
        refresh();
      }
    }
  }

  bool canFill(BikePhotoFact fact, Map<String, String> context) {
    if (applied.contains(fact.field) ||
        !revision.canFill(fact.field.name, context)) {
      return false;
    }
    if (fact.field == PhotoField.model) {
      final brand =
          facts.where((x) => x.field == PhotoField.brand).firstOrNull?.value;
      final actual = context['brand']?.trim().toLowerCase();
      if (actual == null ||
          actual.isEmpty ||
          brand != null && actual != brand.toLowerCase()) {
        return false;
      }
    }
    if (fact.field == PhotoField.brand &&
        (context['model'] ?? '').trim().isNotEmpty) {
      return false;
    }
    return true;
  }
}

class BikePhotoCapture extends StatelessWidget {
  const BikePhotoCapture(
      {super.key,
      required this.session,
      required this.pick,
      required this.contextFacts,
      required this.accept,
      required this.disabled,
      this.remove,
      this.showPreview = true});
  final BikePhotoSession session;
  final void Function(bool camera) pick;
  final Map<String, String> contextFacts;
  final void Function(BikePhotoFact) accept;
  final bool disabled, showPreview;
  final VoidCallback? remove;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final canCamera = kIsWeb ||
        [TargetPlatform.android, TargetPlatform.iOS]
            .contains(defaultTargetPlatform);
    final blocked = disabled || session.preparing;
    final style = OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48), visualDensity: VisualDensity.standard);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 8, runSpacing: 6, children: [
        if (canCamera)
          OutlinedButton.icon(
              style: style,
              onPressed: blocked ? null : () => pick(true),
              icon: const Icon(Icons.photo_camera_outlined),
              label: const Text('Tomar foto')),
        OutlinedButton.icon(
            style: style,
            onPressed: blocked ? null : () => pick(false),
            icon: const Icon(Icons.add_photo_alternate_outlined),
            label: const Text('Agregar foto')),
        if (remove != null)
          IconButton(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            tooltip: 'Quitar última foto',
            icon: const Icon(Icons.delete_outline),
            onPressed: blocked ? null : remove,
          ),
      ]),
      const SizedBox(height: 6),
      Text(
          'Opcional · Bici completa, lado de la transmisión · Fondo liso · Análisis con GPT',
          style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant)),
      if (session.photo case final bytes? when showPreview)
        Padding(
            padding: const EdgeInsets.only(top: 8),
            child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 210),
                child: Image.memory(bytes,
                    fit: BoxFit.contain, semanticLabel: 'Foto de la bici'))),
      if (session.photo != null && !session.removed)
        const Text('Fondo original · Revisa la foto'),
      if (session.reading || session.preparing) ...[
        const SizedBox(height: 8),
        const LinearProgressIndicator(),
        Text(session.preparing ? 'Preparando foto' : 'Leyendo la foto…')
      ],
      if (session.status case final message?)
        Semantics(
            liveRegion: true,
            child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(message,
                    style: Theme.of(context).textTheme.titleSmall))),
      for (final fact in session.facts)
        Row(children: [
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text('${fact.field.label} · ${fact.display}',
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(
                    [
                      fact.automatic ? 'Certeza alta' : 'Certeza baja',
                      if (!session.applied.contains(fact.field) &&
                          contextFacts[fact.field.name]?.isNotEmpty == true)
                        'Dato conservado',
                      if (fact.evidence.isNotEmpty) fact.evidence
                    ].join(' · '),
                    style:
                        TextStyle(fontSize: 12, color: colors.onSurfaceVariant))
              ])),
          if (session.canFill(fact, contextFacts))
            TextButton(
                style: TextButton.styleFrom(
                    minimumSize: const Size.square(48),
                    visualDensity: VisualDensity.standard),
                onPressed: disabled ? null : () => accept(fact),
                child: Text('Usar', semanticsLabel: 'Usar ${fact.field.label}'))
          else if (session.applied.contains(fact.field))
            Padding(
                padding: const EdgeInsets.all(10),
                child: Icon(Icons.check,
                    color: colors.primary, semanticLabel: 'Aplicado')),
        ]),
      if (session.facts.isNotEmpty &&
          !session.facts.any((f) => f.field == PhotoField.years))
        const Text('Año no visible'),
    ]);
  }
}
