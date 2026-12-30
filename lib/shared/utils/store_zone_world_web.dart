import 'package:timezone/data/latest.dart' deferred as world;

/// Aquí hay que bajarla: [load].
void prepareNow() {}

Future<void> load() async {
  await world.loadLibrary();
  world.initializeTimeZones();
}
