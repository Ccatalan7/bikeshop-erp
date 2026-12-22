import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../../shared/services/image_service.dart';
import '../services/bike_photo_studio.dart';

/// Una foto que alguien quiere dejar en la ficha tal como es. La que se saca al
/// ingresar la bici va por otro lado (`bike_intake_photos.dart`): llena los datos
/// y se vuelve imagen de catálogo.
class BikePhotoSession {
  BikePhotoSession(
      {this.choose,
      this.prepare = prepareForReading,
      this.frame = frameOriginal});

  final Future<Uint8List> Function(Uint8List) prepare;
  final Future<StudioPhoto> Function(Uint8List) frame;
  final Future<Uint8List?> Function(bool camera)? choose;
  int _generation = 0;
  bool preparing = false;
  String? status;
  Uint8List? photo;
  bool removed = false;

  void invalidate() {
    _generation++;
    photo = null;
    preparing = false;
    status = null;
  }

  Future<void> pick({
    required bool camera,
    required VoidCallback refresh,
    required bool Function() current,
    required void Function(Uint8List) attach,
  }) async {
    if (preparing) return;
    final picking = _generation;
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
      if (bytes == null || !current() || picking != _generation) return;
      await ingest(bytes, refresh: refresh, current: current, attach: attach);
    } on Exception {
      if (current() && picking == _generation) {
        status = 'No se pudo abrir la foto';
      }
    } finally {
      if (picking == _generation) {
        preparing = false;
        if (current()) refresh();
      }
    }
  }

  Future<void> ingest(
    Uint8List bytes, {
    required VoidCallback refresh,
    required bool Function() current,
    required void Function(Uint8List) attach,
  }) async {
    invalidate();
    preparing = true;
    final version = _generation;
    bool active() => current() && version == _generation;
    refresh();
    try {
      final result = await frame(await prepare(bytes));
      if (!active()) return;
      photo = result.jpeg;
      removed = result.removed;
      status = 'Foto lista';
      attach(result.jpeg);
    } on Object {
      if (active()) status = 'No se pudo abrir la foto';
    } finally {
      if (active()) {
        preparing = false;
        refresh();
      }
    }
  }
}

class BikePhotoCapture extends StatelessWidget {
  const BikePhotoCapture(
      {super.key,
      required this.session,
      required this.pick,
      required this.disabled,
      this.remove});
  final BikePhotoSession session;
  final void Function(bool camera) pick;
  final bool disabled;
  final VoidCallback? remove;

  @override
  Widget build(BuildContext context) {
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
      if (session.photo != null && !session.removed)
        const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text('Fondo original · Revisa la foto')),
      if (session.preparing) ...[
        const SizedBox(height: 8),
        const LinearProgressIndicator(),
        const Text('Preparando foto')
      ],
      if (session.status case final message?)
        Semantics(
            liveRegion: true,
            child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(message,
                    style: Theme.of(context).textTheme.titleSmall))),
    ]);
  }
}
