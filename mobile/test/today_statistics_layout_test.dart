import 'package:dentstudy/app/language_state.dart';
import 'package:dentstudy/app/shared.dart' as app;
import 'package:dentstudy/features/statistics/statistics_page.dart';
import 'package:dentstudy/features/today/today_page.dart';
import 'package:dentstudy/features/today/today_plan.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'learning_loop_test.dart' show freshStore;

void main() {
  for (final language in ['zh', 'en']) {
    testWidgets('Today controls and daily metrics, $language', (tester) async {
      final s = app.store;
      final fixture = await freshStore();
      final now = DateTime.parse('${s.today}T04:00:00Z');
      s
        ..prefs = fixture.prefs
        ..questions = fixture.questions
        ..events = [
          for (var i = 0; i < 2; i++)
            {
              'id': 'test-$i',
              'kind': 'review',
              'questionId': 'q0',
              'at': now.add(Duration(seconds: i)).toIso8601String(),
              'value': {'answer': 'A', 'grade': 'mastered'},
            }
        ]
        ..sessions = [
          {
            'id': 'finished',
            'startedAt': now.toIso8601String(),
            'elapsedSeconds': 115
          }
        ]
        ..drafts = {
          'active': {'startedAt': now.toIso8601String(), 'elapsedSeconds': 65},
          'yesterday': {
            'startedAt':
                now.subtract(const Duration(days: 1)).toIso8601String(),
            'elapsedSeconds': 40
          }
        };
      setAppLanguage(language);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(() => setAppLanguage('zh'));

      Widget view(Widget page, double scale) => MaterialApp(
          theme: ThemeData.dark(),
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!),
          home: Scaffold(body: page));
      String? mode;
      int checks = 0, custom = 0;
      final plan = TodayPlan(s);
      final today = TodayPage(
          plan: plan,
          onPlan: () {},
          onQuickPractice: () {},
          onReviewYesterday: () {},
          onResume: (_) {},
          onStart: (_) async {},
          onCheckin: () => checks++,
          onCustom: () => custom++,
          onModeChanged: (value) async {
            mode = value;
          });
      final stats = StatisticsPage(onStart: (_) async {});

      for (final size in [
        const Size(390, 1200),
        const Size(320, 1700),
        const Size(1366, 980)
      ]) {
        final scale = size.width == 320 ? 2.0 : 1.0;
        tester.view.physicalSize = size;
        await tester.pumpWidget(view(today, scale));
        final checkIn = find.byKey(const ValueKey('daily-checkin-action'));
        final track = find.byKey(const ValueKey('today-track'));
        final practice = find.byKey(const ValueKey('today-custom'));
        expect(tester.getCenter(checkIn).dx, greaterThan(size.width / 2));
        if (size.width > 320 && language == 'zh') {
          expect(tester.getCenter(track).dy,
              closeTo(tester.getCenter(find.text('今日计划')).dy, 1));
          expect(tester.getCenter(practice).dx,
              lessThan(tester.getCenter(find.text('连续学习 1 天')).dx));
        }
        await tester.tap(checkIn);
        await tester.tap(practice);
        await tester.tap(track);
        await tester.pumpAndSettle();
        await tester.tap(find.text(tr('本科期末')));
        await tester.pumpAndSettle();
        expect(mode, '本科期末');
        for (final text in ['待复习提醒', '最近错题', '薄弱章节']) {
          expect(find.text(tr(text)), findsNothing);
        }
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(view(stats, scale));
        expect(find.text(tr('近 7 天')), findsOneWidget);
        for (final text in ['下一步复盘', '学习看得见', '薄弱章节']) {
          expect(find.text(tr(text)), findsNothing);
        }
        await tester.tap(find.byKey(const ValueKey('chart-time')));
        await tester.pumpAndSettle();
        expect(find.text('3'), findsOneWidget);
        expect(find.text('<1'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('chart-questions')));
        await tester.pumpAndSettle();
        expect(find.text('1'), findsWidgets);
        expect(find.text('<1'), findsNothing);
        expect(tester.takeException(), isNull);
      }
      expect(custom, 3);
      expect(checks, 3);
    });
  }
}
