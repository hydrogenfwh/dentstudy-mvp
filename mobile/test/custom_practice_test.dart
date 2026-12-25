import 'package:dentstudy/features/library/catalog.dart';
import 'package:dentstudy/app/shared.dart' as app;
import 'package:dentstudy/features/practice/custom_practice.dart';
import 'package:dentstudy/features/practice/practice_request.dart';
import 'package:dentstudy/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('chapter order supports imported chapter numbers beyond seventeen', () {
    const ordered = [
      '总论',
      '一、绪论',
      '第2章',
      '九、基础',
      '第十章',
      '十一、进阶',
      '第18章',
      '第十九章',
      '二十、重点',
      '第二十一章',
      '第32章',
      '综合练习',
    ];
    expect(QuestionCatalog.sortedChapters(ordered.reversed), ordered);
  });

  const chapters = ['十、专题', '二、基础', '综合练习', '第十章 进阶', '一、绪论'];
  PracticeRequest? result;
  final fields = find.byType(DropdownButtonFormField<String>);
  final start = find.byType(FilledButton);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    app.store.prefs = await SharedPreferences.getInstance();
    app.store.userId = 'guest';
    app.store.mode = '执医';
    app.store.events = [];
    app.store.pending = [];
    app.store.questions = [
      for (var i = 0; i < 50; i++)
        for (final subject in ['甲科', '乙科'])
          Question({
            'id': '$subject-$i',
            'subject': subject,
            'chapter': '考研目录',
            'chapterByMode': {
              '执医': subject == '甲科'
                  ? chapters[i % chapters.length]
                  : (i.isEven ? '二、基础' : '一、概述')
            },
            'modes': ['考研', '执医'],
            'isDemo': false,
            'answer': 'A',
            'stem': '练习 $i',
            'type': 'A1',
          })
    ];
    result = null;
  });

  Future<void> open(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () async {
                      result = await choosePractice(context);
                    },
                    child: const Text('打开'))))));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(fields, findsNWidgets(2));
  }

  Future<void> select(WidgetTester tester, int index, String title) async {
    await tester.tap(fields.at(index));
    await tester.pumpAndSettle();
    await tester.tap(find.text(title).last);
    await tester.pumpAndSettle();
  }

  DropdownButton<String> chapterMenu(WidgetTester tester) => tester
      .widget<DropdownButton<String>>(find.byType(DropdownButton<String>).last);

  Future<void> begin(WidgetTester tester) async {
    await tester.ensureVisible(start);
    await tester.tap(start);
    await tester.pumpAndSettle();
    expect(result!.questions, hasLength(10));
  }

  testWidgets('choose a subject first, or explicitly start across all subjects',
      (tester) async {
    await open(tester);
    expect(chapterMenu(tester).onChanged, isNull);
    expect(tester.widget<FilledButton>(start).onPressed, isNull);
    await select(tester, 0, '全部学科');
    expect(chapterMenu(tester).onChanged, isNull);
    await begin(tester);
    expect(result!.questions.map((q) => q.subject).toSet(), {'甲科', '乙科'});
  });

  testWidgets(
      'sort mapped chapters numerically and reset when switching subjects',
      (tester) async {
    await open(tester);
    await select(tester, 0, '甲科');
    final menu = chapterMenu(tester);
    expect(menu.onChanged, isNotNull);
    expect(find.text('全部章节'), findsOneWidget);
    final titles = menu.items!.skip(1).map((e) => e.value).toList();
    expect(titles.take(2), ['一、绪论', '二、基础']);
    expect(titles.skip(2).take(2), unorderedEquals(['十、专题', '第十章 进阶']));
    expect(titles.last, '综合练习');
    expect(titles, hasLength(5));

    await select(tester, 1, '二、基础');
    await select(tester, 0, '乙科');
    expect(find.text('全部章节'), findsOneWidget);
    expect(chapterMenu(tester).value, menu.value);
    expect(chapterMenu(tester).items!.skip(1).map((e) => e.value),
        ['一、概述', '二、基础']);
    await select(tester, 1, '二、基础');
    await begin(tester);
    expect(
        result!.questions
            .every((q) => q.subject == '乙科' && q.chapter == '二、基础'),
        isTrue);
  });
}
