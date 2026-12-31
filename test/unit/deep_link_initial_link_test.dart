import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/services/deep_link_handler.dart';

/// macOS hands the launch link back on every query and a hot restart runs
/// the handler again in the same process: the app jumped to the last shared
/// supplier on every restart (2026-09-03). A launch link is acted on once per
/// process.
void main() {
  final link = Uri.parse(
      'vinabike://app/open?route=/purchases/suppliers/f910b968-de7e-4c26-a0a2-866d13613ab4');

  test('the same process does not act on the same launch link twice', () {
    final marker = deepLinkInitialLinkMarker(4242, link);
    expect(
      deepLinkInitialLinkAlreadyConsumed(
          storedMarker: marker, processId: 4242, uri: link),
      isTrue,
    );
  });

  test('a cold start (new process) honours the link again', () {
    final marker = deepLinkInitialLinkMarker(4242, link);
    expect(
      deepLinkInitialLinkAlreadyConsumed(
          storedMarker: marker, processId: 4243, uri: link),
      isFalse,
    );
  });

  test('el de la contraseña se atiende una vez, también en otro proceso', () {
    // Android reabre con él la app que cerró: si no, cada vuelta desde
    // recientes diría de nuevo que ya no sirve.
    final reset = Uri.parse('vinabike://app/reset-password?code=uno');
    final marker = deepLinkInitialLinkMarker(4242, reset);
    bool attended(Uri link) => deepLinkInitialLinkAlreadyConsumed(
        storedMarker: marker, processId: 4243, uri: link);
    expect(attended(reset), isTrue);
    expect(
        attended(Uri.parse('vinabike://app/reset-password?code=dos')), isFalse);
  });

  test('a different link in the same process is honoured', () {
    final marker = deepLinkInitialLinkMarker(4242, link);
    expect(
      deepLinkInitialLinkAlreadyConsumed(
        storedMarker: marker,
        processId: 4242,
        uri: Uri.parse('vinabike://mail/oauth?provider=gmail&oauth_code=x'),
      ),
      isFalse,
    );
    expect(
      deepLinkInitialLinkAlreadyConsumed(
          storedMarker: null, processId: 4242, uri: link),
      isFalse,
    );
  });

  test('initialize consults the marker before acting on the launch link', () {
    final source =
        File('lib/shared/services/deep_link_handler.dart').readAsStringSync();
    final guard =
        source.indexOf('if (await _consumeInitialLinkOnce(initialUri))');
    final handle = source.indexOf('_handleDeepLink(initialUri);');
    expect(guard, greaterThan(-1));
    expect(handle, greaterThan(guard));
    expect(source, contains('deepLinkInitialLinkMarker(io.pid, uri)'));
    expect(source, contains('if (kIsWeb) return true;'),
        reason: 'the process id does not exist on the web build');
  });

  test('Flutter no sigue los enlaces de Android por su cuenta', () {
    // Lo hace desde la 3.27 si no se le dice que no, y con otra regla: al volver
    // a la app desde recientes después de entrar por un aviso, abría «/open»,
    // que no existe (2026-12-30).
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    final main = RegExp(
      r'<activity\s+android:name="\.MainActivity".*?</activity>',
      dotAll: true,
    ).firstMatch(manifest)!.group(0)!;
    expect(
      main,
      matches(RegExp(
          r'android:name="flutter_deeplinking_enabled"\s+android:value="false"')),
    );
  });
}
