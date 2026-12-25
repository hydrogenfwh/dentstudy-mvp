import 'package:dentstudy/app/language_state.dart';
import 'package:dentstudy/features/practice/practice_request.dart';
import 'package:dentstudy/features/practice/session_journal.dart';
import 'package:dentstudy/features/practice/session_summary.dart';
import 'package:dentstudy/features/today/today_page.dart';
import 'package:dentstudy/features/today/today_plan.dart';
import 'package:dentstudy/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'learning_loop_test.dart' show freshStore, q;

Map<String, dynamic> answer(int id, DateTime time) => {
      'id': 'e$id-${time.toIso8601String()}',
      'questionId': 'q$id',
      'kind': 'review',
      'at': time.toIso8601String(),
      'value': {'answer': 'A', 'grade': 'mastered', 'mode': 'speed'},
    };

Widget narrow(WidgetTester tester, Widget page) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 900);
  return MaterialApp(
      home: Scaffold(
          body: MediaQuery(
              data: const MediaQueryData(
                  size: Size(320, 900), textScaler: TextScaler.linear(2)),
              child: page)));
}

void resetView(WidgetTester tester) {
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(() => setAppLanguage('zh'));
}

void main() {
  test('individual review dates respect the UTC+8 study day', () {
    const due = '2026-12-19';
    final before = dayOf(DateTime.parse('2026-12-18T15:59:59Z'));
    final today = dayOf(DateTime.parse('2026-12-18T16:00:00Z'));
    expect(questionReviewText(due, before), '下次复习 · $due');
    expect(questionReviewText(due, today), '今日到期 · $due');
    expect(questionReviewText(due, '2026-12-20'), '已到期 · 原定 $due');
    for (final missing in [null, '', 'unknown', '2027-02-30']) {
      expect(questionReviewText(missing, today), '暂无复习日期');
    }
  });

  for (final english in [false, true]) {
    final locale = english ? 'en' : 'zh';
    testWidgets('set and bank counts, past/today/future/mixed/empty, $locale',
        (tester) async {
      resetView(tester);
      setAppLanguage(locale);
      final s = await freshStore();
      final now = DateTime.parse('${s.today}T02:00:00Z');
      final tomorrow = dayOf(now.add(const Duration(days: 1)));
      final yesterday = now.subtract(const Duration(days: 1));
      s.events = [
        answer(0, now.subtract(const Duration(days: 2))),
        answer(1, yesterday),
        answer(2, now),
        // q3 is unscheduled. q4 is due outside the set. q5 is due later.
        answer(4, yesterday),
        answer(5, yesterday),
        answer(5, now),
      ];
      expect(s.due, hasLength(3));
      expect(s.learning.states['q5']!.due, isNot(tomorrow));

      Future<void> check(List<int> indices, int past, int today,
          {bool future = false}) async {
        final session = SessionJournal(
            s,
            PracticeRequest(indices.map(q).toList(),
                kind: 'today', label: '今日速刷'))
          ..completed = true;
        await tester.pumpWidget(narrow(tester,
            SingleChildScrollView(child: SessionSummary(journal: session))));
        final due = past + today;
        if (due > 0) {
          expect(
              find.text(
                  english ? 'Review $due from this set now' : '本组先复习 $due 题'),
              findsOneWidget);
          expect(
              find.text(english
                  ? '$past overdue · $today due today'
                  : '此前到期 $past 题 · 今日到期 $today 题'),
              findsOneWidget);
        }
        expect(
            find.text(english
                ? 'Due across the bank · 3${due > 0 ? ' (including this set)' : ''}'
                : '全库待复习 3 题${due > 0 ? '（含本组）' : ''}'),
            findsOneWidget);
        if (future) {
          expect(
              find.text(english
                  ? 'Next review for this set · $tomorrow'
                  : '本组下次复习 · $tomorrow'),
              findsOneWidget);
        } else {
          expect(find.textContaining(english ? 'Next review' : '下次复习'),
              findsNothing);
          if (due == 0)
            expect(
                find.text(
                    english ? 'No review scheduled for this set' : '本组暂无复习日期'),
                findsOneWidget);
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await session.close();
      }

      await check([0], 1, 0);
      await check([1], 0, 1);
      await check([5, 2], 0, 0, future: true);
      await check([0, 0, 1, 2, 3, 5], 1, 1, future: true);
      await check([3], 0, 0);
    });

    testWidgets('same-day speed set, older drafts and rebuilt goal, $locale',
        (tester) async {
      resetView(tester);
      setAppLanguage(locale);
      final s = await freshStore();
      final now = DateTime.parse('${s.today}T02:00:00Z');
      s.events = [answer(0, now), answer(1, now)];
      final plan = TodayPlan(s);
      await plan.ensure();
      expect(plan.fresh, hasLength(18));
      final draft = <String, dynamic>{
        'kind': 'today',
        'practiceMode': 'speed',
        'label': '今日速刷',
        'id': 'current',
        'savedAt': now.toIso8601String(),
        'questionIds': List.generate(13, (i) => 'q$i'),
        'index': 1,
        'saved': ['q0', 'q1'],
      };
      int starts = 0;
      String? resumed;
      final mainButton = find.byKey(const ValueKey('today-plan-action'));
      Future<void> show() async {
        await tester.pumpWidget(narrow(
            tester,
            TodayPage(
                plan: plan,
                onPlan: () => starts++,
                onResume: (d) => resumed = d['id'] as String,
                onQuickPractice: () {},
                onReviewYesterday: () {},
                onCustom: () {},
                onModeChanged: (_) async {},
                onCheckin: () {},
                onStart: (_) async {})));
        await tester.scrollUntilVisible(mainButton, 240,
            scrollable: find.byType(Scrollable).first);
        await tester.pumpAndSettle();
        expect(
            find.text(english
                ? 'Daily new-question goal · 2 / 20'
                : '今日新题目标 2 / 20 题'),
            findsOneWidget);
        expect(
            find.text(english
                ? 'New questions left in this plan · 18 · ~27 min'
                : '本轮新题剩 18 题 · 约 27 分钟'),
            findsOneWidget);
        expect(tester.takeException(), isNull);
      }

      await show();
      expect(
          find.descendant(
              of: mainButton,
              matching:
                  find.textContaining(english ? 'Continue today' : '继续今日计划')),
          findsOneWidget);
      s.drafts = {
        'current': draft,
        'older': {
          ...draft,
          'id': 'older',
          'label': 'Older',
          'savedAt': '2000-01-01'
        },
        'other': {...draft, 'id': 'other', 'label': 'Other', 'kind': 'custom'},
      };
      await show();
      final label =
          english ? 'Resume speed practice · 11 left' : '继续上次速刷 · 待答 11 题';
      expect(find.descendant(of: mainButton, matching: find.text(label)),
          findsOneWidget);
      await tester.ensureVisible(mainButton);
      await tester.pumpAndSettle();
      await tester.tap(mainButton);
      expect(starts, 1);
      for (final id in ['Other', 'Older']) {
        await tester.scrollUntilVisible(find.text(id), 150,
            scrollable: find.byType(Scrollable).first);
        await tester.pumpAndSettle();
        expect(find.text('今日速刷'), findsNothing);
        final card = find
            .ancestor(of: find.text(id), matching: find.byType(Column))
            .first;
        final button = find.descendant(
            of: card,
            matching: find.text(english ? 'Continue last session' : '继续上次练习'));
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        expect(resumed, id.toLowerCase());
      }
      expect(find.text('今日速刷'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
