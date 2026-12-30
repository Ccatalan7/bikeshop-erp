import 'package:timezone/data/latest.dart' as world;

bool _isReady = false;

/// La tabla viene con la app.
void prepareNow() {
  if (_isReady) return;
  world.initializeTimeZones();
  _isReady = true;
}

Future<void> load() async => prepareNow();
