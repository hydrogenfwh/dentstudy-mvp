import 'package:dentstudy/app/language_state.dart';
import 'package:dentstudy/app/shared.dart' as app;
import 'package:dentstudy/app/theme_surfaces.dart';
import 'package:dentstudy/features/profile/settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    app.store
      ..prefs = await SharedPreferences.getInstance()
      ..userId = 'guest'
      ..baseUrl = ''
      ..token = ''
      ..questions = []
      ..glassEnabled = false
      ..themeMode = ThemeMode.dark
      ..themeColorKey = 'teal'
      ..xiaochiEnabled = false
      ..companionAppearance = 'dafeiyu';
  });
  tearDown(() => setAppLanguage('zh'));

  for (final english in [false, true]) {
    testWidgets(
        'dark narrow settings keep aligned controls and defer image help (${english ? "en" : "zh"})',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 680);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final code = english ? 'en' : 'zh';
      setAppLanguage(code);
      app.store.languageCode = code;
      await tester.pumpWidget(MaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(english ? 1.6 : 1)),
              child: child!),
          home: const SettingsPage()));
      await tester.pumpAndSettle();
      const appearance = ValueKey('companion-appearance-setting');
      final toggle = find
          .textContaining(english ? 'Dafeiyu · Study companion' : '大肥鱼 · 备考搭子');
      final picker = find.text(tr('选择背景图片'));
      final note = find
          .textContaining(english ? 'Saved on this device only' : '仅保存在本设备');
      expect(find.byKey(appearance), findsNothing);
      expect(find.text(tr('自定义图片背景')), findsNothing);
      expect(note, findsNothing);

      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f.hitTestable());
        await tester.pumpAndSettle();
      }

      await tap(toggle);
      expect(app.store.xiaochiEnabled, isTrue);
      expect(app.store.canChatWithCompanion, isFalse);
      expect(tester.getTopLeft(find.byKey(appearance)).dx,
          closeTo(tester.getTopLeft(toggle).dx, 1));
      const first = ValueKey('companion-dafeiyu');
      const second = ValueKey('companion-xiaochi');
      expect(tester.getSize(find.byKey(first)),
          tester.getSize(find.byKey(second)));
      await tap(find.byKey(second));
      expect(app.store.companionName, '小齿');
      expect(app.store.prefs.getString('companionAppearance:guest'), 'xiaochi');
      await tap(find
          .textContaining(english ? 'Xiaochi · Study companion' : '小齿 · 备考搭子'));
      expect(find.byKey(appearance), findsNothing);

      final glass = find.text(tr('玻璃质感'));
      final colors = find.text(tr('选择主题，或自由搭配主色与淡背景。'));
      expect(tester.getTopLeft(glass).dy,
          greaterThan(tester.getTopLeft(find.text(tr('深色'))).dy));
      expect(
          tester.getTopLeft(glass).dy, lessThan(tester.getTopLeft(colors).dy));
      final surface = tester.widget<StudySurface>(
          find.byKey(const ValueKey('custom-background-panel')));
      expect(ThemeData.estimateBrightnessForColor(surface.color!),
          Brightness.dark);

      await tap(picker);
      expect(note, findsOneWidget);
      expect(find.byType(AlertDialog), findsOneWidget);
      await tap(find.text(tr('取消')));
      expect(note, findsNothing);
      expect(app.store.hasCustomBackground, isFalse);
      expect(tester.takeException(), isNull);
    });
  }
}
