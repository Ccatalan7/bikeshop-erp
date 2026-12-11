import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/widgets/notice_width_scope.dart';

Future<Rect> _notice(WidgetTester tester, Size window) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = window;
  addTearDown(tester.view.reset);
  late BuildContext page;
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        snackBarTheme: const SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
        ),
      ),
      builder: (context, child) => NoticeWidthScope(child: child!),
      home: Scaffold(
        body: Builder(
          builder: (context) {
            page = context;
            return const SizedBox.expand();
          },
        ),
      ),
    ),
  );
  ScaffoldMessenger.of(page)
      .showSnackBar(const SnackBar(content: Text('Sección eliminada')));
  await tester.pumpAndSettle();
  return tester.getRect(
    find.ancestor(
      of: find.text('Sección eliminada'),
      matching: find.byType(Material),
    ).first,
  );
}

void main() {
  testWidgets('a notice is compact and centred on a wide window',
      (tester) async {
    final notice = await _notice(tester, const Size(1600, 900));
    expect(notice.width, NoticeWidthScope.width);
    expect(notice.center.dx, moreOrLessEquals(800, epsilon: 1));
  });

  testWidgets('a notice keeps the width of a phone', (tester) async {
    final notice = await _notice(tester, const Size(390, 844));
    expect(notice.width, greaterThan(340));
    expect(notice.left, greaterThan(0));
    expect(notice.right, lessThan(390));
  });
}
