// La cámara guiada sola, sin sesión: para verla en un Android simulado. Guarda lo que
// se mandaría a mirar y contesta lejos, otra cosa y la pieza, tres veces cada una.
// También dice con qué ruta la abrieron y, con --dart-define=AVISOS=true, deja su
// dirección de avisos en un archivo: con ella en `user_fcm_tokens` y un vínculo, el
// servidor real le manda la tarea y se prueba `PhoneHandoffReceiver.kt` de punta a punta.
//   flutter build apk --debug --target-platform android-arm64 -t tool/camera_bench/main.dart
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:vinabike_erp/firebase_options.dart';
import 'package:vinabike_erp/modules/bikeshop/pages/bike_guided_camera_page.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_close_up.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_intake_photos.dart';
import 'package:vinabike_erp/shared/services/deep_link_handler.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final links = DeepLinkHandler.instance;
  links.routeLinks.listen((route) => debugPrint('BANCO ruta $route'));
  links.initialize();
  if (const bool.fromEnvironment('AVISOS')) _address();
  runApp(MaterialApp(
      theme: AppTheme.resolve(
          preset: AppearancePresets.all.first, brightness: Brightness.light),
      home: const _Bench()));
}

Future<void> _address() async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  final token = await FirebaseMessaging.instance.getToken();
  final dir = await getExternalStorageDirectory();
  await File('${dir!.path}/direccion.txt').writeAsString(token ?? '');
  debugPrint('BANCO dirección ${token == null ? 'no hay' : 'guardada'}');
}

class _Bench extends StatelessWidget {
  const _Bench();

  static var _n = 0;
  static final _seen = <String, int>{};

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: FilledButton(
            onPressed: () async {
              final got = await Navigator.of(context).push(
                  MaterialPageRoute<BikeCapture>(
                      builder: (_) =>
                          BikeGuidedCameraPage(look: (shot, jpeg) async {
                            if (jpeg == null) return null;
                            final dir = await getExternalStorageDirectory();
                            await File('${dir!.path}/mirada-${_n++}.jpg')
                                .writeAsBytes(jpeg);
                            final times =
                                _seen[shot.file] = (_seen[shot.file] ?? 0) + 1;
                            final view = times <= 3
                                ? PartView.far
                                : times <= 6
                                    ? PartView.other
                                    : PartView.part;
                            debugPrint('BANCO ${shot.file} '
                                '${jpeg.length ~/ 1024} KB → ${view.name}');
                            return view;
                          })));
              debugPrint('BANCO listo ${got?.photos.keys}');
            },
            child: const Text('Abrir'),
          ),
        ),
      );
}
