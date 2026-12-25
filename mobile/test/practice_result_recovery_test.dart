import 'package:dentstudy/features/practice/deep_session.dart';
import 'package:dentstudy/features/practice/practice_request.dart';
import 'package:dentstudy/features/practice/session_journal.dart';
import 'package:dentstudy/features/practice/speed_session.dart';
import 'package:dentstudy/models.dart';
import 'package:dentstudy/store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'quiz_history_navigation_test.dart'
    show createStore, question, useTallViewport;

class _FailAdvanceOnce extends StudyStore {
  bool failAdvance = true;

  @override
  Future<void> saveDraft(Map<String, dynamic> value) {
    if (failAdvance && value['index'] == 1) {
      failAdvance = false;
      return Future.error(StateError('test checkpoint failure'));
    }
    return super.saveDraft(value);
  }
}

void main() {
  testWidgets(
      'speed shows wrong-answer feedback on a small screen and retries the transition',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final first = Question({
      ...question(0).data,
      'answer': 'B',
      'options': {
        'A': '选项 A',
        'B': '很长的选项正文' * 80,
        'C': '另一条很长的选项' * 80,
      },
    });
    final store = _FailAdvanceOnce()
      ..prefs = await SharedPreferences.getInstance()
      ..questions = [first, question(1)];
    final journal =
        SessionJournal(store, PracticeRequest(store.questions, mode: 'speed'));
    await journal.open();
    await tester.pumpWidget(MaterialApp(
        home: SpeedStudySession(
      questions: store.questions,
      store: store,
      review: false,
      journal: journal,
    )));
    await tester.ensureVisible(find.text('选项 A'));
    await tester.tap(find.text('选项 A'));
    await tester.pumpAndSettle();
    expect(find.text('回答错误').hitTestable(), findsOneWidget);
    expect(find.text('第 0 题解析').hitTestable(), findsOneWidget);

    final next = find.text('继续下一题');
    await tester.ensureVisible(next);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.textContaining('保存失败，请重试'), findsOneWidget);
    expect(store.drafts[journal.id]!['index'], 0);
    expect(tester.takeException(), isNull);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.text('2 / 2').hitTestable(), findsOneWidget);
    expect(store.learning.attempts, hasLength(1));
    await tester.pumpWidget(const SizedBox());
    await journal.close();
  });

  testWidgets(
      'an interrupted exam keeps the submitted answer when the user revisits it',
      (tester) async {
    useTallViewport(tester);
    final qs = [
      Question({...question(0).data, 'points': 2})
    ];
    final store = await createStore(qs);
    final initial = SessionJournal(store, PracticeRequest(qs, exam: true));
    await initial.open();
    await store.add(qs.single.id, 'review',
        {'answer': 'B', 'grade': 'wrong', 'mode': 'exam'});
    await initial.close();

    final journal = SessionJournal(store,
        PracticeRequest(qs, exam: true, draft: store.drafts[initial.id]));
    await journal.open();
    await tester.pumpWidget(MaterialApp(
        home: StudySession(questions: qs, journal: journal, exam: true)));
    expect(find.text('本题已提交'), findsOneWidget);
    await tester.tap(find.text('答案 A 0'));
    await tester.tap(find.text('交卷并分析'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('交卷'));
    await tester.pumpAndSettle();
    expect(find.text('客观题 0 / 2 分'), findsOneWidget);
    expect(store.learning.attempts.single['correct'], isFalse);
    expect(store.sessions.single['answers'], {qs.single.id: 'B'});
    await tester.pumpWidget(const SizedBox());
    await journal.close();
  });
}
