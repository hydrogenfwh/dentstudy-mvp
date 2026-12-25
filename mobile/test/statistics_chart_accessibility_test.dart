import 'package:dentstudy/app/shared.dart' as app;
import 'package:dentstudy/features/statistics/statistics_page.dart';
import 'package:dentstudy/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('seven-day chart fits iPad accessibility text after an answer',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(834, 1210);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    app.store
      ..questions = [
        Question({
          'id': 'chart-question',
          'subject': '口腔修复学',
          'chapter': '第一章',
          'answer': 'A',
        })
      ]
      ..events = [
        {
          'id': 'chart-attempt',
          'at': DateTime.now().toUtc().toIso8601String(),
          'questionId': 'chart-question',
          'kind': 'review',
          'value': {'answer': 'A', 'grade': 'mastered'},
        }
      ];

    await tester.pumpWidget(MaterialApp(
      theme:
          ThemeData(brightness: Brightness.dark, platform: TargetPlatform.iOS),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(2.5)),
        child: child!,
      ),
      home: Scaffold(body: StatisticsPage(onStart: (_) async {})),
    ));
    final todayLabel = app.store.today.substring(5);
    await tester.scrollUntilVisible(find.text(todayLabel), 140);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text(todayLabel), findsOneWidget);
    expect(find.text('0'), findsNWidgets(6));
  });
}
