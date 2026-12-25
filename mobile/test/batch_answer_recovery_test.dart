import 'dart:async';

import 'package:dentstudy/features/practice/batch_session.dart';
import 'package:dentstudy/features/practice/practice_request.dart';
import 'package:dentstudy/features/practice/session_journal.dart';
import 'package:dentstudy/models.dart';
import 'package:dentstudy/store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'quiz_history_navigation_test.dart'
    show createStore, question, useTallViewport;

class _FailNextMove extends StudyStore {
  bool failNext = false;
  Completer<void>? delayedFailure;

  @override
  Future<void> saveDraft(Map<String, dynamic> value) async {
    if (failNext) {
      failNext = false;
      await delayedFailure?.future;
      throw StateError('模拟断点写入失败');
    }
    await super.saveDraft(value);
  }
}

void main() {
  testWidgets(
      'failed batch moves preserve the visible and saved cursor for retry',
      (tester) async {
    useTallViewport(tester);
    final base = await createStore();
    final store = _FailNextMove()
      ..prefs = base.prefs
      ..questions = base.questions;
    final journal =
        SessionJournal(store, PracticeRequest(store.questions, mode: 'batch'));
    await journal.open();
    journal.ticker?.cancel();
    await tester.pumpWidget(MaterialApp(
        home: BatchStudySession(
      questions: store.questions,
      journal: journal,
      store: store,
    )));
    await tester.tap(find.text('答案 B 0'));
    await tester.pumpAndSettle();
    store.failNext = true;
    final heldWrite = store.delayedFailure = Completer<void>();
    await tester.tap(find.text('下一题'));
    await tester.pump();
    expect(find.text('1 / 2'), findsOneWidget);
    // A newer background checkpoint succeeds while the navigation write
    // is still pending. Its result must not hide that navigation failure.
    await journal.capture({});
    expect(store.drafts[journal.id]?['index'], 1);
    heldWrite.complete();
    store.delayedFailure = null;
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
    expect(find.textContaining('模拟断点写入失败'), findsOneWidget);
    expect(journal.data['index'], 0);
    expect(store.drafts[journal.id]?['index'], 0);
    expect(journal.answers[store.questions.first.id], 'B');
    await tester.tap(find.text('下一题'));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    await tester.tap(find.text('答案 B 1'));
    await tester.pumpAndSettle();
    store.failNext = true;
    await tester.tap(find.text('完成作答'));
    await tester.pumpAndSettle();
    expect(find.text('完成作答'), findsOneWidget);
    expect(store.drafts[journal.id]?['reviewing'], false);
    expect(journal.data['reviewing'], false);
    await tester.tap(find.text('完成作答'));
    await tester.pumpAndSettle();
    expect(find.text('统一查看解析'), findsOneWidget);
    expect(store.drafts[journal.id]?['reviewing'], true);
    expect(store.events, isEmpty);
    await tester.pumpWidget(const SizedBox());
    await journal.close();
  });

  testWidgets(
      'stale multi-select draft requires a new valid selection before grading',
      (tester) async {
    useTallViewport(tester);
    final item = Question({
      ...question(0).data,
      'type': '多选题',
      'answer': 'AC',
      'chapterByMode': {'考研': '考研目录章节'},
    });
    final store = await createStore([item]);
    final journal =
        SessionJournal(store, PracticeRequest([item], mode: 'batch'));
    await journal.open();
    await journal.capture({
      'answers': {item.id: 'AZ'},
      'grades': {item.id: 'mastered'},
      'reviewing': true,
    });
    await tester.pumpWidget(MaterialApp(
        home: BatchStudySession(
      questions: [item],
      journal: journal,
      store: store,
    )));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '完成作答'))
            .onPressed,
        isNull);
    expect(store.events, isEmpty);
    await tester.tap(find.text('答案 A 0'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('完成作答'));
    await tester.pumpAndSettle();
    expect(find.text('客观题答错，已自动标记“做错”'), findsOneWidget);
    await tester.tap(find.text('整批提交'));
    await tester.tap(find.text('整批提交'));
    await tester.pumpAndSettle();
    expect(find.text('完成 1 题'), findsOneWidget);
    expect(find.text('口腔修复学 · 考研目录章节'), findsOneWidget);
    expect(store.events.single['value']['answer'], 'A');
    expect(store.learning.states[item.id]!.wrong, isTrue);
    expect(store.sessions.single['eventIds'], hasLength(1));
    await tester.pumpWidget(const SizedBox());
    await journal.close();
  });

  testWidgets(
      'overlong written draft stays editable and never queues a rejected event',
      (tester) async {
    useTallViewport(tester);
    final item =
        Question({...question(1).data, 'answer': null, 'rubric': '参考要点'});
    final store = await createStore([item]);
    final journal =
        SessionJournal(store, PracticeRequest([item], mode: 'batch'));
    await journal.open();
    final draft = '齿' * 20001;
    await journal.capture({
      'answers': {item.id: draft},
      'reviewing': true
    });
    await tester.pumpWidget(MaterialApp(
        home: BatchStudySession(
      questions: [item],
      journal: journal,
      store: store,
    )));
    await tester.pumpAndSettle();
    expect(find.text('作答请控制在 20000 字以内'), findsOneWidget);
    expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        draft);
    expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '完成作答'))
            .onPressed,
        isNull);
    expect(store.events, isEmpty);
    await tester.enterText(find.byType(TextFormField), '我的分析');
    await tester.pumpAndSettle();
    await tester.tap(find.text('完成作答'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('完全掌握'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('整批提交'));
    await tester.pumpAndSettle();
    expect(find.text('本次没有客观题 · 错题 0 题'), findsOneWidget);
    expect(store.events.single['value']['answer'], '我的分析');
    await tester.pumpWidget(const SizedBox());
    await journal.close();
  });
}
