import 'dart:async';
import 'dart:convert';
import 'package:dentstudy/app/app.dart';
import 'package:dentstudy/app/shared.dart' as app;
import 'package:dentstudy/features/assistant/dafeiyu_dialogue.dart';
import 'package:dentstudy/features/assistant/xiaochi_assistant.dart';
import 'package:dentstudy/features/library/catalog.dart';
import 'package:dentstudy/features/statistics/learning_metrics.dart';
import 'package:dentstudy/features/today/today_plan.dart';
import 'package:dentstudy/models.dart';
import 'package:dentstudy/store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> row(int i) => {
      'id': 'sample-$i',
      'stem': 'Sample $i',
      'answer': 'A',
      'options': {'A': 'Pick A', 'B': 'Pick B'},
      'subject': 'Sample',
      'chapter': 'Unit',
      'isDemo': false,
      'modes': ['考研'],
      'type': 'A1',
      'explanation': 'Sample',
      'warning': '',
      'reference': 'Local',
      'sourceType': 'user_material',
      'reviewStatus': 'draft',
      'citation': {'verified': false},
      'tags': <String>[]
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  void mockBank() {
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMessageHandler('flutter/assets', null);
      rootBundle.evict('assets/all_questions.json');
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler('flutter/assets', (message) async {
      final bank = jsonEncode({'questions': List.generate(60, row)});
      return ByteData.sublistView(Uint8List.fromList(utf8.encode(bank)));
    });
    rootBundle.evict('assets/all_questions.json');
  }

  test('missing, malformed, false and true are distinct stored values',
      () async {
    mockBank();
    for (final value in <Object?>[null, 'true', false, true]) {
      SharedPreferences.setMockInitialValues({
        if (value != null) 'xiaochiEnabled:guest': value,
        'companionAppearance:guest': 'guga',
        'dafeiyuVoiceMode:guest': 'auto',
      });
      final local = StudyStore();
      expect(local.xiaochiEnabled, isFalse);
      await local.init();
      expect(local.xiaochiEnabled, value == true);
      expect(local.prefs.get('xiaochiEnabled:guest'), value);
      expect(local.companionAppearance, 'guga');
      expect(local.dafeiyuVoiceMode, 'auto');
      local.dispose();
    }
  });

  test(
      'guest, opted-in learner and new account keep separate drafts and preferences',
      () async {
    mockBank();
    final draft = jsonEncode({
      'drafts': {
        'demo': {'index': 3}
      },
      'pending': ['offline']
    });
    SharedPreferences.setMockInitialValues({
      'baseUrl': 'https://test.invalid',
      'xiaochiEnabled:a': true,
      'companionAppearance:a': 'guga',
      'account:a': draft,
      'account:guest': jsonEncode({
        'drafts': {
          'guest-only': {'index': 2}
        }
      })
    });
    final requests = <String>[];
    var id = 'a';
    await http.runWithClient(() async {
      final local = StudyStore();
      await local.init();
      expect(local.xiaochiEnabled, isFalse);
      expect(local.drafts.keys, ['guest-only']);
      await local.login('a@example.invalid', 'test', false);
      expect(local.xiaochiEnabled, isTrue);
      expect(local.usesGuga, isTrue);
      expect(local.drafts.keys, ['demo']);
      await local.setXiaochiEnabled(false);
      final afterDisable = requests.length;
      await local.refreshCompanionAccess();
      expect(requests.length, afterDisable);
      await local.logout();
      expect(local.xiaochiEnabled, isFalse);
      expect(local.drafts.keys, ['guest-only']);
      await local.setXiaochiEnabled(true);
      id = 'b';
      requests.clear();
      await local.login('b@example.invalid', 'test', false);
      expect(local.xiaochiEnabled, isFalse);
      expect(local.drafts, isEmpty);
      expect(requests, isNot(contains('/v1/profile')));
      expect(local.prefs.containsKey('xiaochiEnabled:b'), isFalse);
      await local.logout();
      expect(local.xiaochiEnabled, isTrue);
      id = 'a';
      await local.login('a@example.invalid', 'test', false);
      expect(local.xiaochiEnabled, isFalse);
      expect(local.drafts['demo']?['index'], 3);
      expect(local.pending, ['offline']);
      expect(local.prefs.getString('account:a'), draft);
      expect(local.prefs.getBool('xiaochiEnabled:guest'), isTrue);
      expect(local.prefs.getBool('xiaochiEnabled:a'), isFalse);
      local.dispose();
    },
        () => MockClient((r) async {
              requests.add(r.url.path);
              switch (r.url.path) {
                case '/v1/auth/login':
                  return http.Response(
                      jsonEncode({
                        'userId': id,
                        'email': '$id@example.invalid',
                        'token': 'mock-$id'
                      }),
                      200);
                case '/v1/profile':
                  return http.Response('{"isAdmin":false}', 200);
                case '/v1/sync':
                  return http.Response('{"error":"offline"}', 503);
                case '/v1/auth/logout':
                  return http.Response('{}', 200);
                default:
                  throw StateError(r.url.path);
              }
            }));
  });

  test('a cold signed-in launch restores only its own preference and draft',
      () async {
    mockBank();
    FlutterSecureStorage.setMockInitialValues({'token': 'fixture'});
    SharedPreferences.setMockInitialValues({
      'userId': 'learner',
      'xiaochiEnabled:guest': true,
      'account:learner': jsonEncode({
        'drafts': {
          'own': {'index': 2}
        },
        'pending': ['saved-locally']
      }),
    });
    for (final enabled in [false, true, false]) {
      final s = StudyStore();
      await s.init();
      expect(s.userId, 'learner');
      expect(s.xiaochiEnabled, enabled);
      expect(s.drafts.keys, ['own']);
      expect(s.drafts['own']?['index'], 2);
      expect(s.pending, ['saved-locally']);
      expect(s.prefs.getBool('xiaochiEnabled:guest'), isTrue);
      await s.setXiaochiEnabled(!enabled);
      s.dispose();
    }
  });

  test('permission response cannot survive switching off and back on',
      () async {
    final store = StudyStore()
      ..prefs = await SharedPreferences.getInstance()
      ..baseUrl = 'https://test.invalid'
      ..token = 'fixture'
      ..userId = 'account';
    await store.setXiaochiEnabled(true);
    final reply = Completer<http.Response>();
    await http.runWithClient(() async {
      final request = store.refreshCompanionAccess();
      await store.setXiaochiEnabled(false);
      await store.setXiaochiEnabled(true);
      reply.complete(http.Response('{"isAdmin":true}', 200));
      await request;
      expect(store.canChatWithCompanion, isFalse);
    }, () => MockClient((_) => reply.future));
    store.dispose();
  });

  testWidgets(
      'no companion until opt-in, disabling disposes it during an interaction',
      (tester) async {
    app.store
      ..prefs = await SharedPreferences.getInstance()
      ..questions = []
      ..userId = 'guest'
      ..token = ''
      ..xiaochiEnabled = false
      ..companionAppearance = 'dafeiyu'
      ..dailyPlan = null
      ..events = []
      ..pending = []
      ..drafts = {};
    await tester.pumpWidget(const MaterialApp(home: Home()));
    await tester.pumpAndSettle();
    expect(find.byType(XiaochiAssistant, skipOffstage: false), findsNothing);
    await app.store.setXiaochiEnabled(true);
    await tester.pump();
    expect(find.byType(XiaochiAssistant), findsOneWidget);
    expect(find.byType(EditableText, skipOffstage: false), findsNothing);
    await tester.tap(find.byKey(const ValueKey('floating-companion')));
    await tester.pump(const Duration(milliseconds: 50));
    await app.store.setXiaochiEnabled(false);
    await tester.pump();
    await tester.pump(const Duration(seconds: 65));
    expect(find.byType(XiaochiAssistant, skipOffstage: false), findsNothing);
    expect(find.byKey(const ValueKey('floating-companion')), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test(
      'quick practice preserves order, skips written answers and respects the daily limit',
      () async {
    final s = StudyStore()
      ..prefs = await SharedPreferences.getInstance()
      ..questions = List.generate(60, (i) => Question(row(i)));
    final plan = TodayPlan(s);
    final candidates = [
      Question({...row(100), 'answer': null}),
      Question({...row(101), 'options': null}),
      Question({...row(102), 'answer': 'Z'}),
      ...s.questions
    ];
    expect(plan.quickSet(candidates).map((q) => q.id),
        s.questions.take(13).map((q) => q.id));
    expect(TodayPlan.estimate(13), 20);
    s.dailyNewLimit = 2;
    expect(plan.quickSet(candidates).length, 2);
    s.mode = '执医';
    expect(plan.quickSet(candidates), isEmpty);
    s.dispose();
  });

  test('all offline Dafeiyu phrases map to distinct assets, including greeting',
      () {
    final paths = <String>{};
    for (final entry in dafeiyuDialogue.entries) {
      for (final phrase in entry.value) {
        expect(paths.add(dafeiyuVoiceAsset(entry.key, phrase)!), isTrue);
      }
    }
    expect(paths, hasLength(80));
    expect(dafeiyuVoiceAsset(DafeiyuInteraction.wake, dafeiyuGreeting),
        endsWith('wake-03.m4a'));
    expect(dafeiyuVoiceAsset(DafeiyuInteraction.pet, 'unknown'), isNull);
  });

  test('catalog and chapter metrics preserve deduplication and latest attempt',
      () {
    final qs = List.generate(60, (i) => Question(row(i)));
    final cat = QuestionCatalog([...qs, qs.first], '考研');
    expect(cat.learnable, hasLength(60));
    final state = LearningState([], qs);
    state.attempts.addAll([
      {
        'questionId': qs.first.id,
        'at': '2026-01-02',
        'grade': 'mastered',
        'correct': true
      },
      {
        'questionId': qs.first.id,
        'at': '2026-01-01',
        'grade': 'wrong',
        'correct': false
      },
      {
        'questionId': qs.last.id,
        'at': '2026-01-03',
        'grade': 'mastered',
        'correct': null
      },
    ]);
    final metrics = LearningMetrics(state, qs);
    expect(metrics.accuracy([...qs, qs.first]), .5);
    expect(metrics.weakChapters.single, hasLength(60));
    expect(metrics.latestGrade(qs.first), 'mastered');
    expect(metrics.wrongAttempts(qs.first), 1);
    expect(metrics.attemptsFor(qs).first['at'], '2026-01-02');
  });
}
