import 'notices_browser.dart';

class PlatformNoticesBrowser implements NoticesBrowser {
  @override
  bool get supported => false;

  @override
  bool get onHomeScreen => false;

  @override
  bool get needsIcon => false;

  @override
  ShareSpot get shareSpot => ShareSpot.bottom;

  @override
  String get origin => '';

  @override
  NoticesPermission get permission => NoticesPermission.denied;

  @override
  Future<NoticesPermission> ask() async => NoticesPermission.denied;

  @override
  Future<BrowserAddress?> current() async => null;

  @override
  Future<BrowserAddress> subscribe(String publicKey) =>
      throw UnsupportedError('Sin navegador');

  @override
  Future<void> unsubscribe() async {}

  @override
  Future<void> takeAway([String? tag]) async {}

  @override
  void onOpened(void Function(String route) open) {}
}
