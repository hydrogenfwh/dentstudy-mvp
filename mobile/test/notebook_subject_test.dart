import 'package:dentstudy/app/language_state.dart';
import 'package:dentstudy/app/shared.dart' show store;
import 'package:dentstudy/features/library/question_preview.dart';
import 'package:dentstudy/features/notebooks/notebooks_page.dart';
import 'package:dentstudy/features/practice/practice_request.dart';
import 'package:dentstudy/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Question _question(String id, String subject, String chapter) => Question({
      'id': id,
      'subject': subject,
      'chapter': chapter,
      'stem': 'Demo $id',
      'options': {'A': 'First', 'B': 'Second'},
      'answer': 'A',
      'type': 'A1',
      'modes': ['考研'],
      'tags': <String>[],
      'isDemo': false,
      'sourceType': 'user_material',
      'reviewStatus': 'draft',
      'citation': {'verified': false},
      'explanation': 'Local test',
      'warning': '',
      'reference': 'Mock',
    });

const _a = '口腔解剖生理学';
const _b = '牙周病学';
Finder _row(String name) => find.byKey(ValueKey('wrong-subject:$name'));

Future<void> _open(WidgetTester tester, StartPractice start,
    {bool large = false, String tab = '错题'}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize =
      large ? const Size(320, 568) : const Size(390, 940);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  setAppLanguage(large ? 'en' : 'zh');
  addTearDown(() => setAppLanguage('zh'));
  SharedPreferences.setMockInitialValues({});
  Map<String, dynamic> event(String id, String kind, Object value) => {
        'id': '$id-$kind',
        'at': '2026-01-01T08:00:00Z',
        'questionId': id,
        'kind': kind,
        'value': value,
      };
  store
    ..prefs = await SharedPreferences.getInstance()
    ..userId = 'guest'
    ..token = ''
    ..email = ''
    ..baseUrl = ''
    ..mode = '考研'
    ..questions = [
      _question('a1', _a, 'Alpha'),
      _question('a2', _a, 'Beta'),
      _question('b1', _b, 'Gamma'),
      _question('c1', 'C', 'Delta')
    ]
    ..events = [
      for (final id in ['a1', 'a2', 'b1'])
        event(id, 'review', {'answer': 'B', 'grade': 'wrong'}),
      event('b1', 'favorite', true),
      event('a2', 'note', 'Keep this'),
      event('c1', 'review', {'answer': 'A', 'grade': 'guessed'}),
    ]
    ..pending = []
    ..drafts = {}
    ..sessions = []
    ..dailyPlan = null
    ..dailyNewLimit = 20
    ..glassEnabled = large
    ..xiaochiEnabled = false;
  await tester.pumpWidget(MaterialApp(
      theme: large ? ThemeData.dark() : ThemeData.light(),
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(large ? 2 : 1)),
          child: child!),
      home: Scaffold(
          body: ListenableBuilder(
              listenable: store,
              builder: (_, __) =>
                  NotebooksPage(onStart: start, initialKind: tab)))));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder item) async {
  if (item.evaluate().isEmpty) {
    await tester.scrollUntilVisible(item, 200,
        scrollable: find.byType(Scrollable).first);
  }
  await tester.ensureVisible(item);
  await tester.pumpAndSettle();
  await tester.tap(item);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

void main() {
  testWidgets(
      'Wrong answers are grouped first, detail search, preview and review share the same scope',
      (tester) async {
    PracticeRequest? request;
    await _open(tester, (r) async {
      request = r;
    });
    expect(find.text('错题 3'), findsOneWidget);
    expect(find.descendant(of: _row(_a), matching: find.text('2 题')),
        findsOneWidget);
    expect(find.descendant(of: _row(_b), matching: find.text('1 题')),
        findsOneWidget);
    expect(_row('C'), findsNothing);
    expect(find.textContaining('Demo '), findsNothing);
    await _tap(tester, _row(_a));
    expect(find.text('Demo a1'), findsOneWidget);
    expect(find.text('Demo a2'), findsOneWidget);
    expect(find.text('Demo b1'), findsNothing);
    await _tap(tester, find.textContaining('练习 2 题'));
    expect(request!.questions.map((q) => q.id), unorderedEquals(['a1', 'a2']));
    await _tap(tester, find.text('筛选'));
    expect(find.text('学科'), findsNothing);
    await tester.enterText(find.byType(TextField), 'Gamma');
    await tester.pumpAndSettle();
    expect(find.text('没有匹配的题目'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Beta');
    await tester.pumpAndSettle();
    await _tap(tester, find.text('收起筛选'));
    await _tap(tester, find.text('Demo a2'));
    final preview =
        tester.widget<QuestionPreviewPage>(find.byType(QuestionPreviewPage));
    expect(preview.questions.single.id, 'a2');
    await _back(tester);
    await _tap(tester, find.textContaining('练习 1 题'));
    expect(request!.questions.single.id, 'a2');
    await _back(tester);
    await _tap(tester, _row(_b));
    expect(find.text('Demo b1'), findsOneWidget);
    final due = store.learning.states['b1']!.due;
    await _tap(tester, find.byTooltip('移出错题本，保留复习排期'));
    expect(find.text('还没有错题'), findsOneWidget);
    expect(store.learning.states['b1']!.due, due);
    expect(store.learning.attempts, hasLength(4));
    await _back(tester);
    expect(_row(_b), findsNothing);
    expect(find.text('错题 2'), findsOneWidget);
    await _tap(tester, find.text('收藏 1'));
    expect(find.text('Demo b1'), findsOneWidget);
    await _tap(tester, find.text('疑问题 1'));
    expect(find.text('Demo c1'), findsOneWidget);
    await _tap(tester, find.text('笔记 1'));
    expect(find.text('Demo a2'), findsOneWidget);
    await _tap(tester, find.text('错题 2'));
    expect(_row(_a), findsOneWidget);
    expect(find.textContaining('Demo '), findsNothing);
  });

  testWidgets(
      'English dark notebook supports large text at 320 and direct favorites entry',
      (tester) async {
    await _open(tester, (_) async {}, large: true, tab: '收藏');
    expect(find.text('Saved 1'), findsOneWidget);
    await _tap(tester, find.text('Incorrect 3'));
    expect(find.text('Mistakes by subject'), findsOneWidget);
    await _tap(tester, _row(_a));
    expect(find.text('2 questions'), findsOneWidget);
    await _tap(tester, find.text('Filter'));
    expect(find.text('Hide filters'), findsOneWidget);
    await _back(tester);
    expect(_row(_a), findsOneWidget);
  });
}
