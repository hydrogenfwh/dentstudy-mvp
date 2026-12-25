import 'dart:convert';
import 'package:dentstudy/app/shared.dart' as app;
import 'package:dentstudy/features/profile/profile_overview.dart';
import 'package:dentstudy/features/profile/profile_page.dart';
import 'package:dentstudy/features/profile/settings_page.dart';
import 'package:dentstudy/store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  test('a local checkpoint, empty queue and confirmed sync are distinct',
      () async {
    final s = StudyStore()..prefs = await SharedPreferences.getInstance();
    String label() => progressLabel(s, english: false);
    expect(label(), contains('不会自动合并'));
    s
      ..userId = 'one'
      ..token = 'mock'
      ..baseUrl = 'https://mock.invalid'
      ..syncMessage = '已同步 · 旧账号'
      ..drafts = {
        'd': {'index': 1}
      };
    expect(label(), contains('尚未确认'));
    var failure = false;
    await http.runWithClient(() async {
      final first = s.sync();
      expect(label(), contains('正在同步'));
      await first;
      expect(label(), contains('上次同步成功'));
      expect(label(), contains('断点仅存本机'));
      s.pending = ['deferred'];
      await s.sync();
      expect(label(), contains('1 条记录待同步'));
      expect(label(), isNot(contains('成功')));
      failure = true;
      await expectLater(s.sync(), throwsA(isA<http.ClientException>()));
      expect(label(), contains('连接失败'));
      expect(label(), isNot(contains('mock.invalid')));
      expect(s.drafts['d']?['index'], 1);
      expect(s.pending, ['deferred']);
      await expectLater(s.profile(), throwsA(isA<SessionExpired>()));
      expect(label(), contains('原账号'));
      expect(s.lastSyncResult, StudySyncResult.unknown);
      await s.logout();
      expect(s.userId, 'guest');
      expect(label(), contains('仅保存在本机'));
      expect(s.drafts, isEmpty);
      expect(
          jsonDecode(s.prefs.getString('account:one')!)['drafts']['d']['index'],
          1);
    },
        () => MockClient((request) async {
              if (request.url.path == '/v1/profile')
                return http.Response('{}', 401);
              expect(request.url.path, '/v1/sync');
              if (failure) throw http.ClientException('offline', request.url);
              return http.Response('{"events":[]}', 200);
            }));
    s.dispose();
  });

  testWidgets(
      'daily goals allow cancel, reject out-of-range input, and fit a small keyboard viewport',
      (tester) async {
    app.store
      ..prefs = await SharedPreferences.getInstance()
      ..userId = 'guest'
      ..token = ''
      ..dailyNewLimit = 20
      ..dailyReviewTarget = null;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 780);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
        builder: (c, w) => MediaQuery(
            data: MediaQuery.of(c).copyWith(
                textScaler: TextScaler.linear(1.55),
                viewInsets: const EdgeInsets.only(bottom: 280)),
            child: w!),
        home: Scaffold(
            body: Builder(
                builder: (c) => TextButton(
                    onPressed: () => showDailyGoals(c),
                    child: const Text('open'))))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '1000001');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.textContaining('新题上限为'), findsOneWidget);
    expect(app.store.dailyNewLimit, 20);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(app.store.prefs.containsKey('account:guest'), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'profile stays local with companion disabled; only admins see management',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    app.store
      ..prefs = await SharedPreferences.getInstance()
      ..xiaochiEnabled = false
      ..questions = []
      ..drafts = {}
      ..pending = ['one']
      ..events = []
      ..baseUrl = 'https://mock.invalid'
      ..glassEnabled = true;
    final calls = <String>[];
    var admin = false;
    await http.runWithClient(() async {
      for (final width in [360, 390, 768, 1366]) {
        admin = width == 1366;
        app.store
          ..userId = 'student-$width'
          ..email = 'student-$width@example.invalid'
          ..token = 'mock-$width';
        tester.view.physicalSize =
            Size(width.toDouble(), width < 400 ? 800 : 1024);
        await tester.pumpWidget(MaterialApp(
            key: ValueKey(width),
            theme: ThemeData.dark(),
            builder: (c, w) => MediaQuery(
                data: MediaQuery.of(c).copyWith(
                    textScaler: TextScaler.linear(width == 360 ? 1.55 : 1)),
                child: w!),
            home: Scaffold(
                body: ProfilePage(onStart: (_) async {}, onPractice: () {}))));
        await tester.pumpAndSettle();
        expect(find.textContaining('1 条记录待同步'), findsOneWidget);
        expect(find.byKey(const ValueKey('profile-goals-action')).hitTestable(),
            findsOneWidget);
        expect(
            find.byKey(const ValueKey('profile-practice-action')).hitTestable(),
            findsOneWidget);
        expect(find.byKey(const ValueKey('stone-wallet-entry')).hitTestable(),
            findsOneWidget);
        expect(find.text('作者管理'), admin ? findsOneWidget : findsNothing);
        expect(tester.takeException(), isNull);
      }
      expect(calls.where((p) => p == '/v1/admin/users'), hasLength(1));
      expect(calls.where((p) => p == '/v1/profile'), hasLength(4));
      expect(
          calls.where((p) =>
              p.contains('assistant') ||
              p.contains('stone') ||
              p.contains('payment')),
          isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    },
        () => MockClient((request) async {
              calls.add(request.url.path);
              expect(request.method, 'GET');
              final data = switch (request.url.path) {
                '/v1/profile' => {
                    'nickname': '实习以后每天坚持复习二十分钟的同学' * 3,
                    'university': '口腔医学院' * 4
                  },
                '/v1/question-bank-submissions' => {
                    'isAdmin': admin,
                    'submissions': []
                  },
                '/v1/admin/users' => {'users': []},
                '/v1/conversations' => {'conversations': []},
                '/v1/notifications' => {'notifications': []},
                _ => throw StateError(request.url.path)
              };
              return http.Response.bytes(utf8.encode(jsonEncode(data)), 200);
            }));
  });
}
