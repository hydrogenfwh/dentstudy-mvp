import 'dart:math';
import 'package:flutter/material.dart';
import '../../app/shared.dart';
import '../../models.dart';
import '../practice/practice_request.dart';
import 'learning_metrics.dart';

class StatisticsPage extends StatelessWidget {
  final StartPractice onStart;
  const StatisticsPage({super.key, required this.onStart});

  @override
  Widget build(BuildContext context) {
    final state = store.learning;
    final metrics = LearningMetrics(state, store.questions);
    final today = DateTime.parse('${store.today}T00:00:00Z');
    final days = List.generate(
        7,
        (i) => today
            .subtract(Duration(days: 6 - i))
            .toIso8601String()
            .substring(0, 10));
    final monday = days[7 - today.weekday];
    final dailyQuestions = {for (final day in days) day: <String>{}};
    final dailySeconds = <String, int>{};
    final weeklyQuestions = <String>{};
    var graded = 0, correct = 0;
    for (final attempt in state.attempts) {
      final day = dayOf(DateTime.parse(attempt['at']));
      final id = attempt['questionId'];
      if (id is String) dailyQuestions[day]?.add(id);
      if (day.compareTo(monday) < 0 || !dailyQuestions.containsKey(day))
        continue;
      if (id is String) weeklyQuestions.add(id);
      if (attempt['correct'] != null) {
        graded++;
        if (attempt['correct'] == true) correct++;
      }
    }
    // Duration belongs to the start date of a session, even after resuming it.
    for (final session in store.sessions.followedBy(store.drafts.values)) {
      if (session['startedAt'] == null) continue;
      final day = dayOf(DateTime.parse(session['startedAt']));
      if (!dailyQuestions.containsKey(day)) continue;
      dailySeconds[day] =
          (dailySeconds[day] ?? 0) + (session['elapsedSeconds'] as int? ?? 0);
    }
    final times =
        dailySeconds.entries.where((e) => e.key.compareTo(monday) >= 0);
    final seconds = times.fold<int>(0, (sum, e) => sum + e.value);
    final colors = Theme.of(context).colorScheme;
    final summary = [
      ('${weeklyQuestions.length}', '本周题数（去重）'),
      (
        LearningMetrics.percent(graded == 0 ? null : correct / graded),
        '客观题正确率（按次）'
      ),
      (times.isEmpty ? '未记录' : '${seconds ~/ 60}分${seconds % 60}秒', '本周本机会话用时'),
      ('${metrics.streak} 天', '连续学习'),
    ];
    return PageBody(children: [
      const SizedBox(height: 18),
      box(_SevenDayChart(
        days: days,
        counts: [for (final day in days) dailyQuestions[day]!.length],
        seconds: [for (final day in days) dailySeconds[day] ?? 0],
      )),
      const SizedBox(height: 16),
      box(LayoutBuilder(builder: (context, constraints) {
        final space = constraints.maxWidth;
        final font = MediaQuery.textScalerOf(context).scale(12);
        final columns = space >= 52 * font
            ? 4
            : space >= 17 * font
                ? 2
                : 1;
        return Wrap(
          spacing: 12,
          runSpacing: 20,
          children: [
            for (final item in summary)
              SizedBox(
                width: (space - (columns - 1) * 12) / columns,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr(item.$2),
                        style: TextStyle(
                            fontSize: space < 260 ? 11 : 12,
                            color: colors.onSurfaceVariant)),
                    const SizedBox(height: 4),
                    Text(tr(item.$1),
                        style: TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w700,
                            color: colors.primary)),
                  ],
                ),
              ),
          ],
        );
      })),
      const SizedBox(height: 10),
      Text(
          usesEnglish
              ? 'Weeks start Monday, Beijing time. Time on this device is counted on the session start date.'
              : '本周从北京时间周一算起。用时仅统计本机记录，计入练习开始当天。',
          style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant)),
    ]);
  }
}

class _SevenDayChart extends StatefulWidget {
  final List<String> days;
  final List<int> counts, seconds;
  const _SevenDayChart(
      {required this.days, required this.counts, required this.seconds});

  @override
  State<_SevenDayChart> createState() => _SevenDayChartState();
}

class _SevenDayChartState extends State<_SevenDayChart> {
  bool byTime = false;

  String _label(int value) {
    if (!byTime || value == 0) return '$value';
    return value < 60 ? '<1' : '${value ~/ 60}';
  }

  @override
  Widget build(BuildContext context) {
    final values = byTime ? widget.seconds : widget.counts;
    final maximum = values.fold<int>(0, max);
    final colors = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
          width: double.infinity,
          child: Wrap(
            spacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(tr('近 7 天'),
                  style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w700)),
              Wrap(spacing: 6, children: [
                for (final time in [false, true])
                  ChoiceChip(
                    key: ValueKey(time ? 'chart-time' : 'chart-questions'),
                    label: Text(time
                        ? (usesEnglish ? 'Minutes' : '分钟')
                        : (usesEnglish ? 'Questions' : '题数')),
                    selected: byTime == time,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => byTime = time),
                  ),
              ]),
            ],
          )),
      const SizedBox(height: 18),
      if (maximum == 0)
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Center(
              child: Text(
            byTime
                ? (usesEnglish
                    ? 'No study time recorded on this device.'
                    : '近 7 天本机暂无学习用时记录')
                : tr('近 7 天还没有作答记录'),
            style: TextStyle(color: colors.onSurfaceVariant),
          )),
        )
      else
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (var i = 0; i < 7; i++)
            Expanded(
                child: Semantics(
              label:
                  '${widget.days[i]}${usesEnglish ? ', ' : '，'}${byTime ? tr('${values[i] ~/ 60}分${values[i] % 60}秒') : usesEnglish ? '${values[i]} questions' : '${values[i]} 题'}',
              excludeSemantics: true,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(_label(values[i]),
                        style: const TextStyle(fontWeight: FontWeight.w600))),
                const SizedBox(height: 6),
                Container(
                  height: 100 * values[i] / maximum,
                  width: 20,
                  decoration: BoxDecoration(
                    color: colors.primary.withAlpha(i == 6 ? 255 : 105),
                    borderRadius: BorderRadius.circular(5),
                  ),
                ),
                const SizedBox(height: 8),
                FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      widget.days[i].substring(5),
                      style: TextStyle(
                          fontSize: 11,
                          color: i == 6
                              ? colors.primary
                              : colors.onSurfaceVariant),
                    )),
              ]),
            )),
        ]),
    ]);
  }
}
