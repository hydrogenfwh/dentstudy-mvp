import 'package:dentstudy/app/language_state.dart';
import 'package:dentstudy/app/shared.dart' as app;
import 'package:dentstudy/features/library/lecture_shelf.dart';
import 'package:dentstudy/features/library/school_library.dart';
import 'package:dentstudy/features/library/school_library_page.dart';
import 'package:dentstudy/features/profile/policy_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() {
    app.store.glassEnabled = false;
    setAppLanguage('zh');
  });
  tearDown(() => setAppLanguage('zh'));

  for (final english in [false, true]) {
    testWidgets('all eight lecture links and the overview open ($english)',
        (tester) async {
      setAppLanguage(english ? 'en' : 'zh');
      tester.view.physicalSize = Size(english ? 320 : 390, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final opened = <String>[];
      await tester.pumpWidget(MaterialApp(
          theme: english ? ThemeData.dark() : ThemeData.light(),
          home: Scaffold(
              body: MediaQuery(
                  data: MediaQueryData(
                      textScaler: TextScaler.linear(english ? 2 : 1)),
                  child: SingleChildScrollView(
                      child: LectureShelf(onOpen: opened.add))))));
      expect(
          find.textContaining(english ? 'first 20' : '前 20 页'), findsOneWidget);
      for (final key in [
        'lectures-index',
        'lecture-anatomy',
        'lecture-pathology',
        'lecture-endo',
        'lecture-perio',
        'lecture-mucosa',
        'lecture-surgery',
        'lecture-prostho',
        'lecture-ortho',
      ]) {
        final btn = find.byKey(ValueKey(key));
        await tester.ensureVisible(btn);
        await tester.pumpAndSettle();
        await tester.tap(btn);
        await tester.pumpAndSettle();
      }
      expect(opened, [
        '/lectures/',
        '/lectures/#/anatomy',
        '/lectures/#/pathology',
        '/lectures/#/endo',
        '/lectures/#/perio',
        '/lectures/#/mucosa',
        '/lectures/#/surgery',
        '/lectures/#/prostho',
        '/lectures/#/ortho',
      ]);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('school selection shows the update status', (tester) async {
    final library = SchoolLibrary.fromJson({'schools': []});
    await tester.pumpWidget(
        MaterialApp(home: SchoolLibraryPage(loader: () async => library)));
    await tester.pumpAndSettle();
    expect(find.text('学校真题正在更新中'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('business license opens upright in a zoomable viewer',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: BusinessLicensePage()));
    expect(find.byType(InteractiveViewer), findsOneWidget);
    final viewer =
        tester.widget<InteractiveViewer>(find.byType(InteractiveViewer));
    expect(viewer.maxScale, greaterThan(1));
    final rotation = tester.widget<RotatedBox>(find.ancestor(
        of: find.byType(Image), matching: find.byType(RotatedBox)));
    expect(rotation.quarterTurns, 3);
  });
}
