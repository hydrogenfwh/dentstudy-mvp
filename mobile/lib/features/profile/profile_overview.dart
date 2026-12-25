import 'package:flutter/material.dart';

import '../../app/shared.dart';
import '../../store.dart';
import '../today/today_plan.dart';
import 'settings_page.dart';
import 'user_avatar.dart';

/// Only report what this account's event sync can confirm. A practice
/// checkpoint is local even when the associated answer has been synced.
String progressLabel(StudyStore source, {required bool english}) {
  final count = source.pending.length;
  if (source.needsSignIn) {
    return english
        ? 'Progress is on this device. Sign back into the same account to sync.'
        : '进度保存在本机，请重新登录原账号同步。';
  }
  if (source.token.isEmpty || source.userId == 'guest') {
    return english
        ? 'Guest progress stays on this device. Signing in won’t merge it.'
        : '进度仅保存在本机，登录后不会自动合并。';
  }
  final local = english ? 'Checkpoints stay on this device' : '练习断点仅存本机';
  if (source.syncing) {
    return english ? 'Syncing records · $local' : '正在同步记录 · $local';
  }
  final failed = source.lastSyncResult == StudySyncResult.failed;
  final network = source.lastSyncResult == StudySyncResult.connectionFailed;
  if (failed || network) {
    final issue = english
        ? (network ? 'Connection failed' : 'Sync incomplete')
        : (network ? '连接失败' : '同步未完成');
    final saved = english
        ? (count > 0
            ? '$count pending on this device'
            : 'Progress saved locally')
        : (count > 0 ? '$count 条待同步，进度保存在本机' : '进度保存在本机');
    return '$issue · $saved';
  }
  if (count > 0) {
    return english ? '$count pending · $local' : '$count 条记录待同步 · $local';
  }
  if (source.lastSyncResult == StudySyncResult.completed) {
    return english ? 'Last sync succeeded · $local' : '上次同步成功 · $local';
  }
  return english
      ? 'Progress saved locally. Sync status unknown.'
      : '进度保存在本机，尚未确认同步状态。';
}

class ProfileOverview extends StatelessWidget {
  final Map<String, dynamic> profile;
  final Widget accountAction;
  final VoidCallback onPractice;
  const ProfileOverview({
    super.key,
    required this.profile,
    required this.accountAction,
    required this.onPractice,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final signedIn = store.token.isNotEmpty;
    final nickname = (profile['nickname'] as String? ?? '').trim();
    final school = (profile['university'] as String? ?? '').trim();
    final name = store.needsSignIn
        ? tr('登录已过期')
        : !signedIn
            ? (usesEnglish ? 'Guest' : '访客同学')
            : nickname.isNotEmpty
                ? nickname
                : (usesEnglish ? 'Signed in' : '已登录');
    final identity = signedIn
        ? [
            if (nickname.isNotEmpty) usesEnglish ? 'Signed in' : '已登录',
            if (school.isNotEmpty)
              school
            else if (store.email.isNotEmpty)
              store.email,
          ].join(' · ')
        : (store.needsSignIn ? store.email : '');
    final plan = TodayPlan(store);
    final draft = plan.nextDraft;
    final remaining = draft == null ? 0 : plan.remainingIn(draft);
    final detail = draft == null
        ? (usesEnglish ? 'Today’s plan' : '今日计划')
        : remaining > 0
            ? (usesEnglish ? '$remaining remaining' : '剩余 $remaining 题')
            : (usesEnglish ? 'Saved session' : '已保存的练习');
    final practice = draft == null
        ? (usesEnglish ? 'Start practice' : '开始练习')
        : (usesEnglish ? 'Resume' : '继续练习');
    final limit = store.dailyNewLimit;
    final large = MediaQuery.textScalerOf(context).scale(14) > 18;
    final recovery = store.needsSignIn ||
        (signedIn &&
            !store.syncing &&
            (store.pending.isNotEmpty ||
                store.lastSyncResult == StudySyncResult.failed ||
                store.lastSyncResult == StudySyncResult.connectionFailed));
    final statusColor = recovery
        ? (colors.brightness == Brightness.dark
            ? const Color(0xfff4c67b)
            : const Color(0xff89510d))
        : colors.onSurfaceVariant;
    final identityRow = Row(children: [
      UserAvatar(
          value: profile['avatar'] as String? ?? 'book',
          radius: 24,
          vip: profile['isVip'] == true),
      const SizedBox(width: 12),
      Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontSize: 20,
                height: 1.24,
                fontWeight: FontWeight.w700,
                color: colors.onSurface)),
        if (identity.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(identity,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant)),
        ]
      ])),
      if (signedIn || !large) accountAction,
    ]);
    return box(
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      identityRow,
      if (!signedIn && large)
        Align(alignment: Alignment.centerLeft, child: accountAction),
      const SizedBox(height: 12),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(
            store.syncing
                ? Icons.sync_rounded
                : recovery
                    ? Icons.sync_problem_outlined
                    : Icons.save_outlined,
            size: 18,
            color: statusColor),
        const SizedBox(width: 7),
        Expanded(
            child: Text(progressLabel(store, english: usesEnglish),
                key: const ValueKey('profile-progress-status'),
                style:
                    TextStyle(fontSize: 13, height: 1.42, color: statusColor))),
      ]),
      const Divider(height: 30),
      LayoutBuilder(builder: (context, constraints) {
        final narrow =
            large || constraints.maxWidth < (usesEnglish ? 330 : 225);
        final primary = FilledButton.icon(
          key: const ValueKey('profile-practice-action'),
          onPressed: onPractice,
          style: FilledButton.styleFrom(
              minimumSize: const Size(0, 46),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9)),
          icon: const Icon(Icons.play_arrow_rounded, size: 21),
          label: Text(practice),
        );
        final goals = OutlinedButton.icon(
          key: const ValueKey('profile-goals-action'),
          onPressed: () => showDailyGoals(context),
          style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 46),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9)),
          icon: const Icon(Icons.flag_outlined, size: 18),
          label: Text(usesEnglish ? 'Daily goal' : '每日目标'),
        );
        final goalLabel = usesEnglish ? 'New limit: $limit' : '新题上限 $limit 题';
        Widget caption(String title) => Text(title,
            textAlign: TextAlign.center,
            style: TextStyle(
                color: colors.onSurfaceVariant, fontSize: 12, height: 1.4));
        if (narrow) {
          return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                primary,
                const SizedBox(height: 5),
                caption(detail),
                const SizedBox(height: 12),
                goals,
                const SizedBox(height: 5),
                caption(goalLabel),
              ]);
        }
        return Column(children: [
          Row(children: [
            Expanded(child: primary),
            const SizedBox(width: 12),
            Expanded(child: goals)
          ]),
          const SizedBox(height: 7),
          Row(children: [
            Expanded(child: caption(detail)),
            const SizedBox(width: 12),
            Expanded(child: caption(goalLabel))
          ]),
        ]);
      }),
    ]));
  }
}
