import 'dart:async';

import 'package:app_links_platform_interface/app_links_platform_interface.dart';

/// Corre antes de cada archivo de prueba.
///
/// `Supabase.initialize` escucha los enlaces que abren la app, y en una prueba
/// ese plugin no existe. Su `MissingPluginException` llega después y cae en la
/// prueba que esté corriendo en ese momento: pasaba sola y fallaba en la
/// corrida junta. El 2026-12-16 tumbó una revisión de la 1.0.119 con un cambio
/// que no la tocaba. Acá nunca llega un enlace.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  AppLinksPlatform.instance = _NoLinks();
  await testMain();
}

class _NoLinks extends AppLinksPlatform {
  @override
  Future<Uri?> getInitialLink() async => null;

  @override
  Future<String?> getInitialLinkString() async => null;

  @override
  Future<Uri?> getLatestLink() async => null;

  @override
  Future<String?> getLatestLinkString() async => null;

  @override
  Stream<String> get stringLinkStream => const Stream.empty();

  @override
  Stream<Uri> get uriLinkStream => const Stream.empty();
}
