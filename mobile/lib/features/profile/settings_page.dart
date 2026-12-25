import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../../app/shared.dart';
import '../../app/language_selector.dart';
import '../assistant/livliv_window_stub.dart'
    if (dart.library.js_interop) '../assistant/livliv_window_web.dart';
import 'appearance_settings.dart';
import 'policy_page.dart';
import 'account_deletion_page.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _scrollController = ScrollController(keepScrollOffset: false);
  bool _leaderboardParticipation = true;
  bool _loadingLeaderboardParticipation = false;

  @override
  void initState() {
    super.initState();
    _loadLeaderboardParticipation();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadLeaderboardParticipation() async {
    if (store.token.isEmpty ||
        store.baseUrl.trim().isEmpty ||
        _loadingLeaderboardParticipation) {
      return;
    }
    final accountId = store.userId;
    setState(() => _loadingLeaderboardParticipation = true);
    try {
      final board = await store.stoneLeaderboard('all');
      if (!mounted || store.userId != accountId) return;
      final me = Map<String, dynamic>.from(
          board['me'] as Map? ?? const <String, dynamic>{});
      setState(() => _leaderboardParticipation = me['participating'] != false);
    } catch (_) {
      // Ranking privacy is an optional preference.  Keep the default-on UI
      // usable during a rolling deployment or a temporary network outage.
    } finally {
      if (mounted && store.userId == accountId) {
        setState(() => _loadingLeaderboardParticipation = false);
      }
    }
  }

  Future<void> _setLeaderboardParticipation(bool enabled) async {
    if (_loadingLeaderboardParticipation) return;
    final accountId = store.userId;
    setState(() => _loadingLeaderboardParticipation = true);
    try {
      final result = await store.setStoneLeaderboardParticipation(enabled);
      if (!mounted || store.userId != accountId) return;
      setState(() => _leaderboardParticipation = result['enabled'] != false);
    } catch (exception) {
      if (mounted) {
        message(context,
            exception.toString().replaceFirst(RegExp(r'^Exception:\s*'), ''));
      }
    } finally {
      if (mounted && store.userId == accountId) {
        setState(() => _loadingLeaderboardParticipation = false);
      }
    }
  }

  String _companionName(String name) =>
      usesEnglish && name == '咕嘎' ? 'Guga' : tr(name);

  Widget _optionButtons({
    required String prefix,
    required Map<String, String> options,
    required String selected,
    required Future<void> Function(String) select,
  }) =>
      LayoutBuilder(builder: (context, size) {
        final colors = Theme.of(context).colorScheme;
        final textSize = MediaQuery.textScalerOf(context).scale(14);
        const gap = 8.0;
        final minWidth = (usesEnglish ? 7.5 : 4.0) * textSize + 20;
        final columns = size.maxWidth >= options.length * (minWidth + gap) - gap
            ? options.length
            : options.length.isEven && size.maxWidth >= 2 * minWidth + gap
                ? 2
                : 1;
        final width = (size.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(spacing: gap, runSpacing: gap, children: [
          for (final entry in options.entries)
            SizedBox(
              width: width,
              child: Semantics(
                selected: selected == entry.key,
                inMutuallyExclusiveGroup: true,
                child: OutlinedButton(
                  key: ValueKey('$prefix-${entry.key}'),
                  style: OutlinedButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                    visualDensity: VisualDensity.standard,
                    minimumSize: const Size(0, 44),
                    foregroundColor: selected == entry.key
                        ? colors.onPrimary
                        : colors.onSurface,
                    backgroundColor:
                        selected == entry.key ? colors.primary : null,
                    side: BorderSide(
                        color: selected == entry.key
                            ? colors.primary
                            : colors.outlineVariant),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () => safely(context, () => select(entry.key)),
                  child: Text(entry.value, textAlign: TextAlign.center),
                ),
              ),
            ),
        ]);
      });

  Widget _companionSettings(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final hint = TextStyle(fontSize: 12, color: colors.onSurfaceVariant);
    return Padding(
        padding:
            const EdgeInsetsDirectional.only(start: 36, top: 10, bottom: 8),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Column(
              key: const ValueKey('companion-appearance-setting'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(tr('搭子形象')),
                const SizedBox(height: 8),
                _optionButtons(
                    prefix: 'companion',
                    options: {
                      'dafeiyu': tr('大肥鱼'),
                      'xiaochi': tr('小齿'),
                      'guga': _companionName('咕嘎'),
                      if (kIsWeb) 'livliv-preview': 'LivLiv',
                    },
                    selected: store.companionAppearance,
                    select: store.setCompanionAppearance),
                if (kIsWeb)
                  TextButton.icon(
                      style: TextButton.styleFrom(
                          alignment: AlignmentDirectional.centerStart,
                          padding: const EdgeInsets.symmetric(vertical: 8)),
                      icon: const Icon(Icons.record_voice_over_outlined),
                      label: Text(tr('进入 LivLiv 互动空间')),
                      onPressed: openLivLivConversation),
                const SizedBox(height: 4),
                Text(tr('搭子形象保存在这台设备上。'), style: hint)
              ]),
          if (kIsWeb && store.usesDafeiyu) ...[
            const SizedBox(height: 16),
            Column(
                key: const ValueKey('dafeiyu-voice-setting'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(tr('大肥鱼互动语音')),
                  const SizedBox(height: 8),
                  _optionButtons(
                      prefix: 'dafeiyu-voice',
                      options: {
                        'manual': tr('手动播放'),
                        'auto': tr('自动播放'),
                        'off': tr('关闭语音')
                      },
                      selected: store.dafeiyuVoiceMode,
                      select: store.setDafeiyuVoiceMode),
                  const SizedBox(height: 6),
                  Text(tr('互动台词可点气泡中的喇叭播放；自动播放受浏览器设置影响。语音来源：尹紫鹭幻想社。'),
                      style: hint),
                ]),
          ]
        ]));
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: store,
      builder: (context, _) => Scaffold(
          appBar: AppBar(title: Text(tr('设置'))),
          body: PageBody(controller: _scrollController, children: [
            LayoutBuilder(builder: (context, constraints) {
              final colors = Theme.of(context).colorScheme;
              final learning = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    heading(tr('学习设置')),
                    box(Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ListTile(
                              contentPadding: EdgeInsets.zero,
                              visualDensity: VisualDensity.standard,
                              horizontalTitleGap: 12,
                              minLeadingWidth: 24,
                              leading: Icon(Icons.flag_outlined,
                                  color: colors.primary),
                              title: Text(tr('每日学习目标')),
                              subtitle: Text(tr(
                                  '新题上限可自主设置，当前 ${store.dailyNewLimit} · 复习目标 ${store.dailyReviewTarget == null ? '无限制' : store.dailyReviewTarget}')),
                              onTap: () => showDailyGoals(context)),
                          Divider(),
                          SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              visualDensity: VisualDensity.standard,
                              horizontalTitleGap: 12,
                              minLeadingWidth: 24,
                              secondary: Icon(Icons.smart_toy_outlined,
                                  color: colors.primary),
                              title: Text(tr(
                                  '${_companionName(store.companionName)} · 备考搭子')),
                              subtitle: Text(tr(!store.xiaochiEnabled
                                  ? (usesEnglish
                                      ? 'Off. Turn on to choose a character on this device.'
                                      : '已关闭。开启后可在本机选择形象。')
                                  : store.usesLivlivPreview
                                      ? (store.canChatWithCompanion
                                          ? '在互动空间与当前角色聊天并听取回复'
                                          : '在互动空间切换角色、试听问候语')
                                      : store.canChatWithCompanion &&
                                              !store.usesGuga
                                          ? '本地互动免费；AI 聊天仅作者可用，聊天不保存记录'
                                          : (usesEnglish
                                              ? 'Tap your companion to interact on this device.'
                                              : '轻点搭子，使用本机互动。'))),
                              value: store.xiaochiEnabled,
                              onChanged: (value) => safely(context,
                                  () => store.setXiaochiEnabled(value))),
                          if (store.xiaochiEnabled) _companionSettings(context),
                          const Divider(),
                          ListTile(
                              contentPadding: EdgeInsets.zero,
                              visualDensity: VisualDensity.standard,
                              horizontalTitleGap: 12,
                              minLeadingWidth: 24,
                              leading: Icon(Icons.download_for_offline_outlined,
                                  color: colors.primary),
                              title: Text(tr('下载 / 更新离线题库')),
                              subtitle:
                                  Text(tr('${store.catalog.countLabel}；断网可答题')),
                              onTap: () => safely(context, () async {
                                    await store.download();
                                    if (mounted)
                                      message(context, tr('离线题库已更新'));
                                  })),
                        ])),
                  ]);
              final appearance = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    heading(tr('主题与外观')),
                    box(const AppearanceSettings()),
                  ]);
              final more = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    heading(tr('语言')),
                    box(Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(tr('选择界面语言')),
                          const SizedBox(height: 6),
                          Text(tr('切换后立即生效；题库题干、昵称和用户发布内容保留原文。'),
                              style: TextStyle(
                                  fontSize: 12,
                                  color: colors.onSurfaceVariant)),
                          const SizedBox(height: 12),
                          LanguageSelector(
                              value: store.languageCode,
                              onChanged: (value) => store.setLanguage(value)),
                        ])),
                    if (store.token.isNotEmpty) ...[
                      heading(tr('排行榜')),
                      box(SwitchListTile.adaptive(
                          key: const ValueKey(
                              'stone-leaderboard-participation-setting'),
                          contentPadding: EdgeInsets.zero,
                          secondary: Icon(Icons.emoji_events_outlined,
                              color: colors.primary),
                          title: Text(tr('参与羟基磷灰石排行榜')),
                          subtitle: Text(_leaderboardParticipation
                              ? tr('默认参与：头像、昵称和获得石头数会公开展示；0 颗暂不排名。')
                              : tr('已关闭：不会公开上榜；随时可以重新开启。')),
                          value: _leaderboardParticipation,
                          onChanged: _loadingLeaderboardParticipation
                              ? null
                              : _setLeaderboardParticipation)),
                    ],
                    heading(usesEnglish ? 'Services and account' : '服务与账户'),
                    if (store.token.isNotEmpty)
                      box(ListTile(
                          leading: const Icon(Icons.person_remove_outlined),
                          title: Text(tr('删除账号')),
                          subtitle: Text(tr('确认身份后永久删除账号及关联数据')),
                          onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) =>
                                      const AccountDeletionPage())))),
                    box(ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading:
                            Icon(Icons.policy_outlined, color: colors.primary),
                        title: Text(tr('服务与规则')),
                        subtitle: Text(tr('用户协议、隐私说明、版权投诉与数据删除')),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => const PolicyPage())))),
                  ]);
              if (constraints.maxWidth >= 680 &&
                  MediaQuery.textScalerOf(context).scale(14) <= 18) {
                return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: appearance),
                      const SizedBox(width: 20),
                      Expanded(child: Column(children: [learning, more])),
                    ]);
              }
              return Column(children: [learning, appearance, more]);
            }),
          ])));
}

/// One editor shared by the profile shortcut and the settings page.
Future<void> showDailyGoals(BuildContext context) async {
  final owner = store.userId;
  final result = await showDialog<(int, int?)>(
      context: context, builder: (_) => const _DailyGoalsDialog());
  if (result == null || !context.mounted || store.userId != owner) return;
  await safely(context, () => store.setGoals(result.$1, result.$2));
}

class _DailyGoalsDialog extends StatefulWidget {
  const _DailyGoalsDialog();

  @override
  State<_DailyGoalsDialog> createState() => _DailyGoalsDialogState();
}

class _DailyGoalsDialogState extends State<_DailyGoalsDialog> {
  final newField = TextEditingController(text: '${store.dailyNewLimit}');
  final reviewField =
      TextEditingController(text: '${store.dailyReviewTarget ?? 20}');
  bool unlimited = store.dailyReviewTarget == null;
  bool invalid = false;

  @override
  void dispose() {
    newField.dispose();
    reviewField.dispose();
    super.dispose();
  }

  void save() {
    final n = int.tryParse(newField.text);
    final r = unlimited ? null : int.tryParse(reviewField.text);
    if (n == null ||
        n < 0 ||
        n > 1000000 ||
        (!unlimited && (r == null || r < 0 || r > 200))) {
      setState(() => invalid = true);
      return;
    }
    Navigator.pop(context, (n, r));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
        title: Text(tr('每日学习目标')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: newField,
              keyboardType: TextInputType.number,
              decoration:
                  InputDecoration(labelText: tr('每日新题上限（0–1,000,000）'))),
          const SizedBox(height: 12),
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr('复习题不设上限')),
              value: unlimited,
              onChanged: (v) => setState(() => unlimited = v)),
          if (!unlimited)
            TextField(
                controller: reviewField,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: tr('每日复习题目标（0–200）'))),
          const SizedBox(height: 8),
          Text(tr('复习与学习新题可自主安排；新题上限只限制当天新增题数。'),
              style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant)),
          if (invalid)
            Semantics(
                liveRegion: true,
                child: Text(tr('新题上限为 0–1,000,000；复习目标为 0–200'),
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error))),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: Text(tr('取消'))),
          FilledButton(onPressed: save, child: Text(tr('保存'))),
        ],
      );
}
