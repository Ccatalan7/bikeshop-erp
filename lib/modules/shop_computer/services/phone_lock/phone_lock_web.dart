import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'package:web/web.dart' as web;

import '../../../../shared/services/device_identity.dart';
import '../../models/shop_computer.dart';
import 'phone_lock.dart';

/// El ERP en el navegador del teléfono: una passkey, según WebAuthn
/// (https://www.w3.org/TR/webauthn-3/). La guarda el teléfono y vale sólo en este sitio.
class PlatformPhoneLock implements PhoneLock {
  static String _stored(String userId) => 'shop_phone_key_$userId';

  @override
  Future<PhoneLockKind?> kind() async {
    if (!DeviceIdentity.isPhone ||
        !(web.window as JSObject).has('PublicKeyCredential')) {
      return null;
    }
    final able = await web.PublicKeyCredential
            .isUserVerifyingPlatformAuthenticatorAvailable()
        .toDart;
    if (!able.toDart) return null;
    if (defaultTargetPlatform == TargetPlatform.android) {
      return PhoneLockKind.finger;
    }
    // Un iPhone no dice cuál tiene. Los de botón, que son los de Touch ID, tienen la
    // pantalla de 16:9; los de Face ID, más alta.
    final screen = web.window.screen;
    final long = max(screen.width, screen.height);
    final short = min(screen.width, screen.height);
    return short > 0 && long / short < 1.9
        ? PhoneLockKind.touch
        : PhoneLockKind.face;
  }

  @override
  Future<bool> knows(PhoneSignIn asked, String userId) async {
    final id = (await SharedPreferences.getInstance()).getString(
      _stored(userId),
    );
    return id != null &&
        asked.keys.any((key) => key.kind == 'passkey' && key.id == id);
  }

  @override
  Future<Map<String, String>> sign(PhoneSignIn asked, int number,
      {required String userId, required bool activate}) async {
    // Nada se espera antes de llamar al navegador: ver [PhoneLock.sign].
    try {
      if (!activate) return await _confirm(asked, userId);
      try {
        return await _create(asked, userId);
      } catch (error) {
        // Ya tenía una de antes, guardada en su nube: es la misma persona.
        if (_name(error) != 'InvalidStateError') rethrow;
        return await _confirm(asked, userId);
      }
    } on PhoneLockException {
      rethrow;
    } catch (error) {
      throw PhoneLockException(switch (_name(error)) {
        'NotAllowedError' || 'AbortError' => PhoneLockTrouble.cancelled,
        _ => PhoneLockTrouble.failed,
      });
    }
  }

  Future<Map<String, String>> _create(PhoneSignIn asked, String userId) async {
    final credential = await web.window.navigator.credentials
        .create(web.CredentialCreationOptions(
          publicKey: web.PublicKeyCredentialCreationOptions(
            rp: web.PublicKeyCredentialRpEntity(name: 'Viñabike'),
            user: web.PublicKeyCredentialUserEntity(
              id: Uuid.parseAsByteList(userId).toJS,
              name: asked.name,
              displayName: asked.name,
            ),
            challenge: _bytes(asked.challenge).toJS,
            pubKeyCredParams: [
              // ES256: la única que sabe comprobar la función.
              web.PublicKeyCredentialParameters(type: 'public-key', alg: -7),
            ].toJS,
            excludeCredentials: _known(asked),
            authenticatorSelection: web.AuthenticatorSelectionCriteria(
              authenticatorAttachment: 'platform',
              residentKey: 'preferred',
              userVerification: 'required',
            ),
            attestation: 'none',
            timeout: 60000,
          ),
        ))
        .toDart as web.PublicKeyCredential?;
    final answer =
        credential?.response as web.AuthenticatorAttestationResponse?;
    final publicKey = answer?.getPublicKey();
    if (credential == null || answer == null || publicKey == null) {
      throw const PhoneLockException(PhoneLockTrouble.failed);
    }
    final id = _text(credential.rawId);
    await _keep(userId, id);
    return {
      'kind': 'passkey_new',
      'credential_id': id,
      'client_data': _text(answer.clientDataJSON),
      'authenticator_data': _text(answer.getAuthenticatorData()),
      'public_key': _text(publicKey),
    };
  }

  Future<Map<String, String>> _confirm(PhoneSignIn asked, String userId) async {
    final credential = await web.window.navigator.credentials
        .get(web.CredentialRequestOptions(
          publicKey: web.PublicKeyCredentialRequestOptions(
            challenge: _bytes(asked.challenge).toJS,
            allowCredentials: _known(asked),
            userVerification: 'required',
            timeout: 60000,
          ),
        ))
        .toDart as web.PublicKeyCredential?;
    final answer = credential?.response as web.AuthenticatorAssertionResponse?;
    if (credential == null || answer == null) {
      throw const PhoneLockException(PhoneLockTrouble.failed);
    }
    final id = _text(credential.rawId);
    await _keep(userId, id);
    return {
      'kind': 'passkey',
      'credential_id': id,
      'client_data': _text(answer.clientDataJSON),
      'authenticator_data': _text(answer.authenticatorData),
      'signature': _text(answer.signature),
    };
  }

  /// Las de esa persona. `internal`: la de este teléfono, sin ofrecer las de otro.
  static JSArray<web.PublicKeyCredentialDescriptor> _known(PhoneSignIn asked) =>
      [
        for (final key in asked.keys)
          if (key.kind == 'passkey')
            web.PublicKeyCredentialDescriptor(
              type: 'public-key',
              id: _bytes(key.id).toJS,
              transports: ['internal'.toJS].toJS,
            ),
      ].toJS;

  static Future<void> _keep(String userId, String id) async =>
      (await SharedPreferences.getInstance()).setString(_stored(userId), id);

  static String _name(Object error) {
    try {
      return (error as JSObject).getProperty<JSString?>('name'.toJS)?.toDart ??
          '';
    } catch (_) {
      return '';
    }
  }

  static String _text(JSArrayBuffer buffer) =>
      base64Url.encode(buffer.toDart.asUint8List()).replaceAll('=', '');

  static Uint8List _bytes(String text) =>
      base64Url.decode(base64Url.normalize(text));
}
