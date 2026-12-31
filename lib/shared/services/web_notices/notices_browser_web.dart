import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

import 'notices_browser.dart';

/// Web Push del navegador, con `web/notices-sw.js`.
class PlatformNoticesBrowser implements NoticesBrowser {
  static const _worker = '/notices-sw.js';

  @override
  bool get supported {
    final window = web.window as JSObject;
    return window.has('Notification') &&
        window.has('PushManager') &&
        (web.window.navigator as JSObject).has('serviceWorker');
  }

  @override
  bool get onHomeScreen {
    if (web.window.matchMedia('(display-mode: standalone)').matches) {
      return true;
    }
    final standalone =
        (web.window.navigator as JSObject).getProperty('standalone'.toJS);
    return standalone.dartify() == true;
  }

  @override
  bool get needsIcon =>
      defaultTargetPlatform == TargetPlatform.iOS && !onHomeScreen;

  @override
  ShareSpot get shareSpot => ShareSpot.of(web.window.navigator.userAgent);

  @override
  String get origin => web.window.location.origin;

  @override
  NoticesPermission get permission => supported
      ? _permission(web.Notification.permission)
      : NoticesPermission.denied;

  static NoticesPermission _permission(String said) => switch (said) {
        'granted' => NoticesPermission.granted,
        'denied' => NoticesPermission.denied,
        _ => NoticesPermission.ask,
      };

  @override
  Future<NoticesPermission> ask() async => _permission(
        (await web.Notification.requestPermission().toDart).toDart,
      );

  Future<web.ServiceWorkerRegistration> _registration() async {
    final workers = web.window.navigator.serviceWorker;
    await workers
        .register(_worker.toJS, web.RegistrationOptions(scope: '/'))
        .toDart;
    return workers.ready.toDart;
  }

  @override
  Future<BrowserAddress?> current() async {
    final known =
        await web.window.navigator.serviceWorker.getRegistration('/').toDart;
    if (known == null) return null;
    // Trae la versión nueva del archivo, si la hay.
    final registration = await _registration();
    return _address(await registration.pushManager.getSubscription().toDart);
  }

  @override
  Future<BrowserAddress> subscribe(String publicKey) async {
    final registration = await _registration();
    final manager = registration.pushManager;
    final options = web.PushSubscriptionOptionsInit(
      userVisibleOnly: true,
      applicationServerKey: _bytes(publicKey).toJS,
    );
    try {
      return _address(await manager.subscribe(options).toDart)!;
    } catch (_) {
      // Quedó una dirección de otra firma: se suelta y se pide de nuevo.
      final old = await manager.getSubscription().toDart;
      if (old == null) rethrow;
      await old.unsubscribe().toDart;
      return _address(await manager.subscribe(options).toDart)!;
    }
  }

  @override
  Future<void> unsubscribe() async {
    final registration =
        await web.window.navigator.serviceWorker.getRegistration('/').toDart;
    final subscription =
        await registration?.pushManager.getSubscription().toDart;
    await subscription?.unsubscribe().toDart;
  }

  @override
  Future<void> takeAway([String? tag]) async {
    if (!supported) return;
    final registration =
        await web.window.navigator.serviceWorker.getRegistration('/').toDart;
    if (registration == null) return;
    final shown = await registration
        .getNotifications(web.GetNotificationOptions(tag: tag ?? ''))
        .toDart;
    for (final notice in shown.toDart) {
      notice.close();
    }
  }

  @override
  void onOpened(void Function(String route) open) {
    if (!supported) return;
    final workers = web.window.navigator.serviceWorker;
    workers.addEventListener(
      'message',
      ((web.MessageEvent event) {
        final data = event.data.dartify();
        if (data is! Map || data['type'] != 'vinabike-notice-opened') return;
        final route = data['route'];
        if (route is String && route.startsWith('/')) open(route);
      }).toJS,
    );
    // Sin esto los mensajes esperan a que la página termine de cargar.
    workers.startMessages();
  }

  static BrowserAddress? _address(web.PushSubscription? subscription) {
    if (subscription == null) return null;
    return BrowserAddress(
      endpoint: subscription.endpoint,
      p256dh: _key(subscription, 'p256dh'),
      auth: _key(subscription, 'auth'),
    );
  }

  static String _key(web.PushSubscription subscription, String name) =>
      base64Url
          .encode(subscription.getKey(name)!.toDart.asUint8List())
          .replaceAll('=', '');

  static Uint8List _bytes(String key) =>
      base64Url.decode(base64Url.normalize(key));
}
