import 'dart:convert';

import 'package:dentstudy/app/app.dart';
import 'package:dentstudy/app/shared.dart' as app;
import 'package:dentstudy/features/notebooks/notebooks_page.dart';
import 'package:dentstudy/features/practice/speed_session.dart';
import 'package:dentstudy/features/profile/profile_page.dart';
import 'package:dentstudy/features/profile/settings_page.dart';
import 'package:dentstudy/features/statistics/statistics_page.dart';
import 'package:dentstudy/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Question _sample(int i) => Question({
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
      'tags': <String>[],
    });

void main() {
  testWidgets(
      'guest quick practice resumes once from profile and shares goals '
      'and notebook routes', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    app.store
      ..prefs = prefs
      ..userId = 'guest'
      ..token = ''
      ..email = ''
      ..baseUrl = ''
      ..mode = '考研'
      ..questions = List.generate(60, _sample)
      ..events = []
      ..pending = []
      ..drafts = {}
      ..sessions = []
      ..dailyPlan = null
      ..dailyNewLimit = 20
      ..dailyReviewTarget = null
      ..glassEnabled = false
      ..xiaochiEnabled = false;

    Finder keyed(String id) => find.byKey(ValueKey(id));
    Map<String, dynamic> account() =>
        jsonDecode(prefs.getString('account:guest')!) as Map<String, dynamic>;

    Future<void> reveal(Finder target, Type page) async {
      if (target.evaluate().isEmpty) {
        final list = find.descendant(
            of: find.byType(page),
            matching: find.byWidgetPredicate((w) =>
                w is Scrollable && w.axisDirection == AxisDirection.down));
        final scroll = list.first;
        tester.state<ScrollableState>(scroll).position.jumpTo(0);
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(target, 240,
            scrollable: scroll, maxScrolls: 20);
      }
      expect(target, findsOneWidget);
      if (target.hitTestable().evaluate().isEmpty) {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
      }
      expect(target.hitTestable(), findsOneWidget);
    }

    Future<void> tapEntry(String id) async {
      final target = keyed(id);
      await reveal(target, ProfilePage);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    Future<void> back() async {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    void onProfile() {
      expect(find.byType(ProfilePage), findsOneWidget);
      expect(
          tester
              .widget<NavigationBar>(find.byType(NavigationBar))
              .selectedIndex,
          4);
    }

    await tester.pumpWidget(const DentStudy());
    await tester.pumpAndSettle();
    final quick = keyed('today-quick-practice');
    await tester.ensureVisible(quick);
    await tester.tap(quick);
    await tester.pumpAndSettle();
    final speed = find.byType(SpeedStudySession);
    final ids = tester
        .widget<SpeedStudySession>(speed)
        .questions
        .map((q) => q.id)
        .toList();
    expect(ids, hasLength(13));
    expect(ids.toSet(), hasLength(13));
    expect(ids.first, 'sample-0');
    expect(find.textContaining('Sample 0', findRichText: true), findsWidgets);
    await tester.tap(find.text('Pick A'));
    await tester.pumpAndSettle();
    expect(find.text('2 / 13'), findsOneWidget);
    await back();
    final first = account();
    final draftId = (first['drafts'] as Map).keys.single;
    final eventId = (first['events'] as List).single['id'];

    void oneAnswer() {
      expect(app.store.events, hasLength(1));
      expect(app.store.events.single['id'], eventId);
      expect(app.store.drafts.keys.single, draftId);
      final saved = account();
      final event = (saved['events'] as List).single;
      expect(event['id'], eventId);
      expect(event['kind'], 'review');
      expect(event['questionId'], ids.first);
      expect(event['value']['answer'], 'A');
      expect(event['value']['grade'], 'mastered');
      final drafts = saved['drafts'] as Map;
      expect(drafts.keys.single, draftId);
      final draft = drafts[draftId];
      expect(draft['index'], 1);
      expect(draft['questionIds'], ids);
      expect(draft['saved'], [ids.first]);
      expect(draft['eventIds'], [eventId]);
    }

    oneAnswer();
    await tester.tap(find.descendant(
        of: find.byType(NavigationBar), matching: find.text('我的')));
    await tester.pumpAndSettle();
    onProfile();
    await tapEntry('profile-practice-action');
    expect(speed, findsOneWidget);
    expect(tester.widget<SpeedStudySession>(speed).questions.map((q) => q.id),
        orderedEquals(ids));
    expect(find.text('2 / 13'), findsOneWidget);
    expect(find.textContaining('Sample 1', findRichText: true), findsWidgets);
    oneAnswer();
    await back();
    onProfile();
    oneAnswer();

    await tapEntry('profile-goals-action');
    final dialog = find.byType(AlertDialog);
    expect(find.descendant(of: dialog, matching: find.text('每日学习目标')),
        findsOneWidget);
    await tester.enterText(
        find.descendant(of: dialog, matching: find.byType(TextField)).first,
        '35');
    await tester.tap(find.descendant(of: dialog, matching: find.text('保存')));
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    expect(app.store.dailyNewLimit, 35);
    await prefs.reload();
    expect(account()['settings']['dailyNewLimit'], 35);
    await tapEntry('profile-settings-entry');
    expect(find.byType(SettingsPage), findsOneWidget);
    await reveal(find.textContaining('当前 35'), SettingsPage);
    await back();
    onProfile();

    for (final entry in const {
      'profile-wrong-entry': '错题',
      'profile-favorites-entry': '收藏',
    }.entries) {
      await tapEntry(entry.key);
      final notebook = find.byType(NotebooksPage);
      expect(notebook, findsOneWidget);
      final selected = find.descendant(
          of: notebook,
          matching:
              find.byWidgetPredicate((w) => w is ChoiceChip && w.selected));
      expect(selected, findsOneWidget);
      expect(
          find.descendant(
              of: selected, matching: find.text('${entry.value} 0')),
          findsOneWidget);
      await back();
      onProfile();
    }
    await tapEntry('profile-history-entry');
    expect(find.byType(StatisticsPage), findsOneWidget);
    await back();
    onProfile();
    await prefs.reload();
    expect(account()['settings']['dailyNewLimit'], 35);
    oneAnswer();
    // An ordinary back preserves the notebook. The explicit summary action
    // must also close the notebook so the selected Today tab is visible.
    await app.store.add('sample-2', 'favorite', true);
    await tester.pumpAndSettle();
    await tapEntry('profile-favorites-entry');
    Future<void> press(Finder target) async {
      if (target.evaluate().isEmpty) {
        await tester.scrollUntilVisible(target, 250,
            scrollable: find.byType(Scrollable).first, maxScrolls: 15);
      }
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    final review = find.textContaining('练习 1 题 · 预计');
    await press(review);
    await back();
    expect(find.byType(NotebooksPage), findsOneWidget);
    await press(review);
    await press(find.text('Pick A'));
    await press(find.text('确认作答 · 查看解析'));
    await press(find.text('完全掌握'));
    await press(find.text('返回今日'));
    expect(find.byType(NotebooksPage), findsNothing);
    expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        0);
    expect(app.store.learning.attempts.length, 2);
    expect(app.store.drafts[draftId]?['index'], 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
