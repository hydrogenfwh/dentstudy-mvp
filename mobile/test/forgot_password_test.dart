import 'dart:convert';
import 'package:dentstudy/app/language_state.dart';
import 'package:dentstudy/app/shared.dart' as app;
import 'package:dentstudy/features/profile/profile_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    app.store
      ..prefs = await SharedPreferences.getInstance()
      ..baseUrl = 'https://mock.invalid'
      ..email = ''
      ..userId = 'guest'
      ..token = ''
      ..languageCode = 'zh';
    setAppLanguage('zh');
  });

  Future<void> open(WidgetTester tester, {bool english = false}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(340, 760);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(() => setAppLanguage('zh'));
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(),
        home: Builder(
            builder: (context) => Scaffold(
                body: TextButton(
                    onPressed: () => showAccountDialog(context),
                    child: const Text('Open'))))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    if (english) {
      await tester.tap(find.text('English'));
      await tester.pumpAndSettle();
    }
    await tester.enterText(find.byType(TextField).first, 'first@example.test');
    await tester.enterText(find.byType(TextField).last, 'unused-test-only');
    await tester.tap(find.text(english ? 'Forgot password?' : '找回密码'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'first@example.test');
  }

  Future<void> submit(
      WidgetTester tester, http.Client Function() client) async {
    final button = tester.widget<FilledButton>(find.byType(FilledButton));
    await http.runWithClient(
        () async => await Function.apply(button.onPressed!, const []), client);
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester, {bool english = false}) async {
    await tester.tap(find.text(english ? 'Back to sign in' : '返回登录'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNWidgets(2));
    expect(
        tester.widget<TextField>(find.byType(TextField).last).controller!.text,
        isEmpty);
    await tester.tap(find.text(english ? 'Cancel' : '取消'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);
  }

  testWidgets('reset requests send only the editable email and pause resend',
      (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), ' Second@EXAMPLE.test ');
    final calls = <http.Request>[];
    await submit(
        tester,
        () => MockClient((request) async {
              calls.add(request);
              return http.Response('{"ok":true}', 200);
            }));
    expect(calls.single.method, 'POST');
    expect(calls.single.url.path, '/v1/auth/forgot-password');
    expect(jsonDecode(calls.single.body), {'email': 'second@example.test'});
    expect(calls.single.headers.containsKey('Authorization'), isFalse);
    expect(find.textContaining('如该邮箱已注册'), findsOneWidget);
    expect(find.textContaining('30 分钟'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull);
    await tester.pump(const Duration(seconds: 61));
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNotNull);
    expect(app.store.token, isEmpty);
    expect(app.store.prefs.containsKey('rememberedEmail'), isFalse);
    await close(tester);
  });

  testWidgets(
      'validation and unavailable mail never announce success in English',
      (tester) async {
    await open(tester, english: true);
    await tester.enterText(find.byType(TextField), 'invalid');
    await tester.tap(find.text('Send reset email'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid email address.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'second@example.test');
    await submit(
        tester,
        () => MockClient((request) async =>
            http.Response('{"error":"private-details"}', 503)));
    expect(find.textContaining('Unable to send'), findsOneWidget);
    expect(find.textContaining('private-details'), findsNothing);
    expect(find.textContaining('DENTSTUDY'), findsNothing);
    await close(tester, english: true);
  });
}
