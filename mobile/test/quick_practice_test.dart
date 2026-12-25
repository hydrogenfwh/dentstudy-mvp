import 'dart:convert';
import 'package:dentstudy/app/app.dart';
import 'package:dentstudy/app/shared.dart' as app;
import 'package:dentstudy/features/practice/speed_session.dart';
import 'package:dentstudy/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'companion_opt_in_test.dart' show row;

void main() {
  testWidgets(
      'one tap starts a short set and the saved place takes priority on return',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    app.store
      ..prefs = await SharedPreferences.getInstance()
      ..mode = '考研'
      ..questions = List.generate(60, (i) => Question(row(i)))
      ..events = []
      ..pending = []
      ..drafts = {}
      ..dailyPlan = null
      ..xiaochiEnabled = false
      ..userId = 'guest'
      ..token = '';
    await tester.pumpWidget(const DentStudy());
    await tester.pumpAndSettle();
    final quick = find.byKey(const ValueKey('today-quick-practice'));
    await tester.ensureVisible(quick);
    // Simulate a stale plan from before midnight while the button is visible.
    app.store.dailyPlan = {
      ...app.store.dailyPlan!,
      'day': '2001-01-01',
      'newIds': ['sample-54'],
    };
    await tester.tap(quick);
    await tester.pumpAndSettle();
    final session =
        tester.widget<SpeedStudySession>(find.byType(SpeedStudySession));
    expect(app.store.dailyPlan!['day'], app.store.today);
    expect(session.questions, hasLength(13));
    expect(find.textContaining('Sample 0', findRichText: true), findsWidgets);
    await tester.tap(find.text('Pick A'));
    await tester.pumpAndSettle();
    expect(find.text('2 / 13'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    final saved = jsonDecode(app.store.prefs.getString('account:guest')!);
    final draft = (saved['drafts'] as Map).values.single;
    expect(draft['index'], 1);
    expect(draft['saved'], ['sample-0']);
    expect(draft['questionIds'], hasLength(13));
    expect(saved['events'], hasLength(1));
    expect(quick, findsNothing);
    final resume = find.byKey(const ValueKey('today-plan-action'));
    await tester.ensureVisible(resume);
    await tester.tap(resume);
    await tester.pumpAndSettle();
    expect(find.textContaining('Sample 1', findRichText: true), findsWidgets);
    expect(app.store.events, hasLength(1));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(app.store.drafts.values.single['index'], 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
