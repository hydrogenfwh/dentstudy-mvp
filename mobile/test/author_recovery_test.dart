import 'dart:convert';
import 'package:dentstudy/app/shared.dart' as app;
import 'package:dentstudy/features/profile/author_records_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('author directory filters locally and displays only reset status',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    app.store
      ..prefs = await SharedPreferences.getInstance()
      ..userId = 'mock-admin'
      ..token = 'mock-session'
      ..baseUrl = 'https://mock.invalid';
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 820);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var loads = 0;
    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(
          theme: ThemeData.dark(),
          home: const AuthorRecordsPage(kind: AuthorRecordKind.users)));
      await tester.pumpAndSettle();
      final query = find.byType(TextField);
      expect(find.text('等待用户设置新密码'), findsOneWidget);
      await tester.enterText(query, 'TWO@EXAMPLE');
      await tester.pumpAndSettle();
      expect(find.text('密码已重置'), findsOneWidget);
      expect(find.text('等待用户设置新密码'), findsNothing);
      await tester.enterText(query, '同学丙');
      await tester.pumpAndSettle();
      expect(find.text('重置链接已过期'), findsOneWidget);
      expect(find.text('密码已重置'), findsNothing);
      await tester.enterText(query, 'unknown-user');
      await tester.pumpAndSettle();
      expect(find.textContaining('没有匹配结果'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(find.text('等待用户设置新密码'), findsOneWidget);
      expect(loads, 1);
      expect(tester.takeException(), isNull);
    }, () => MockClient((request) async {
          expect(request.method, 'GET');
          expect(request.url.path, '/v1/admin/users');
          loads++;
          return http.Response.bytes(
              utf8.encode(jsonEncode({
                'users': [
                  for (var u in [
                    ['one', '同学甲', 'pending'],
                    ['two', '同学乙', 'completed'],
                    ['three', '同学丙', 'expired'],
                    ['four', '同学丁', null]
                  ])
                    {
                      'nickname': u[1],
                      'email': '${u[0]}@example.test',
                      'passwordResetStatus': u[2]
                    }
                ]
              })),
              200);
        }));
  });
}
