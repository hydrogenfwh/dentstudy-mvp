import 'package:flutter/material.dart';
import '../../app/shared.dart' show box, heading, safely, tr, usesEnglish;
import '../../models.dart' show dayOf;
import '../statistics/learning_metrics.dart';
import 'session_journal.dart';

enum PracticeAction { mistakes, next, home }

// Only a canonical study day can be presented as a scheduled review.
String? _reviewDay(String? value) {
  if (value == null || value.length != 10) return null;
  final date = DateTime.tryParse('${value}T00:00:00Z');
  return date?.toIso8601String().substring(0, 10) == value ? value : null;
}

String questionReviewText(String? due, String today) {
  final date = _reviewDay(due);
  if (date == null) return usesEnglish ? 'No review scheduled' : '暂无复习日期';
  final order = date.compareTo(today);
  if (order < 0) return usesEnglish ? 'Overdue since $date' : '已到期 · 原定 $date';
  if (order == 0) return usesEnglish ? 'Due today · $date' : '今日到期 · $date';
  return usesEnglish ? 'Next review · $date' : '下次复习 · $date';
}

class SessionSummary extends StatefulWidget {
  final SessionJournal journal;
  const SessionSummary({super.key, required this.journal});

  @override
  State<SessionSummary> createState() => _SessionSummaryState();
}

class _SessionSummaryState extends State<SessionSummary> {
  SessionJournal get journal => widget.journal;

  @override
  void initState() {
    super.initState();
    if (journal.completed) return;
    // Recovery can find every review event on disk even if the app closed
    // before the completed history record was written.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) safely(context, journal.finish);
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = journal.store;
    final recorded =
        store.sessions.where((s) => s['id'] == journal.id).firstOrNull ??
            journal.data;
    final ids = Set<String>.from(recorded['eventIds'] ?? []);
    final attempts =
        store.learning.attempts.where((a) => ids.contains(a['id'])).toList();
    final objective = attempts.where((a) => a['correct'] != null).toList();
    final wrongIds = attempts
        .where((a) => a['correct'] == false || a['grade'] == 'wrong')
        .map((a) => a['questionId'])
        .toSet();
    final completed = attempts.map((a) => a['questionId']).toSet().length;
    final accuracy = objective.isEmpty
        ? (usesEnglish ? 'No objective questions' : '本次没有客观题')
        : '${usesEnglish ? 'Objective accuracy: ' : '客观题正确率 '}${LearningMetrics.percent(objective.where((a) => a['correct'] == true).length / objective.length)}';
    final groups = <String, List<Map<String, dynamic>>>{};
    final byId = {for (final q in journal.questions) q.id: q};
    for (final a in objective) {
      final q = byId[a['questionId']];
      if (q != null)
        groups
            .putIfAbsent(
                '${tr(q.subject)} · ${q.chapterFor(store.mode)}', () => [])
            .add(a);
    }
    final now = DateTime.now();
    final today = dayOf(now);
    final learning = store.learning;
    final bankDue = learning.due(store.questions, now).length;
    var overdue = 0, dueToday = 0;
    String? next;
    for (final id in byId.keys) {
      final date = _reviewDay(learning.states[id]?.due);
      if (date == null) continue;
      final order = date.compareTo(today);
      if (order < 0) {
        overdue++;
      } else if (order == 0) {
        dueToday++;
      } else if (next == null || date.compareTo(next) < 0) {
        next = date;
      }
    }
    final dueNow = overdue + dueToday;
    final label = journal.data['label'] as String? ?? '练习';
    final subtitle = journal.data['kind'] != 'today'
        ? label
        : switch (label) {
            '今日速刷' || 'Quick practice' => usesEnglish ? 'Quick practice' : '速刷',
            '今日计划 · 新题' => usesEnglish ? 'New questions' : '新题练习',
            _ => label,
          };
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      heading('本次练习完成', sub: subtitle),
      box(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr('完成 $completed 题'),
            style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        Text(usesEnglish
            ? '$accuracy · ${wrongIds.length} incorrect'
            : '$accuracy · 错题 ${wrongIds.length} 题'),
        Text(usesEnglish
            ? 'Study time: ${journal.seconds ~/ 60} min ${journal.seconds % 60} sec'
            : '学习用时 ${journal.seconds ~/ 60} 分 ${journal.seconds % 60} 秒'),
        if (journal.data['legacy'] == true) Text(tr('旧版未记录的答案和用时不计入本次统计。')),
        const SizedBox(height: 12),
        if (dueNow > 0) ...[
          Text(
              usesEnglish
                  ? 'Review $dueNow from this set now'
                  : '本组先复习 $dueNow 题',
              style: const TextStyle(fontWeight: FontWeight.w600)),
          Text(usesEnglish
              ? '$overdue overdue · $dueToday due today'
              : '此前到期 $overdue 题 · 今日到期 $dueToday 题'),
        ],
        if (next != null)
          Text(usesEnglish
              ? 'Next review for this set · $next'
              : '本组下次复习 · $next')
        else if (dueNow == 0)
          Text(usesEnglish ? 'No review scheduled for this set' : '本组暂无复习日期'),
        Text(usesEnglish
            ? 'Due across the bank · $bankDue${dueNow > 0 ? ' (including this set)' : ''}'
            : '全库待复习 $bankDue 题${dueNow > 0 ? '（含本组）' : ''}'),
      ])),
      heading('本次薄弱章节'),
      if (!groups.values.any(
          (a) => a.where((v) => v['correct'] == true).length / a.length < .8))
        Text(tr('本次暂无低于 80% 的客观题章节。'))
      else
        for (final e in groups.entries)
          if (e.value.where((a) => a['correct'] == true).length /
                  e.value.length <
              .8)
            ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(e.key),
                subtitle: Text(usesEnglish
                    ? 'Accuracy ${LearningMetrics.percent(e.value.where((a) => a['correct'] == true).length / e.value.length)} · Attempts in this set ${e.value.length}'
                    : '正确率 ${LearningMetrics.percent(e.value.where((a) => a['correct'] == true).length / e.value.length)} · 本次 ${e.value.length} 次作答')),
      const SizedBox(height: 24),
      Wrap(spacing: 10, runSpacing: 10, children: [
        OutlinedButton(
            onPressed: wrongIds.isEmpty
                ? null
                : () => _act(context, PracticeAction.mistakes),
            child: Text(usesEnglish
                ? 'Review ${wrongIds.length} incorrect'
                : '复习错题 ${wrongIds.length}')),
        FilledButton(
            onPressed: () => _act(context, PracticeAction.next),
            child: Text(tr('继续学习'))),
        TextButton(
            onPressed: () => _act(context, PracticeAction.home),
            child: Text(tr('返回今日'))),
      ])
    ]);
  }

  void _act(BuildContext context, PracticeAction action) =>
      safely(context, () async {
        await journal.finish();
        if (context.mounted && ModalRoute.of(context)?.isCurrent == true) {
          await Navigator.maybePop(context, action);
        }
      });
}
