import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import '../../app/shared.dart';
import '../../app/build_info.dart';
import '../../app/language_selector.dart';
import '../../app/theme_surfaces.dart';
import '../notebooks/notebooks_page.dart';
import '../statistics/statistics_page.dart';
import 'profile_overview.dart';
import 'account_deletion_page.dart';
import 'policy_page.dart';
import 'profile_editor.dart';
import 'author_comments_page.dart';
import 'author_records_page.dart';
import 'settings_page.dart';
import 'question_bank_import_help.dart';
import 'imported_bank_practice.dart';
import 'question_bank_import_progress.dart';
import 'alipay_checkout.dart';
import 'vip_emblem.dart';
import 'stone_wallet_page.dart';
import 'stone_reward_notice.dart';
import '../practice/practice_request.dart';
import '../social/social_inbox_page.dart';
import '../social/unread_dot.dart';

part 'personal_bank_page.dart';

class ProfilePage extends StatefulWidget {
  static const studyDetail = RouteSettings(name: 'profile-study-detail');

  final StartPractice onStart;
  final VoidCallback onPractice;
  const ProfilePage(
      {super.key, required this.onStart, required this.onPractice});
  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  String get _session => '${store.userId}:${store.token}';
  late String observedSession;
  bool isSubmissionAdmin = false;
  int? submissionCount;
  bool loadingProfile = false;
  final _profile = ValueNotifier<Map<String, dynamic>>({});
  Map<String, dynamic> get accountProfile => _profile.value;
  Map<String, dynamic> paymentOffer = {};
  bool openingAlipay = false;
  int? authorUserCount;
  // Keep the exact offset while this State survives a glass-style rebuild.
  final ScrollController _scrollController =
      ScrollController(keepScrollOffset: false);

  bool get isPaymentAuthor => accountProfile['isPaymentAuthor'] == true;
  @override
  void initState() {
    super.initState();
    observedSession = _session;
    store.addListener(accountChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => refreshAccountData());
  }

  @override
  void dispose() {
    store.removeListener(accountChanged);
    _profile.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void accountChanged() {
    if (!mounted || observedSession == _session) return;
    observedSession = _session;
    setState(() {
      _profile.value = {};
      paymentOffer = {};
      isSubmissionAdmin = false;
      submissionCount = null;
      authorUserCount = null;
    });
  }

  String readableImportError(Object error) =>
      error.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');

  Future<void> refreshSubmissionInbox() async {
    if (store.token.isEmpty) {
      if (mounted)
        setState(() {
          isSubmissionAdmin = false;
          submissionCount = null;
          authorUserCount = null;
        });
      return;
    }
    try {
      final session = _session;
      final result = await store.questionBankSubmissions();
      if (!mounted || session != _session || store.token.isEmpty) return;
      setState(() {
        isSubmissionAdmin = result['isAdmin'] == true;
        submissionCount = (result['submissions'] as List).length;
      });
      if (isSubmissionAdmin) await refreshAuthorUserDirectory();
    } catch (_) {
      // The personal learning experience stays usable if the optional inbox
      // endpoint is unavailable while an older server is being updated.
    }
  }

  Future<void> refreshAccountData() async {
    if (!mounted) return;
    await refreshProfile();
    if (!mounted) return;
    await Future.wait([
      refreshSubmissionInbox(),
      refreshPaymentOffer(),
      refreshSocialBadge(),
    ]);
  }

  Future<void> refreshProfile() async {
    if (store.token.isEmpty) {
      if (mounted) {
        setState(() {
          _profile.value = {};
          paymentOffer = {};
        });
      }
      return;
    }
    if (mounted) setState(() => loadingProfile = true);
    try {
      final session = _session;
      final result = await store.profile();
      if (mounted && session == _session)
        setState(() => _profile.value = result);
    } catch (_) {
      // An older API must not block access to locally stored learning data.
    } finally {
      if (mounted) setState(() => loadingProfile = false);
    }
  }

  Future<void> refreshPaymentOffer() async {
    if (store.token.isEmpty || !isPaymentAuthor) {
      if (mounted) setState(() => paymentOffer = {});
      return;
    }
    try {
      final result = await store.alipayOffer();
      if (mounted) setState(() => paymentOffer = result);
    } catch (_) {
      // A rolling deployment or incomplete merchant configuration must not
      // expose a payable control. The server is authoritative here.
      if (mounted) setState(() => paymentOffer = {});
    }
  }

  Future<void> showAlipayCheckout(Map<String, dynamic> plan) async {
    if (openingAlipay || store.token.isEmpty) return;
    if (paymentOffer['available'] != true) await refreshPaymentOffer();
    if (!mounted || paymentOffer['available'] != true) {
      if (mounted) message(context, '支付宝会员服务暂未开放');
      return;
    }
    final planId = plan['id'] as String? ?? '';
    final priceFen = plan['priceFen'] as int;
    final price = stoneMoney(priceFen);
    final title = tr(plan['name'] as String? ?? 'VIP');
    final description = tr(plan['description'] as String? ?? '');
    var agreed = false;
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
            builder: (dialogContext, setDialogState) => AlertDialog(
                    title: Text(tr('确认前往支付宝')),
                    content: Column(mainAxisSize: MainAxisSize.min, children: [
                      Align(
                          alignment: Alignment.centerLeft,
                          child: Text('DentStudy VIP · $title · ¥$price\n'
                              '$description\n\n'
                              '点击“前往支付宝”后会跳转至支付宝收银台；是否付款、扣款金额和支付结果均以支付宝页面为准。支付成功后将返回本站确认会员状态。')),
                      CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          value: agreed,
                          onChanged: (value) =>
                              setDialogState(() => agreed = value ?? false),
                          title: Text(tr('我已阅读会员服务说明与退款规则'),
                              style: TextStyle(fontSize: 13))),
                    ]),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(dialogContext, false),
                          child: Text(tr('取消'))),
                      FilledButton(
                          onPressed: agreed
                              ? () => Navigator.pop(dialogContext, true)
                              : null,
                          child: Text(tr('前往支付宝'))),
                    ])));
    if (confirmed != true || !mounted) return;
    setState(() => openingAlipay = true);
    try {
      final result = await store.createAlipayCheckout(planId,
          expectedPriceFen: priceFen, mobileWeb: shouldUseAlipayWap());
      if (result['amountFen'] != priceFen) throw Exception('订单已变更，请重新核对。');
      final checkoutUrl = result['checkoutUrl'];
      if (checkoutUrl is! String || !checkoutUrl.startsWith('https://')) {
        throw Exception('支付链接无效，请稍后重试');
      }
      openAlipayCheckout(checkoutUrl);
    } catch (error) {
      if (mounted) message(context, readableImportError(error));
    } finally {
      if (mounted) setState(() => openingAlipay = false);
    }
  }

  Future<void> refreshSocialBadge() => store.refreshSocialUnread();

  Future<void> openSocialInbox() async {
    if (store.token.isEmpty) {
      await showAccountDialog(context, onSuccess: refreshAccountData);
      if (!mounted || store.token.isEmpty) return;
    }
    await Navigator.push<void>(
        context, MaterialPageRoute(builder: (_) => const SocialInboxPage()));
    if (mounted) await refreshSocialBadge();
  }

  Future<void> showPaymentOptions() async {
    if (store.token.isEmpty) return;
    await Navigator.push(
        context, MaterialPageRoute(builder: (_) => const StoneVipPage()));
    if (mounted) await refreshAccountData();
  }

  Future<void> refreshAuthorUserDirectory() async {
    if (!isSubmissionAdmin || store.token.isEmpty) return;
    try {
      final result = await store.authorUsers();
      if (mounted)
        setState(() {
          authorUserCount =
              result['totalCount'] as int? ?? (result['users'] as List).length;
        });
    } catch (_) {
      // The author inbox remains optional while a rolling deployment updates.
    }
  }

  Future<void> openAuthorRecords(AuthorRecordKind kind) async {
    await Navigator.push(context,
        MaterialPageRoute(builder: (_) => AuthorRecordsPage(kind: kind)));
    if (mounted) await refreshSubmissionInbox();
  }

  Future<void> _openRecords(String title, Widget Function() page) async {
    await Navigator.push<void>(
        context,
        MaterialPageRoute(
            settings: ProfilePage.studyDetail,
            builder: (_) => Scaffold(
                appBar: AppBar(title: Text(title)),
                body: ListenableBuilder(
                    listenable: store, builder: (_, __) => page()))));
  }

  Future<void> _personalBank() async {
    await Navigator.push<void>(
        context,
        MaterialPageRoute(
            settings: ProfilePage.studyDetail,
            builder: (_) => _PersonalBankPage(
                onStart: widget.onStart,
                onAccountChanged: refreshAccountData)));
  }

  Future<void> _services() async {
    if (store.token.isEmpty) return;
    final session = _session;
    await Navigator.push<void>(
        context,
        MaterialPageRoute(
            builder: (_) => StoneWalletPage(
                    membership: ValueListenableBuilder<Map<String, dynamic>>(
                  valueListenable: _profile,
                  builder: (context, info, _) {
                    if (!mounted ||
                        session != _session ||
                        store.token.isEmpty) {
                      return const SizedBox.shrink();
                    }
                    return _AuthorPaymentEntryCard(
                      isVip: info['isVip'] == true,
                      vipTrial: info['vipTrial'] == true,
                      vipExpiresAt: info['vipExpiresAt'] as String?,
                      vipLifetime: info['vipLifetime'] == true,
                      onOpen: () async {
                        if (!mounted || session != _session) return;
                        await showPaymentOptions();
                      },
                    );
                  },
                ))));
    if (mounted && session == _session) await refreshAccountData();
  }

  Future<void> _account() async {
    final owner = store.userId;
    await Navigator.push<void>(context, MaterialPageRoute(builder: (context) {
      return ListenableBuilder(
          listenable: store,
          builder: (context, _) {
            return Scaffold(
              appBar: AppBar(title: Text(usesEnglish ? 'Account' : '账号管理')),
              body: PageBody(children: [
                const SizedBox(height: 16),
                if (store.userId == owner && store.userId != 'guest') ...[
                  box(Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(store.email,
                            style: Theme.of(context).textTheme.titleMedium),
                        const SizedBox(height: 10),
                        Text(progressLabel(store, english: usesEnglish)),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                            onPressed: store.syncing
                                ? null
                                : () async {
                                    await safely(context, store.logout);
                                    if (!mounted) return;
                                    if (context.mounted &&
                                        store.userId == 'guest') {
                                      Navigator.pop(context);
                                    }
                                    await refreshAccountData();
                                  },
                            icon: const Icon(Icons.logout),
                            label:
                                Text(tr(store.needsSignIn ? '切换到访客' : '退出登录')))
                      ])),
                  if (store.token.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    box(ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.person_remove_outlined),
                        title: Text(tr('删除账号')),
                        subtitle: Text(tr('确认身份后永久删除账号及关联数据')),
                        onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => const AccountDeletionPage())))),
                  ],
                ] else
                  Text(usesEnglish
                      ? 'Account changed. Return to Profile.'
                      : '账号已切换，请返回「我的」。')
              ]),
            );
          });
    }));
  }

  Widget _shortcut(String key, IconData icon, String title, VoidCallback open) {
    return Expanded(
        child: TextButton(
            key: ValueKey(key),
            style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.onSurface,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
                padding:
                    const EdgeInsets.symmetric(horizontal: 2, vertical: 8)),
            onPressed: open,
            child: Column(children: [
              Icon(icon,
                  size: 23, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 6),
              Text(title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 14, height: 1.3)),
            ])));
  }

  Widget _row(String key, IconData icon, String title, VoidCallback? open,
      {String? hint}) {
    final colors = Theme.of(context).colorScheme;
    return ListTile(
      key: ValueKey(key),
      contentPadding: EdgeInsets.zero,
      horizontalTitleGap: 10,
      minLeadingWidth: 24,
      leading: Icon(icon, color: colors.primary, size: 22),
      title: Text(title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
      subtitle: hint == null
          ? null
          : Text(hint,
              style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant)),
      trailing: const Icon(Icons.chevron_right_rounded, size: 21),
      onTap: open,
    );
  }

  Widget _section(String title, List<Widget> rows) {
    final colors = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
          padding: const EdgeInsets.fromLTRB(4, 22, 0, 9),
          child: Text(title,
              style: TextStyle(
                  color: colors.onSurfaceVariant,
                  fontSize: 14,
                  fontWeight: FontWeight.w600))),
      StudySurface(
          tint: backgroundTint,
          glass: store.glassEnabled,
          borderColor: colors.onSurface.withAlpha(18),
          color: colors.surface,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
          child: Column(children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i != 0) const Divider(height: 1),
              rows[i],
            ]
          ]))
    ]);
  }

  Widget _learning() =>
      _section(usesEnglish ? 'Study and profile' : '学习记录与个人资料', [
        Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(children: [
              _shortcut(
                  'profile-wrong-entry',
                  Icons.fact_check_outlined,
                  tr('错题'),
                  () => _openRecords(
                      tr('题本'), () => NotebooksPage(onStart: widget.onStart))),
              _shortcut(
                  'profile-favorites-entry',
                  Icons.bookmark_border_rounded,
                  tr('收藏'),
                  () => _openRecords(
                      tr('题本'),
                      () => NotebooksPage(
                          onStart: widget.onStart, initialKind: '收藏'))),
              _shortcut(
                  'profile-history-entry',
                  Icons.bar_chart_rounded,
                  usesEnglish ? 'Activity' : '学习记录',
                  () => _openRecords(
                      tr('学情'), () => StatisticsPage(onStart: widget.onStart))),
            ])),
        _row('profile-bank-entry', Icons.folder_open_outlined,
            usesEnglish ? 'My question banks' : '个人题库', _personalBank,
            hint: usesEnglish ? 'Import or practise' : '导入题库、练习已导入的题目'),
        if (store.token.isNotEmpty)
          _row('profile-edit-entry', Icons.person_outline_rounded, tr('编辑个人资料'),
              loadingProfile ? null : editProfile),
      ]);

  Widget _preferences() =>
      _section(usesEnglish ? 'Preferences and appearance' : '偏好与外观', [
        _row(
            'profile-settings-entry',
            Icons.settings_outlined,
            tr('设置'),
            () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const SettingsPage())),
            hint: usesEnglish
                ? 'Study, theme, language and companion'
                : '学习设置、主题、语言与备考搭子'),
      ]);

  Widget _accounts() =>
      _section(usesEnglish ? 'Services and account' : '服务与账户', [
        if (store.userId != 'guest')
          _row('profile-account-entry', Icons.manage_accounts_outlined,
              usesEnglish ? 'Manage account' : '账号管理', _account),
        _row(
            'profile-policy-entry',
            Icons.policy_outlined,
            tr('服务与规则'),
            () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const PolicyPage()))),
      ]);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: store,
      builder: (context, _) =>
          PageBody(controller: _scrollController, children: [
            const SizedBox(height: 16),
            ProfileOverview(
              profile: accountProfile,
              onPractice: widget.onPractice,
              accountAction: store.token.isNotEmpty
                  ? Row(mainAxisSize: MainAxisSize.min, children: [
                      _ProfileMessageButton(onPressed: openSocialInbox),
                      IconButton(
                        key: const ValueKey('stone-wallet-entry'),
                        tooltip: usesEnglish
                            ? 'Stone wallet and membership'
                            : '羟基磷灰石与会员',
                        onPressed: _services,
                        icon: const StoneIcon(size: 29),
                      ),
                    ])
                  : TextButton(
                      onPressed: () => showAccountDialog(context,
                          onSuccess: refreshAccountData),
                      child: Text(tr(store.needsSignIn ? '重新登录' : '登录 / 注册'))),
            ),
            LayoutBuilder(builder: (context, constraints) {
              final tools = Column(children: [_preferences(), _accounts()]);
              if (constraints.maxWidth < 640) {
                return Column(children: [_learning(), tools]);
              }
              return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: _learning()),
                    const SizedBox(width: 20),
                    Expanded(child: tools),
                  ]);
            }),
            if (store.token.isNotEmpty && isSubmissionAdmin) ...[
              heading('作者管理'),
              box(Column(children: [
                ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.people_outline),
                    title: Text(
                        '用户目录${authorUserCount == null ? '' : ' · $authorUserCount 人'}'),
                    subtitle: Text('查看昵称、院校与邮箱'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => openAuthorRecords(AuthorRecordKind.users)),
                const Divider(),
                ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.folder_outlined),
                    title: Text(
                        '题库投稿箱${submissionCount == null ? '' : ' · $submissionCount 份'}'),
                    subtitle: Text('查看用户提交的题库'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () =>
                        openAuthorRecords(AuthorRecordKind.submissions)),
                const Divider(),
                ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.forum_outlined),
                    title: Text(tr('评论管理')),
                    subtitle: Text(tr('查看发布者、题目与评论')),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const AuthorCommentsPage()))),
              ]))
            ],
            const SizedBox(height: 20),
            const Text(
                '齿间 DentStudy · ${BuildInfo.version}\n更新于 ${BuildInfo.builtAt}',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: Colors.blueGrey)),
          ]));

  Future<void> editProfile() async {
    await showProfileEditor(context, initialProfile: accountProfile);
    if (mounted) await refreshAccountData();
  }
}

/// The wallet supplies the checkout permissions for the signed-in learner.
class _AuthorPaymentEntryCard extends StatelessWidget {
  final bool isVip;
  final bool vipTrial;
  final String? vipExpiresAt;
  final bool vipLifetime;
  final VoidCallback onOpen;
  const _AuthorPaymentEntryCard(
      {required this.isVip,
      required this.vipTrial,
      required this.vipExpiresAt,
      required this.vipLifetime,
      required this.onOpen});

  String get _validity {
    if (vipLifetime) return tr('终身有效');
    final moment = DateTime.tryParse(vipExpiresAt ?? '')?.toUtc();
    if (moment == null) return tr('会员有效期正在确认');
    final beijing = moment.add(const Duration(hours: 8));
    return tr(
        '会员有效至 ${beijing.year}年${beijing.month}月${beijing.day}日 ${beijing.hour.toString().padLeft(2, '0')}:${beijing.minute.toString().padLeft(2, '0')}（北京时间）');
  }

  @override
  Widget build(BuildContext context) =>
      box(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const VipEmblem(size: 30),
          const SizedBox(width: 9),
          Expanded(
              child: Text(
                  tr(vipTrial
                      ? '新用户 7 天 VIP 体验'
                      : (isVip ? '你已经是 VIP 会员' : '会员详情')),
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w800))),
        ]),
        const SizedBox(height: 10),
        if (isVip) ...[
          Text(_validity,
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant)),
          const SizedBox(height: 10),
        ],
        if (!isVip) ...[
          Text(
              usesEnglish
                  ? 'Choose a plan when you need it. No automatic renewal.'
                  : '按需选择会员方案，到期不自动扣款。',
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 13)),
          const SizedBox(height: 10),
        ],
        SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
                onPressed: onOpen,
                icon: const VipEmblem(size: 23),
                label: Text(tr(isVip && !vipLifetime ? '查看续费方案' : '了解会员详情'))))
      ]));
}

class _ProfileMessageButton extends StatelessWidget {
  final VoidCallback onPressed;
  const _ProfileMessageButton({required this.onPressed});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: store,
      builder: (_, __) => IconButton(
          tooltip: tr('消息'),
          onPressed: onPressed,
          icon: UnreadDot(
              visible: store.socialUnreadCount > 0,
              dotKey: const ValueKey('profile-message-unread-dot'),
              child: const Icon(Icons.forum_outlined))));
}

Future<void> showAccountDialog(BuildContext context,
    {Future<void> Function()? onSuccess}) async {
  bool remember = store.prefs.getBool('rememberPassword') ?? true;
  final email = TextEditingController(
          text: store.needsSignIn
              ? store.email
              : (remember
                  ? store.prefs.getString('rememberedEmail') ?? ''
                  : '')),
      password = TextEditingController(),
      confirmPassword = TextEditingController();
  String? resetEmail;
  DateTime? resendAt;
  bool register = false,
      recovering = false,
      busy = false,
      authenticated = false,
      justRegistered = false;
  String? error;
  await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (c) => StatefulBuilder(
          builder: (c, set) => recovering
              ? _PasswordRecovery(
                  email: email,
                  resendAt: resetEmail == email.text.trim().toLowerCase()
                      ? resendAt
                      : null,
                  onSent: (next) {
                    resetEmail = email.text.trim().toLowerCase();
                    resendAt = next;
                  },
                  onBack: () => set(() => recovering = false))
              : AlertDialog(
                  title: Text(tr(register ? '创建学习账号' : '登录学习账号')),
                  content: AutofillGroup(
                      onDisposeAction: AutofillContextAction.cancel,
                      child: SingleChildScrollView(
                          child:
                              Column(mainAxisSize: MainAxisSize.min, children: [
                        Align(
                            alignment: Alignment.centerLeft,
                            child: LanguageSelector(
                                compact: true,
                                value: store.languageCode,
                                onChanged: busy
                                    ? null
                                    : (value) async {
                                        await store.setLanguage(value);
                                        if (c.mounted) set(() {});
                                      })),
                        const SizedBox(height: 12),
                        TextField(
                            controller: email,
                            autofillHints: remember
                                ? const [
                                    AutofillHints.username,
                                    AutofillHints.email
                                  ]
                                : null,
                            autocorrect: false,
                            keyboardType: TextInputType.emailAddress,
                            decoration: InputDecoration(labelText: tr('邮箱'))),
                        SizedBox(height: 10),
                        TextField(
                            controller: password,
                            autofillHints: remember
                                ? [
                                    register
                                        ? AutofillHints.newPassword
                                        : AutofillHints.password
                                  ]
                                : null,
                            enableSuggestions: false,
                            autocorrect: false,
                            obscureText: true,
                            decoration:
                                InputDecoration(labelText: tr('密码（至少10位）'))),
                        if (register) ...[
                          SizedBox(height: 10),
                          TextField(
                              controller: confirmPassword,
                              autofillHints: remember
                                  ? const [AutofillHints.newPassword]
                                  : null,
                              obscureText: true,
                              decoration:
                                  InputDecoration(labelText: tr('确认密码'))),
                          SizedBox(height: 10),
                          Text(tr('请使用本人常用邮箱，重置密码时需要接收邮件。'),
                              style: const TextStyle(fontSize: 12)),
                          const SizedBox(height: 10),
                        ] else
                          Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                  onPressed: busy
                                      ? null
                                      : () {
                                          FocusScope.of(c).unfocus();
                                          password.clear();
                                          confirmPassword.clear();
                                          set(() {
                                            error = null;
                                            recovering = true;
                                          });
                                        },
                                  child: Text(tr('找回密码')))),
                        CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: Text(tr('记住登录状态')),
                            subtitle: Text(tr('密码仅交由浏览器或系统密码管理器保存'),
                                style: TextStyle(fontSize: 12)),
                            value: remember,
                            onChanged: busy
                                ? null
                                : (value) =>
                                    set(() => remember = value ?? false)),
                        Text(tr('账号学习进度会自动同步；访客记录保留在本机。'),
                            style: TextStyle(fontSize: 12)),
                        if (error != null)
                          Text(tr(error!), style: TextStyle(color: Colors.red)),
                        TextButton(
                            onPressed: busy
                                ? null
                                : () => set(() => register = !register),
                            child: Text(tr(register ? '已有账号？登录' : '没有账号？注册')))
                      ]))),
                  actions: [
                    TextButton(
                        onPressed: busy ? null : () => Navigator.pop(c),
                        child: Text(tr('取消'))),
                    FilledButton(
                        onPressed: busy
                            ? null
                            : () async {
                                if (register &&
                                    password.text != confirmPassword.text) {
                                  set(() => error = '两次输入的密码不一致');
                                  return;
                                }
                                set(() => busy = true);
                                try {
                                  await store.login(
                                      email.text, password.text, register);
                                  TextInput.finishAutofillContext(
                                      shouldSave: remember);
                                  await store.prefs
                                      .setBool('rememberPassword', remember);
                                  if (remember) {
                                    await store.prefs.setString(
                                        'rememberedEmail', email.text.trim());
                                  } else {
                                    await store.prefs.remove('rememberedEmail');
                                  }
                                  authenticated = true;
                                  justRegistered = register;
                                  if (c.mounted) Navigator.pop(c);
                                } catch (e) {
                                  if (c.mounted)
                                    set(() {
                                      error = e.toString();
                                      busy = false;
                                    });
                                }
                              },
                        child: Text(tr(busy ? '连接中…' : '继续')))
                  ])));
  Future.delayed(const Duration(milliseconds: 400), () {
    email.dispose();
    password.dispose();
    confirmPassword.dispose();
  });
  if (!authenticated || !context.mounted) return;
  if (justRegistered) {
    try {
      final profile = await store.profile();
      if (context.mounted)
        await showProfileEditor(context,
            initialProfile: profile, onboarding: true);
    } catch (_) {
      if (context.mounted) message(context, '个人资料暂时无法加载，可在“我的”中稍后完善');
    }
  }
  if (context.mounted) await onSuccess?.call();
}

class _PasswordRecovery extends StatefulWidget {
  final TextEditingController email;
  final DateTime? resendAt;
  final ValueChanged<DateTime> onSent;
  final VoidCallback onBack;

  const _PasswordRecovery({
    required this.email,
    required this.resendAt,
    required this.onSent,
    required this.onBack,
  });

  @override
  State<_PasswordRecovery> createState() => _PasswordRecoveryState();
}

class _PasswordRecoveryState extends State<_PasswordRecovery> {
  Timer? countdown;
  int remaining = 0;
  bool busy = false;
  bool sent = false;
  String? error;

  @override
  void initState() {
    super.initState();
    final next = widget.resendAt;
    if (next != null && next.isAfter(DateTime.now())) {
      sent = true;
      startCountdown((next.difference(DateTime.now()).inMilliseconds / 1000).ceil());
    }
  }

  void startCountdown(int seconds) {
    countdown?.cancel();
    remaining = seconds;
    countdown = Timer.periodic(const Duration(seconds: 1), (timer) {
      setState(() => remaining = (seconds - timer.tick).clamp(0, seconds));
      if (remaining == 0) timer.cancel();
    });
  }

  @override
  void dispose() {
    countdown?.cancel();
    super.dispose();
  }

  Future<void> send() async {
    if (busy || remaining > 0) return;
    final address = widget.email.text.trim();
    if (address.length > 254 ||
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(address)) {
      setState(() => error = '请输入有效的邮箱地址');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      sent = false;
      error = null;
    });
    try {
      await store.requestPasswordReset(address);
      if (!mounted) return;
      widget.onSent(DateTime.now().add(const Duration(seconds: 60)));
      setState(() {
        sent = true;
        startCountdown(60);
      });
    } catch (_) {
      // A backend error can contain private details. Never echo it here.
      if (mounted) setState(() => error = '暂时无法发送，请稍后重试或联系作者。');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final label = busy
        ? tr('发送中…')
        : remaining > 0
            ? '${tr('重新发送')} (${remaining}s)'
            : tr(sent ? '重新发送' : '发送重置邮件');
    return AlertDialog(
        scrollable: true,
        title: Text(tr('找回密码')),
        content: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(tr('请输入注册邮箱，通过邮件中的链接设置新密码。'),
                  style: theme.textTheme.bodyMedium),
              const SizedBox(height: 16),
              TextField(
                  controller: widget.email,
                  readOnly: busy || remaining > 0,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => send(),
                  onChanged: (_) {
                    if (error != null || sent) {
                      setState(() {
                        sent = false;
                        error = null;
                      });
                    }
                  },
                  decoration: InputDecoration(labelText: tr('注册邮箱'))),
              if (error != null || sent) ...[
                const SizedBox(height: 16),
                Semantics(
                    liveRegion: true,
                    child: Text(
                        tr(error ?? '如该邮箱已注册，请查收 DENTSTUDY 邮件。链接 30 分钟内有效，只能使用一次。未收到时请检查垃圾邮件。'),
                        style: theme.textTheme.bodyMedium?.copyWith(
                            color: error != null ? colors.error : colors.primary)))
              ]
            ]),
        actions: [
          TextButton(
              onPressed: busy ? null : widget.onBack,
              child: Text(tr('返回登录'))),
          FilledButton(
              onPressed: busy || remaining > 0 ? null : send,
              child: Text(label))
        ]);
  }
}
