import 'package:flutter/material.dart';
import '../../app/shared.dart';
import '../../app/motion.dart';
import '../../models.dart';
import '../compliance/filing_footer.dart';
import '../practice/practice_request.dart';
import 'today_plan.dart';

class TodayPage extends StatelessWidget {
  final TodayPlan plan;
  final VoidCallback onPlan, onQuickPractice, onReviewYesterday, onCustom;
  final void Function(Map<String, dynamic>) onResume;
  final Future<void> Function(String mode) onModeChanged;
  final VoidCallback onCheckin;
  final StartPractice onStart;
  const TodayPage(
      {super.key,
      required this.plan,
      required this.onPlan,
      required this.onQuickPractice,
      required this.onReviewYesterday,
      required this.onCustom,
      required this.onResume,
      required this.onModeChanged,
      required this.onCheckin,
      required this.onStart});
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final review = plan.review;
    final justWrong = review.justWrong;
    final repeated = review.repeated;
    final corrections = [...justWrong, ...repeated].take(10).toList();
    final drafts = plan.sortedDrafts;
    final planDraft = drafts.where((d) => d['kind'] == 'today').firstOrNull;
    final yesterdayDraft =
        drafts.where((d) => d['kind'] == 'yesterdayReview').firstOrNull;
    final yesterdayDraftRemaining =
        yesterdayDraft == null ? 0 : plan.remainingIn(yesterdayDraft);
    final yesterday = review.yesterday;
    final yesterdayWrong = review.yesterdayWrong;
    final dueCount = review.dueCount;
    final remaining = plan.remainingNew;
    final newCount = remaining.length;
    final todayTotal = plan.total;
    // A rebuilt plan may contain only the remaining new questions. Its
    // length and the resumed set are both independent of the daily target.
    final learned = plan.store.todayNewCount;
    final goal = plan.store.dailyNewLimit;
    final newMinutes = TodayPlan.estimate(newCount);
    final quick = planDraft == null && store.dailyPlan?['mode'] == store.mode
        ? plan.quickSet(remaining)
        : const <Question>[];
    final quickMinutes = TodayPlan.estimate(quick.length);
    return PageBody(children: [
      _intro(context),
      box(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _planHeader(context, review.streak),
        const SizedBox(height: 12),
        Text(
            usesEnglish
                ? 'Daily new-question goal · $learned / $goal'
                : '今日新题目标 $learned / $goal 题',
            style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Text(usesEnglish
            ? 'New questions left in this plan · $newCount · ~$newMinutes min'
            : '本轮新题剩 $newCount 题 · 约 $newMinutes 分钟'),
        const SizedBox(height: 12),
        Semantics(
            container: true,
            child: LinearProgressIndicator(
                value: goal <= 0 ? 0 : (learned / goal).clamp(0.0, 1.0),
                minHeight: 6,
                borderRadius: BorderRadius.circular(4))),
        const SizedBox(height: 10),
        Text(
            usesEnglish
                ? 'Due across the bank · $dueCount'
                : '全库待复习 $dueCount 题',
            style: TextStyle(color: colors.onSurfaceVariant)),
        const SizedBox(height: 14),
        SizedBox(
            width: double.infinity,
            child: PressFeedback(
                child: FilledButton.icon(
                    key: const ValueKey('today-plan-action'),
                    onPressed:
                        todayTotal == 0 && planDraft == null ? null : onPlan,
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: Text(planDraft != null
                        ? _resumeLabel(planDraft)
                        : tr(learned > 0
                            ? '继续今日计划 · 剩余 $newCount 题'
                            : '开始今日计划 · $newCount 题'))))),
        if (quick.isNotEmpty)
          TextButton.icon(
              key: const ValueKey('today-quick-practice'),
              onPressed: onQuickPractice,
              icon: const Icon(Icons.bolt_outlined, size: 19),
              label: Text(usesEnglish
                  ? 'Quick practice · ${quick.length} questions · ~$quickMinutes min'
                  : '直接速刷 ${quick.length} 题 · 约 $quickMinutes 分钟')),
        const SizedBox(height: 22),
        Divider(color: colors.outlineVariant, height: 1),
        const SizedBox(height: 16),
        Wrap(
            spacing: 7,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Icon(Icons.replay_outlined, color: colors.primary, size: 20),
              Text(tr('昨日巩固'),
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w700)),
            ]),
        const SizedBox(height: 10),
        SizedBox(
            width: double.infinity,
            child: PressFeedback(
                child: OutlinedButton.icon(
                    onPressed: yesterday.isEmpty && yesterdayDraft == null
                        ? null
                        : onReviewYesterday,
                    icon: const Icon(Icons.replay_outlined),
                    label: Text(tr(yesterdayDraft != null
                        ? '继续昨日复习 · 剩余 $yesterdayDraftRemaining 题'
                        : '复习昨日题目 · ${yesterday.length} 题'))))),
        if (yesterdayDraft == null && yesterday.isNotEmpty)
          Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                  usesEnglish
                      ? 'Review all ${yesterday.length} questions or just the ${yesterdayWrong.length} you missed yesterday.'
                      : '可选择复习昨日全部 ${yesterday.length} 题或昨日错题 ${yesterdayWrong.length} 题。',
                  style:
                      TextStyle(fontSize: 12, color: colors.onSurfaceVariant))),
        if (corrections.isNotEmpty)
          TextButton.icon(
              onPressed: () => onStart(PracticeRequest(corrections,
                  review: true, label: '优先订正 · 错题巩固')),
              icon: const Icon(Icons.replay_circle_filled_outlined),
              label: Text(usesEnglish
                  ? 'Review mistakes · ${corrections.length}'
                  : '订正错题 · ${corrections.length} 题')),
      ])),
      for (final draft in drafts.where((d) => !identical(d, planDraft))) ...[
        const SizedBox(height: 12),
        box(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(draft['label'] as String? ?? '上次练习'),
          Text(tr('剩余 ${plan.remainingIn(draft)} 题 · ${{
                'deep': '逐题深度',
                'batch': '批量练习',
                'speed': '速刷'
              }[draft['practiceMode']] ?? '练习'}')),
          if (draft['legacy'] == true)
            Text(tr('旧版记录仅保留题目，答案未记录。'), style: TextStyle(fontSize: 12)),
          TextButton.icon(
              onPressed: () => onResume(draft),
              icon: const Icon(Icons.play_circle_outline),
              label: Text(tr('继续上次练习')))
        ])),
      ],
      const FilingFooter(),
    ]);
  }

  String _resumeLabel(Map<String, dynamic> draft) {
    final left = plan.remainingIn(draft);
    final mode = switch (draft['practiceMode']) {
      'speed' => usesEnglish ? 'speed practice' : '速刷',
      'deep' => usesEnglish ? 'in-depth practice' : '逐题练习',
      'batch' => usesEnglish ? 'batch practice' : '批量练习',
      _ => usesEnglish ? 'last session' : '练习',
    };
    final action = usesEnglish ? 'Resume $mode' : '继续上次$mode';
    if (left == 0) return action;
    return usesEnglish ? '$action · $left left' : '$action · 待答 $left 题';
  }

  Widget _intro(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final large = MediaQuery.textScalerOf(context).scale(14) > 20;
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 14),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('今天，学一点，记牢一点。'),
                style: TextStyle(
                    fontSize: ((MediaQuery.sizeOf(context).width - 130) / 12)
                        .clamp(15.0, 20.0),
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(tr(store.catalog.countLabel),
                style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant)),
          ]),
        ),
        const SizedBox(width: 8),
        PressFeedback(
          child: large
              ? IconButton.outlined(
                  key: const ValueKey('daily-checkin-action'),
                  tooltip: tr('每日签到 · 查看日历与连续签到'),
                  onPressed: onCheckin,
                  icon: const Icon(Icons.calendar_month_outlined))
              : OutlinedButton.icon(
                  key: const ValueKey('daily-checkin-action'),
                  style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10)),
                  onPressed: onCheckin,
                  icon: const Icon(Icons.calendar_month_outlined, size: 18),
                  label: Text(usesEnglish ? 'Check in' : '签到')),
        )
      ]),
    );
  }

  Widget _planHeader(BuildContext context, int streak) {
    final colors = Theme.of(context).colorScheme;
    final current = store.mode;
    final modeLabel = usesEnglish
        ? switch (current) {
            '考研' => 'Postgrad',
            '本科期末' => 'Finals',
            '执医' => 'Licensing',
            _ => current,
          }
        : current;
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        children: [
          Wrap(
            spacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(tr('今日计划'),
                  style: const TextStyle(
                      fontSize: 22, fontWeight: FontWeight.w800)),
              PopupMenuButton<String>(
                key: const ValueKey('today-track'),
                initialValue: current,
                tooltip: usesEnglish ? 'Change study track' : '切换学习方向',
                position: PopupMenuPosition.under,
                onSelected: onModeChanged,
                itemBuilder: (_) => [
                  for (final mode in ['考研', '本科期末', '执医'])
                    PopupMenuItem(value: mode, child: Text(tr(mode))),
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.primary.withAlpha(18),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(10, 6, 5, 6),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Flexible(
                            child: Text(modeLabel,
                                style: TextStyle(
                                    color: colors.primary,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600))),
                        Icon(Icons.keyboard_arrow_down_rounded,
                            size: 20, color: colors.primary)
                      ]),
                    ),
                  ),
                ),
              ),
            ],
          ),
          Wrap(
            spacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton.icon(
                key: const ValueKey('today-custom'),
                style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 4)),
                onPressed: onCustom,
                icon: const Icon(Icons.tune, size: 17),
                label: Text(tr('自定义练习')),
              ),
              Text(tr('连续学习 $streak 天'),
                  style:
                      TextStyle(fontSize: 12, color: colors.onSurfaceVariant)),
            ],
          )
        ],
      ),
    );
  }
}
