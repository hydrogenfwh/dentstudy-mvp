import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dentstudy/store.dart';
import 'package:dentstudy/models.dart';
import 'package:dentstudy/features/library/catalog.dart';
import 'package:dentstudy/features/today/today_plan.dart';
import 'package:dentstudy/features/statistics/learning_metrics.dart';
import 'package:dentstudy/features/practice/practice_request.dart';
import 'package:dentstudy/features/practice/session_journal.dart';
import 'package:dentstudy/features/practice/batch_session.dart';
import 'package:dentstudy/features/practice/speed_session.dart';
import 'package:dentstudy/features/practice/session_summary.dart';
import 'package:dentstudy/app/app.dart';
import 'package:dentstudy/features/profile/profile_page.dart';
import 'package:dentstudy/app/shared.dart' as app;

Question q(int n,
        {bool demo = false, String subject = '主学科', String chapter = '第一章'}) =>
    Question({
      'id': 'q$n',
      'stem': '测试题 $n',
      'answer': 'A',
      'options': {'A': '正确', 'B': '错误', 'C': '其他', 'D': '另外'},
      'subject': subject,
      'chapter': chapter,
      'type': 'A1',
      'modes': ['考研'],
      'isDemo': demo,
      'reviewStatus': 'draft',
      'sourceType': 'user_material',
      'citation': {'verified': false},
      'explanation': '测试解析',
      'reference': '测试资料',
      'tags': <String>[],
    });
Future<StudyStore> freshStore() async {
  SharedPreferences.setMockInitialValues({});
  final store = StudyStore();
  store.prefs = await SharedPreferences.getInstance();
  store.questions = List.generate(60, q);
  return store;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('resuming with an unavailable bank keeps the draft for retry',
      (tester) async {
    final local = await freshStore();
    final companionEnabled = app.store.xiaochiEnabled;
    addTearDown(() => app.store.xiaochiEnabled = companionEnabled);
    app.store
      ..prefs = local.prefs
      ..questions = []
      ..drafts = {}
      ..xiaochiEnabled = false;
    final draft = {
      'id': 'missing-bank',
      'kind': 'today',
      'questionIds': ['offline-id'],
      'answers': {'offline-id': 'B'},
    };
    await app.store.saveDraft(draft);
    await tester.pumpWidget(const MaterialApp(home: Home()));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('today-plan-action')));
    await tester.tap(find.byKey(const ValueKey('today-plan-action')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保留草稿'));
    await tester.pumpAndSettle();
    final saved = jsonDecode(local.prefs.getString('account:guest')!) as Map;
    expect(saved['drafts']['missing-bank']['answers'], {'offline-id': 'B'});
    await tester.pumpWidget(const SizedBox());
    app.store.drafts = {};
  });
  testWidgets(
      'theme selection refreshes foreground and pale background together',
      (tester) async {
    final local = await freshStore();
    app.store.prefs = local.prefs;
    app.store.questions = local.questions;
    app.store.themeColorKey = 'teal';
    await tester.pumpWidget(const DentStudy());
    await tester.pumpAndSettle();
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('profile-settings-entry')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('湖蓝'));
    await tester.tap(find.byTooltip('湖蓝'));
    await tester.pumpAndSettle();
    expect(app.store.themeColorKey, 'blue');
    expect(find.byType(BackButton), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    // The app bar now uses the supplied DentStudy logo rather than a themed
    // Material book glyph; its brand teal must not change with a color choice.
    expect(
        find.byWidgetPredicate((widget) =>
            widget is Image &&
            widget.image is AssetImage &&
            (widget.image as AssetImage).assetName == 'assets/brand-logo.png'),
        findsWidgets);
    final context = tester.element(find.byType(ProfilePage).first);
    expect(Theme.of(context).scaffoldBackgroundColor,
        Color.lerp(Colors.white, app.themeColors['blue'], .045));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('completed summary shows actual result and all follow-up actions',
      (tester) async {
    final store = await freshStore();
    final journal =
        SessionJournal(store, PracticeRequest([q(0)], label: '测试章节'));
    await journal.open();
    await store.add(
        'q0', 'review', {'answer': 'B', 'grade': 'wrong', 'mode': 'practice'});
    await journal.capture({'elapsedSeconds': 80, 'finished': true});
    await journal.finish();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: SessionSummary(journal: journal)))));
    expect(find.text('完成 1 题'), findsOneWidget);
    expect(find.textContaining('正确率 0% · 错题 1 题'), findsOneWidget);
    expect(find.text('复习错题 1'), findsOneWidget);
    expect(find.text('继续学习'), findsOneWidget);
    expect(find.text('返回今日'), findsOneWidget);
    expect(find.textContaining('下次复习'), findsOneWidget);
    final answeredAt = DateTime.parse(store.events.single['at'] as String);
    final tomorrow = dayOf(answeredAt.add(const Duration(days: 1)));
    expect(store.learning.states['q0']!.due, tomorrow);
    expect(find.text('本组下次复习 · $tomorrow'), findsOneWidget);
    expect(find.text('全库待复习 0 题'), findsOneWidget);
    expect(find.textContaining('本组先复习'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await journal.close();
    expect(store.drafts, isEmpty);
    expect(store.sessions, hasLength(1));
  });
  test('catalogue gates by non-demo count and examination track', () {
    final qs = [
      for (var i = 0; i < 49; i++) q(i),
      q(99, demo: true),
      q(100, subject: '占位学科', demo: true)
    ];
    expect(QuestionCatalog(qs, '考研').learnable, isEmpty);
    qs.add(q(50));
    expect(QuestionCatalog(qs, '考研').learnable.length, 50);
    expect(QuestionCatalog(qs, '执医').learnable, isEmpty);
    expect(QuestionCatalog.reviewLabel(q(0)), '待审核');
  });
  test('withdrawn public caches are discarded while private imports survive',
      () async {
    SharedPreferences.setMockInitialValues({
      'bank': jsonEncode({
        'questions': [q(9999).data]
      }),
      'importedQuestionIds:guest': ['q10000'],
      'importedQuestionBank:guest': jsonEncode({
        'questions': [q(10000).data]
      }),
      'lastImportedBankName:guest': '本地导入测试题库',
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
            (_) async => null);
    final store = StudyStore();
    await store.init();
    expect(store.questions.map((question) => question.id), isNot(contains('q9999')));
    expect(store.prefs.getString('bank'), isNull);
    expect(store.prefs.getString('questionOverrides'), isNull);
    expect(store.importedQuestions.single.id, 'q10000');
    expect(store.prefs.getStringList('importedQuestionIds:guest'), ['q10000']);
    expect(store.lastImportedBankName, '本地导入测试题库');
    expect(store.prefs.getString('publicBankRevision'), '20261018-omfs-v1');
    final bundled =
        jsonDecode(await rootBundle.loadString('assets/all_questions.json'));
    expect(bundled['questions'], hasLength(21327));
    expect(
        (bundled['questions'] as List)
            .every((question) => question['chapter'] is String),
        isTrue);
  });
  test('daily plan defaults to fresh questions and does not lock on reviews',
      () async {
    final store = await freshStore();
    store.dailyNewLimit = 1999;
    final plan = TodayPlan(store);
    await plan.ensure();
    expect(plan.fresh.length, 60);
    await store.add('q0', 'review',
        {'answer': 'A', 'grade': 'mastered', 'mode': 'practice'});
    await plan.ensure();
    expect(plan.total, 60);
    expect(plan.completed, 1);
    final past = DateTime.now()
        .subtract(const Duration(days: 10))
        .toUtc()
        .toIso8601String();
    store.events = [
      for (var i = 0; i < 25; i++)
        {
          'id': 'e$i',
          'at': past,
          'questionId': 'q$i',
          'kind': 'review',
          'value': {'answer': 'B', 'grade': 'wrong', 'mode': 'practice'}
        }
    ];
    await plan.ensure(next: true);
    expect(plan.reviews, isEmpty);
    expect(plan.fresh.length, 35);
  });
  test('fresh daily plan defaults to twenty questions', () async {
    final store = await freshStore();
    final plan = TodayPlan(store);
    await plan.ensure();
    expect(store.dailyNewLimit, 20);
    expect(plan.fresh.length, 20);
  });
  test(
      'learning insights prioritize today and repeated mistakes conservatively',
      () async {
    final store = await freshStore();
    await store.add(
        'q0', 'review', {'answer': 'B', 'grade': 'wrong', 'mode': 'practice'});
    await store.add(
        'q0', 'review', {'answer': 'B', 'grade': 'wrong', 'mode': 'review'});
    await store.add('q1', 'review',
        {'answer': 'A', 'grade': 'mastered', 'mode': 'practice'});
    await store.add(
        'q2', 'review', {'answer': 'B', 'grade': 'wrong', 'mode': 'practice'});
    await store.add(
        'q2', 'review', {'answer': 'A', 'grade': 'mastered', 'mode': 'review'});
    final metrics = LearningMetrics(store.learning, store.questions);
    expect(metrics.wrongAttempts(store.questions[0]), 2);
    expect(metrics.isWrongToday(store.questions[0]), isTrue);
    expect(metrics.isRepeatedMistake(store.questions[0]), isTrue);
    expect(metrics.activeMistakes(store.questions).first.id, 'q0');
    expect(metrics.isRecoveredMistake(store.questions[2]), isTrue);
    expect(metrics.masteryLabel(store.questions.take(2).toList()), '需巩固');
  });
  test('review recommendation ranks unresolved mistakes above stable chapters',
      () async {
    final store = await freshStore();
    store.questions = [
      q(0, chapter: '高频错题章'),
      q(1, chapter: '高频错题章'),
      q(2, chapter: '相对稳定章'),
      q(3, chapter: '相对稳定章'),
    ];
    await store.add(
        'q0', 'review', {'answer': 'B', 'grade': 'wrong', 'mode': 'practice'});
    await store.add(
        'q0', 'review', {'answer': 'B', 'grade': 'wrong', 'mode': 'review'});
    await store.add('q2', 'review',
        {'answer': 'A', 'grade': 'mastered', 'mode': 'practice'});
    await store.add('q3', 'review',
        {'answer': 'A', 'grade': 'mastered', 'mode': 'practice'});
    final metrics = LearningMetrics(store.learning, store.questions);
    expect(metrics.priorityChapters.first.first.chapter, '高频错题章');
    expect(metrics.recommendation(metrics.priorityChapters.first),
        contains('反复错题'));
  });
  test(
      'answer event and saved IDs persist together; finishing keeps other drafts',
      () async {
    final store = await freshStore();
    await store.saveDraft({
      'id': 'other',
      'questionIds': ['q10']
    });
    final journal = SessionJournal(store, PracticeRequest([q(0), q(1)]));
    await journal.open();
    await journal.capture({
      'answers': {'q0': 'B'},
      'index': 0
    });
    await store.add(
        'q0', 'review', {'answer': 'B', 'grade': 'wrong', 'mode': 'practice'});
    final persisted = jsonDecode(store.prefs.getString('account:guest')!);
    expect(persisted['drafts'][journal.id]['saved'], ['q0']);
    await journal.capture({'saved': <String>[]});
    expect(journal.saved, contains('q0'));
    await journal.finish();
    await journal.close();
    expect(store.drafts.containsKey('other'), isTrue);
    expect(store.sessions.single['eventIds'].length, 1);
  });
  testWidgets(
      'batch checkpoint restores answers and review phase without submission',
      (tester) async {
    final store = await freshStore();
    final initial =
        SessionJournal(store, PracticeRequest([q(0), q(1)], mode: 'batch'));
    await initial.open();
    await initial.capture({
      'index': 1,
      'answers': {'q0': 'A', 'q1': 'B'},
      'grades': {'q1': 'wrong'},
      'reviewing': true
    });
    await initial.close();
    final resumed = SessionJournal(
        store,
        PracticeRequest([q(0), q(1)],
            mode: 'batch', draft: store.drafts[initial.id]));
    await resumed.open();
    await tester.pumpWidget(MaterialApp(
        home: BatchStudySession(
            questions: [q(0), q(1)], store: store, journal: resumed)));
    expect(find.text('统一查看解析'), findsOneWidget);
    expect(find.text('你的作答：B'), findsOneWidget);
    expect(store.events, isEmpty);
    await tester.pumpWidget(const SizedBox());
    await resumed.close();
  });
  testWidgets('speed restores saved wrong answer without duplicating its event',
      (tester) async {
    final store = await freshStore();
    final initial =
        SessionJournal(store, PracticeRequest([q(0), q(1)], mode: 'speed'));
    await initial.open();
    await initial.capture({
      'answers': {'q0': 'B'}
    });
    await store.add(
        'q0', 'review', {'answer': 'B', 'grade': 'wrong', 'mode': 'speed'});
    await initial.capture({});
    await initial.close();
    final resumed = SessionJournal(
        store,
        PracticeRequest([q(0), q(1)],
            mode: 'speed', draft: store.drafts[initial.id]));
    await resumed.open();
    await tester.pumpWidget(MaterialApp(
        home: SpeedStudySession(
            questions: [q(0), q(1)],
            store: store,
            review: false,
            journal: resumed)));
    await tester.scrollUntilVisible(find.text('继续下一题'), 250);
    await tester.tap(find.text('继续下一题'));
    await tester.pump();
    expect(store.events.length, 1);
    expect(find.text('2 / 2'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await resumed.close();
  });
}
