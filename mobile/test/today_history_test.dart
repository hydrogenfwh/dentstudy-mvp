import 'dart:async';
import 'dart:convert';

import 'package:dentstudy/features/practice/practice_request.dart';
import 'package:dentstudy/features/practice/session_journal.dart';
import 'package:dentstudy/features/practice/speed_session.dart';
import 'package:dentstudy/features/statistics/learning_metrics.dart';
import 'package:dentstudy/features/today/today_plan.dart';
import 'package:dentstudy/models.dart';
import 'package:dentstudy/store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'companion_opt_in_test.dart' show row;
import 'quiz_history_navigation_test.dart' show useTallViewport;

class _ClockStore extends StudyStore {
  @override
  String today = '2025-01-02';
}

class _DraftLog extends StudyStore {
  final positions = <int>[];
  bool interrupt = false;

  @override
  Future<void> saveDraft(Map<String, dynamic> value) {
    positions.add(value['index'] as int);
    if (interrupt && value['index'] == 1) {
      interrupt = false;
      return Future.error(StateError('simulated interruption'));
    }
    return super.saveDraft(value);
  }
}

Map<String, dynamic> review(int id, int i, String at, {bool wrong = false}) => {
      'id': 'e$id',
      'questionId': 'sample-$i',
      'kind': 'review',
      'at': at,
      'value': {
        'answer': wrong ? 'B' : 'A',
        'grade': wrong ? 'wrong' : 'mastered',
        'mode': 'speed'
      }
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('date rollover, retired IDs, original order and daily limits', () {
    final s = _ClockStore()
      ..questions = List.generate(3, (i) => Question(row(i)))
      ..events = [
        review(0, 2, '2025-01-01T15:59:59Z'),
        review(1, 0, '2025-01-01T12:00:00Z'),
        review(2, 0, '2025-01-01T16:00:00Z'),
        review(3, 1, '2025-01-02T00:01:00+08:00'),
        review(4, 1, '2025-01-02T00:02:00+08:00'),
        review(5, 99, '2025-01-02T00:03:00+08:00'),
        {
          'id': 'f',
          'at': '2025-01-02T00:04:00+08:00',
          'kind': 'favorite',
          'questionId': 'sample-2',
          'value': true
        },
      ];
    final plan = TodayPlan(s);
    expect(s.todayPracticeCount, 4);
    expect(s.todayNewCount, 2);
    expect(s.todayReviewCount, 1);
    expect(s.remainingPractice, 196);
    expect(s.remainingNew, 18);
    expect(s.yesterdayQuestions.map((q) => q.id), ['sample-2', 'sample-0']);
    final snapshot = plan.review;
    s.answeredToday.clear();
    s.learnedBeforeToday.clear();
    expect(s.todayNewCount, 2);
    expect(s.answeredToday, {'sample-0', 'sample-1', 'sample-99'});
    expect(s.learnedBeforeToday, {'sample-2', 'sample-0'});
    s.today = '2025-01-03';
    expect(s.todayPracticeCount, 0);
    expect(s.todayNewCount, 0);
    expect(s.todayReviewCount, 0);
    expect(plan.review, same(plan.review));
    expect(plan.review, isNot(same(snapshot)));
    expect(plan.review.yesterday.map((q) => q.id), ['sample-0', 'sample-1']);
    s.events.add(review(6, 1, '2025-01-03T00:00:00+08:00'));
    expect(s.todayReviewCount, 1);
    s.events = [...s.events.take(6), review(7, 1, '2025-01-04T00:00:00+08:00')];
    expect(s.todayReviewCount, 0);
  });

  test('a legacy review without a question ID still counts as an attempt', () {
    final s = _ClockStore()
      ..questions = [Question(row(0))]
      ..events = [
        review(0, 0, '2025-01-02T01:00:00Z')..remove('questionId'),
        review(1, 0, '2025-01-01T01:00:00Z')..remove('questionId'),
      ];
    expect(TodayPlan(s).review.yesterday, isEmpty);
    expect(s.todayPracticeCount, 1);
    expect(s.remainingPractice, 199);
    expect(s.answeredToday, isEmpty);
    expect(s.events, hasLength(2));
  });

  test('long history matches uncached metrics after updates and a bank change',
      () async {
    final start = DateTime.now().toUtc().subtract(const Duration(days: 50));
    final s = StudyStore()
      ..prefs = await SharedPreferences.getInstance()
      ..questions = List.generate(180, (i) => Question(row(i)))
      ..events = List.generate(
          6000,
          (i) => review(i, i % 180,
              start.add(Duration(minutes: 10 * i)).toIso8601String(),
              wrong: i % 7 == 0));
    final plan = TodayPlan(s);
    final snapshot = plan.review;
    final original = LearningState(s.events, s.questions);
    final metrics = LearningMetrics(original, s.questions);
    expect(snapshot.streak, metrics.streak);
    expect(snapshot.dueCount, original.due(s.questions, DateTime.now()).length);
    expect(snapshot.weak, metrics.weakChapters);
    expect(
        snapshot.repeated,
        metrics.activeMistakes(s.questions).where(
            (q) => !metrics.isWrongToday(q) && metrics.isRepeatedMistake(q)));
    await s.saveDraft({'id': 'test', 'index': 0});
    expect(plan.review, same(snapshot));
    await s.add('sample-0', 'favorite', true);
    expect(plan.review, isNot(same(snapshot)));
    expect(plan.review.metrics.learning.states['sample-0']!.favorite, isTrue);
    final updated = plan.review;
    s.questions = s.questions.sublist(1);
    expect(plan.review, isNot(same(updated)));
    expect(
        plan.review.metrics.learning.states.containsKey('sample-0'), isFalse);
    expect(s.events, hasLength(6001));
  });

  test(
      'a delayed sync cannot drop a concurrent review or leave stale same-ID stats',
      () async {
    final now = DateTime.now().toUtc().toIso8601String();
    final s = StudyStore()
      ..prefs = await SharedPreferences.getInstance()
      ..questions = List.generate(3, (i) => Question(row(i)))
      ..events = [review(1, 0, now)]
      ..userId = 'test'
      ..token = 'fake'
      ..baseUrl = 'https://mock.invalid'
      ..pending = ['e1'];
    final plan = TodayPlan(s);
    expect(plan.review.justWrong, isEmpty);
    final received = Completer<void>(), resume = Completer<void>();
    final sent = <List<String>>[];
    await http.runWithClient(() async {
      final sync = s.sync();
      await received.future;
      await s.add('sample-1', 'review',
          {'answer': 'A', 'grade': 'mastered', 'mode': 'speed'});
      final added = s.events.last['id'];
      expect(s.todayPracticeCount, 2);
      resume.complete();
      await sync;
      expect(sent, [
        ['e1'],
        [added]
      ]);
      expect(s.pending, isEmpty);
      expect(s.todayPracticeCount, 2);
      expect(s.todayNewCount, 2);
      expect(plan.review.justWrong.map((q) => q.id), ['sample-0']);
      expect(s.learning.attempts, hasLength(2));
      expect(s.learning.states['sample-1']!.grade, 'mastered');
    },
        () => MockClient((r) async {
              expect(r.url.path, '/v1/sync');
              final events =
                  jsonDecode(utf8.decode(r.bodyBytes))['events'] as List;
              sent.add(events.map((e) => e['id'] as String).toList());
              if (sent.length == 1) {
                received.complete();
                await resume.future;
              }
              return http.Response(
                  jsonEncode({
                    'events': [
                      if (sent.length == 1) review(1, 0, now, wrong: true)
                    ]
                  }),
                  200);
            }));
  });

  for (final fail in [false, true]) {
    testWidgets(
        'speed stores position once on success and retries interruptions (fail=$fail)',
        (tester) async {
      useTallViewport(tester);
      final s = _DraftLog()
        ..prefs = await SharedPreferences.getInstance()
        ..questions = List.generate(3, (i) => Question(row(i)))
        ..interrupt = fail;
      final journal =
          SessionJournal(s, PracticeRequest(s.questions, mode: 'speed'));
      await journal.open();
      await tester.pumpWidget(MaterialApp(
          home: SpeedStudySession(
              questions: s.questions,
              store: s,
              review: false,
              journal: journal)));
      await tester.pumpAndSettle();
      s.positions.clear();
      await tester.tap(find.text('Pick A'));
      await tester.pumpAndSettle();
      expect(s.positions, fail ? [0, 1, 1] : [0, 1]);
      expect(s.events, hasLength(1));
      expect(s.pending, [s.events.single['id']]);
      expect(s.todayPracticeCount, 1);
      expect(s.drafts[journal.id]!['saved'], ['sample-0']);
      expect(s.drafts[journal.id]!['index'], 1);
      expect(s.drafts[journal.id]!['eventIds'], [s.events.single['id']]);
      expect(journal.checkpointReady.value, isTrue);
      if (fail) expect(find.textContaining('保存失败'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await journal.close();
    });
  }
}
