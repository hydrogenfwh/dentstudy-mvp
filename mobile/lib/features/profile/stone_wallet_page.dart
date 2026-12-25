import 'dart:math';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import '../../app/shared.dart';
import '../../app/theme_surfaces.dart';
import 'alipay_checkout.dart';
import 'policy_page.dart';
import 'stone_leaderboard_page.dart';
import 'stone_reward_notice.dart';
import 'stone_share.dart';

String stoneMoney(int fen) =>
    '${fen ~/ 100}.${(fen % 100).toString().padLeft(2, '0')}';

String stoneTimeLabel(String value) {
  final t = DateTime.tryParse(value)?.toUtc().add(const Duration(hours: 8));
  if (t == null) return value;
  String pad(int n) => n.toString().padLeft(2, '0');
  return '${t.year}-${pad(t.month)}-${pad(t.day)} ${pad(t.hour)}:${pad(t.minute)}';
}

class StoneIcon extends StoneCoinIcon {
  const StoneIcon({super.key, super.size});
}

class StoneWalletPage extends StatefulWidget {
  final Widget? membership;
  const StoneWalletPage({super.key, this.membership});
  @override
  State<StoneWalletPage> createState() => _StoneWalletPageState();
}

class _StoneWalletPageState extends State<StoneWalletPage> {
  final accountId = store.userId;
  Map<String, dynamic>? wallet;
  String? error;
  bool loading = false, sharing = false;

  bool get hasSharedToday => wallet?['shareClaimedToday'] == true;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    if (loading) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final data = await store.stoneWallet();
      if (!mounted || store.userId != accountId) return;
      setState(() {
        wallet = data;
      });
    } catch (e) {
      if (mounted)
        setState(() => error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> share(BuildContext buttonContext) async {
    if (sharing) return;
    setState(() => sharing = true);
    try {
      final renderBox = buttonContext.findRenderObject() as RenderBox;
      // Invoke directly from the gesture, before any network call: Web Share
      // requires transient user activation. Never use clipboard as proof.
      final result = await shareStones(
          title: tr('齿间 DentStudy'),
          text: tr('一起在齿间刷题，把知识学进脑袋，把石头攒进小金库。https://dentstudy.uno'),
          origin: renderBox.localToGlobal(Offset.zero) & renderBox.size);
      if (!mounted || store.userId != accountId) return;
      if (result == ShareResultStatus.success) {
        final claimed = await store.claimShareStone();
        if (mounted && (claimed['stoneRewards'] as List? ?? []).isEmpty) {
          message(context, tr('今天的分享石头已到账，明天再来挖一颗。'));
        }
        await load();
      } else if (result == ShareResultStatus.unavailable && mounted) {
        message(context, tr('当前设备无法确认系统分享，请换用支持分享的手机浏览器或 App。'));
      }
    } catch (_) {
      if (mounted) message(context, tr('这次分享没有完成，石头先等你一下。'));
    } finally {
      if (mounted) setState(() => sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: store,
      builder: (context, _) => Scaffold(
          appBar: AppBar(title: Text(tr('我的石头小金库'))),
          body: store.token.isEmpty || store.userId != accountId
              ? Center(child: Text(tr('账号已变更，请返回“我的”重新进入。')))
              : PageBody(children: [
                  const SizedBox(height: 20),
                  box(Stack(clipBehavior: Clip.none, children: [
                    Align(
                        alignment: Alignment.center,
                        child: Padding(
                            padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                            child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  const StoneIcon(size: 76),
                                  const SizedBox(height: 8),
                                  Text(stoneName),
                                  Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                            wallet == null
                                                ? '—'
                                                : '${wallet!['balance']}',
                                            style: TextStyle(
                                                fontSize: 44,
                                                fontWeight: FontWeight.w800,
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .primary)),
                                        const SizedBox(width: 6),
                                        TextButton(
                                            key: const ValueKey(
                                                'stone-wallet-details'),
                                            onPressed: () async {
                                              await Navigator.push(
                                                  context,
                                                  MaterialPageRoute(
                                                      builder: (_) =>
                                                          StoneDetailPage(
                                                              initialWallet:
                                                                  wallet)));
                                              if (mounted) await load();
                                            },
                                            child: Text(tr('明细 >'))),
                                      ]),
                                  Text(tr('可用石头 · 一颗也是你努力的硬通货')),
                                  if ((wallet?['reserved'] as int? ?? 0) > 0)
                                    Text(tr(
                                        '另有 ${wallet!['reserved']} 颗已预扣，等待组合支付结果')),
                                  const SizedBox(height: 12),
                                  Text(tr('1 颗抵 ¥0.02'),
                                      style: TextStyle(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurfaceVariant)),
                                  const SizedBox(height: 12),
                                  Builder(
                                      builder: (c) => OutlinedButton.icon(
                                          onPressed: sharing || hasSharedToday
                                              ? null
                                              : () => share(c),
                                          icon: const Icon(Icons.ios_share),
                                          label: Text(tr(sharing
                                              ? '分享处理中…'
                                              : hasSharedToday
                                                  ? '今日已分享'
                                                  : '系统分享 · 今日首次 +1')))),
                                ]))),
                    Positioned(
                        top: -10,
                        right: -10,
                        child: TextButton.icon(
                            key: const ValueKey('stone-leaderboard-entry'),
                            onPressed: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                    builder: (_) =>
                                        const StoneLeaderboardPage())),
                            icon: const Icon(Icons.emoji_events_outlined,
                                size: 18),
                            label: Text(tr('排行榜')))),
                  ])),
                  if (error != null) ...[
                    Text(error!, style: const TextStyle(color: Colors.red)),
                    TextButton(
                        onPressed: loading ? null : load,
                        child: Text(tr('重新加载'))),
                  ],
                  if (loading) const LinearProgressIndicator(),
                  if (widget.membership != null) ...[
                    const SizedBox(height: 14),
                    widget.membership!,
                  ],
                  heading(tr('怎么攒石头？')),
                  box(Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(tr('签到 +1：每天来露个牙。')),
                        Text(tr('连续签到每满 7 天，额外 +7；断签重新计数。')),
                        Text(tr('可补签过去未签到日期：5 颗/次，每天最多 3 次；补出第 7 天同样额外 +7。')),
                        Text(tr('每日首次完成学习目标 +1，首次完成复习目标 +1。')),
                        Text(tr('每日首次系统分享 +1；取消或单独复制链接不计。')),
                        Text(tr('成功上传有效题库，每份 +1，每日最多 +3；相同内容不重复奖励。')),
                        SizedBox(height: 10),
                        Text(tr(
                            '以上按北京时间每日结算。学习与复习以当天首次同步时锁定的服务器目标为准，需至少完成 1 题；重复刷同题不凑数，历史补同步和本机私有题库不补发。')),
                        SizedBox(height: 10),
                        Text(tr('石头是站内奖励，不是现金；不可转赠、充值或提现。组合支付先预扣石头，确认关闭或退款后原路返还。'),
                            style: TextStyle(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant)),
                      ])),
                ])));
}

class StoneDetailPage extends StatefulWidget {
  final Map<String, dynamic>? initialWallet;
  const StoneDetailPage({super.key, this.initialWallet});

  @override
  State<StoneDetailPage> createState() => _StoneDetailPageState();
}

class _StoneDetailPageState extends State<StoneDetailPage> {
  final accountId = store.userId;
  Map<String, dynamic>? wallet;
  final List<Map<String, dynamic>> entries = [];
  String? error;
  bool loading = false;
  int? cursor;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialWallet;
    if (initial == null) {
      load();
    } else {
      _applyPage(initial);
    }
  }

  void _applyPage(Map<String, dynamic> data, {bool more = false}) {
    wallet = data;
    if (!more) entries.clear();
    final rawItems = data['items'];
    if (rawItems is List) {
      entries.addAll(rawItems
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item)));
    }
    cursor = data['nextCursor'] is int ? data['nextCursor'] as int : null;
  }

  Future<void> load({bool more = false}) async {
    if (loading) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final data = await store.stoneWallet(before: more ? cursor : null);
      if (!mounted || store.userId != accountId) return;
      setState(() => _applyPage(data, more: more));
    } catch (e) {
      if (mounted) {
        setState(() => error = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: store,
      builder: (context, _) => Scaffold(
          appBar: AppBar(title: Text(tr('石头明细'))),
          body: store.token.isEmpty || store.userId != accountId
              ? Center(child: Text(tr('账号已变更，请返回“我的”重新进入。')))
              : PageBody(children: [
                  const SizedBox(height: 20),
                  if (wallet != null)
                    box(Row(children: [
                      const StoneIcon(size: 36),
                      const SizedBox(width: 12),
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text(tr('当前 ${wallet!['balance']} 颗'),
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800, fontSize: 20)),
                            Text(tr('北京时间 · 每一颗石头都有来路'),
                                style: TextStyle(color: Colors.blueGrey)),
                          ])),
                    ])),
                  if (error != null) ...[
                    Text(error!, style: const TextStyle(color: Colors.red)),
                    TextButton(
                        onPressed: loading ? null : load,
                        child: Text(tr('重新加载'))),
                  ],
                  if (loading && entries.isEmpty)
                    const LinearProgressIndicator(),
                  if (entries.isEmpty && !loading && error == null)
                    box(Text(tr('还没有明细。第一颗石头，正在等你签到。'))),
                  for (final item in entries)
                    ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(item['reason'] as String),
                        subtitle:
                            Text(stoneTimeLabel(item['createdAt'] as String)),
                        trailing: Text(
                            '${item['amount'] > 0 ? '+' : ''}${item['amount']}',
                            style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: item['amount'] > 0
                                    ? teal
                                    : Colors.deepOrange))),
                  if (cursor != null)
                    TextButton(
                        onPressed: loading ? null : () => load(more: true),
                        child: Text(tr('再翻一页'))),
                ])));
}

class StoneVipPage extends StatefulWidget {
  const StoneVipPage({super.key});
  @override
  State<StoneVipPage> createState() => _StoneVipPageState();
}

class _StoneVipPageState extends State<StoneVipPage> {
  final accountId = store.userId;
  Map<String, dynamic>? wallet, selected;
  String? error;
  String method = 'stones';
  bool busy = false;
  DateTime? retryCloseAt;
  String? statusError;
  final countField = TextEditingController(text: '0');
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    countField.dispose();
    super.dispose();
  }

  bool get sameAccount =>
      mounted && store.token.isNotEmpty && store.userId == accountId;
  bool get cash => kIsWeb && wallet?['cashPaymentOpen'] == true;
  bool get mixed => kIsWeb && wallet?['mixedPaymentOpen'] == true;
  bool get exchange => wallet?['redemptionOpen'] == true;
  bool get enabled => switch (method) {
        'stones' => exchange,
        'mixed' => mixed,
        'cash' => cash,
        _ => false,
      };

  Map? get pending => wallet?['pendingOrder'] as Map?;
  bool get alipayPending =>
      pending?['provider'] == 'alipay' &&
      RegExp(r'^DS[a-f0-9]{40}$').hasMatch(pending?['id'] as String? ?? '');
  String t(String zh, String en) => usesEnglish ? en : zh;

  String get closeHint {
    final minutes =
        (retryCloseAt!.difference(DateTime.now()).inMilliseconds / 60000)
            .ceil();
    return minutes > 0
        ? t('支付宝尚未建单，请勿付款。约 $minutes 分钟后可再次关闭订单。',
            'Alipay has not created the transaction yet. Do not pay. Try closing again in about $minutes min.')
        : t('可再次尝试关闭订单，请勿付款。',
            'You can try closing the order again. Do not pay.');
  }

  Future<void> load() async {
    if (!sameAccount) return;
    try {
      final data = await store.stoneWallet();
      if (!sameAccount) return;
      setState(() {
        if (pending?['id'] != data['pendingOrder']?['id']) {
          retryCloseAt = null;
          statusError = null;
        }
        wallet = data;
        error = null;
        selected = null;
        method = cash
            ? 'cash'
            : mixed && !exchange
                ? 'mixed'
                : 'stones';
        countField.text = '0';
        if (alipayPending) {
          final order = pending!;
          final existing = (data['plans'] as List)
              .whereType<Map>()
              .where((p) => p['id'] == order['planId'])
              .firstOrNull;
          if (existing != null) {
            final count = order['stones'] as int;
            final price = (order['cashFen'] as int) + 2 * count;
            // A resumed order keeps its original terms, including reserved stones.
            selected = Map<String, dynamic>.from(existing)
              ..['priceFen'] = price;
            if (price != existing['priceFen']) {
              selected!['description'] = existing['lifetime'] == true
                  ? tr('一次付费，永久有效，不自动续费')
                  : tr('${existing['durationMonths']} 个月有效，不自动续费');
            }
            method = count == 0 ? 'cash' : 'mixed';
            countField.text = '$count';
          }
        }
      });
    } catch (e) {
      if (sameAccount)
        setState(() {
          wallet = null;
          selected = null;
          error = e.toString().replaceFirst('Exception: ', '');
        });
    }
  }

  Future<void> checkPending({bool close = false}) async {
    if (!sameAccount || busy || !alipayPending) return;
    final id = pending!['id'] as String;
    if (close) {
      final confirmed = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
                  title: Text(t('关闭待支付订单？', 'Close pending order?')),
                  content: Text(t('关闭后才能改选其他方案。若已付款，请先查询支付结果。',
                      'Close this order to choose another plan. If you have paid, check the payment status first.')),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(c, false),
                        child: Text(tr('取消'))),
                    FilledButton(
                        onPressed: () => Navigator.pop(c, true),
                        child: Text(t('确认关闭', 'Confirm closure'))),
                  ]));
      if (confirmed != true || !sameAccount || busy || pending?['id'] != id)
        return;
    }
    setState(() {
      busy = true;
      statusError = null;
    });
    try {
      final result = close
          ? await store.request('/v1/payments/alipay/close', {'orderId': id},
              const Duration(seconds: 45))
          : await store.alipayOrderStatus(id);
      if (!sameAccount || pending?['id'] != id) return;
      switch (result['status']) {
        case 'paid':
          message(context, '支付已确认，VIP 服务已开通');
          Navigator.pop(context);
          return;
        case 'closed':
          message(context, '该支付订单已关闭');
          break;
        case 'refunded':
          message(context, t('该订单已退款。', 'This order was refunded.'));
          break;
        case 'created':
          final seconds = result['retryAfterSeconds'];
          if (result['reason'] == 'cashier_window' &&
              seconds is int &&
              seconds > 0) {
            setState(() =>
                retryCloseAt = DateTime.now().add(Duration(seconds: seconds)));
          } else {
            message(
                context,
                t('尚未确认付款，请勿重复支付。',
                    'Payment is not confirmed yet. Please do not pay twice.'));
          }
          return;
        default:
          setState(() => statusError = t('订单状态尚未确认，请重新查询支付结果。',
              'Order status is unconfirmed. Check payment again.'));
          return;
      }
      await load();
    } catch (_) {
      if (sameAccount && pending?['id'] == id) {
        setState(() => statusError = close
            ? t('暂未确认订单是否关闭，请重新查询支付结果，避免重复付款。',
                'Closure is unconfirmed. Check payment again to avoid paying twice.')
            : t('暂时无法查询支付结果，请稍后重试，避免重复付款。',
                'Payment status is unavailable. Check again later to avoid paying twice.'));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String amount(int price, int count) {
    final pieces = <String>[
      if (count > 0) tr('$count 颗石头'),
      if (price > count * 2) '¥${stoneMoney(price - 2 * count)}',
    ];
    return pieces.join(' + ');
  }

  Future<void> pay() async {
    if (!sameAccount || busy || selected == null || !enabled) return;
    final plan = selected!;
    final price = plan['priceFen'] as int;
    final currentMethod = method;
    final resumeId = pending?['id'];
    final count = method == 'stones'
        ? price ~/ 2
        : method == 'mixed'
            ? int.tryParse(countField.text)
            : 0;
    if (count == null ||
        count < 0 ||
        (resumeId == null && count > (wallet!['balance'] as int)) ||
        (method == 'mixed' && (count < 1 || count * 2 >= price))) {
      message(context, tr('石头数量不合适，请检查余额与抵扣数量。'));
      return;
    }
    final checkout = currentMethod != 'stones';
    var agreed = !checkout;
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (c) => StatefulBuilder(
              builder: (context, setDialog) => AlertDialog(
                scrollable: true,
                title: Text(tr(checkout ? '确认前往支付宝' : '确认这笔石头开销？')),
                content: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                          '${tr(plan['name'] as String)} · ${amount(price, count)}',
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Text(tr(plan['description'] as String)),
                      if (currentMethod == 'mixed')
                        Text(t('订单确认关闭或退款后，预扣的石头将返还。',
                            'Reserved tokens are returned after confirmed closure or refund.')),
                      if (checkout) ...[
                        Text(t('请核对账号与收银台金额，支付结果以平台确认为准。',
                            'Check your account and total in Alipay. Payment must be verified.')),
                        TextButton(
                            onPressed: () => Navigator.push(
                                c,
                                MaterialPageRoute(
                                    builder: (_) => const PolicyPage(
                                        initialTopic: PolicyTopic.agreement))),
                            child: Text(t(
                                '会员服务与退款规则', 'Membership and refund policy'))),
                        CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            value: agreed,
                            onChanged: (v) =>
                                setDialog(() => agreed = v ?? false),
                            title: Text(tr('我已阅读会员服务说明与退款规则'),
                                style: const TextStyle(fontSize: 13))),
                      ]
                    ]),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c, false),
                      child: Text(tr('取消'))),
                  FilledButton(
                      onPressed: agreed ? () => Navigator.pop(c, true) : null,
                      child: Text(tr(checkout ? '前往支付宝' : '确认')))
                ],
              ),
            ));
    if (confirmed != true || !sameAccount || busy || pending?['id'] != resumeId)
      return;
    setState(() => busy = true);
    try {
      if (!checkout) {
        await store.redeemStones(plan['id'] as String, price);
        if (sameAccount) message(context, tr('石头出发，VIP 到家！'));
        await load();
      } else {
        final data = await store.request('/v1/payments/alipay/checkout', {
          'planId': plan['id'],
          'stoneCount': count,
          'expectedPriceFen': price,
          if (resumeId != null) 'resumeOrderId': resumeId,
          'checkoutMode': shouldUseAlipayWap() ? 'mobile_web' : 'desktop',
        });
        if (!sameAccount) return;
        if (data['provider'] != 'alipay' ||
            data['amountFen'] != price - count * 2 ||
            (resumeId != null && data['orderId'] != resumeId) ||
            !RegExp(r'^DS[a-f0-9]{40}$')
                .hasMatch(data['orderId'] as String? ?? '')) {
          throw Exception(
              t('订单已变更，请重新核对。', 'Order updated. Please review it again.'));
        }
        openAlipayCheckout(data['checkoutUrl'] as String);
      }
    } catch (e) {
      if (sameAccount) {
        message(context, e.toString().replaceFirst('Exception: ', ''));
        await load();
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _planChoice(Map plan, {required bool available}) {
    final colors = Theme.of(context).colorScheme;
    final recommended = plan['id'] == 'year';
    final badge = switch (plan['id']) {
      'month' when plan['introOffer'] == true => t('首月特惠', 'First month'),
      'half_year' => t('冲刺备考', 'Exam prep'),
      'year' => t('推荐方案', 'Recommended'),
      'lifetime' => t('长期学习', 'Long-term study'),
      _ => null,
    };
    final months = plan['durationMonths'] as int?;
    final price = plan['priceFen'] as int;
    var detail = tr(plan['description'] as String);
    if (months != null && months > 1) {
      final average = stoneMoney((price / months).round());
      detail = t('$months 个月 · 平均每月 ¥$average',
          '$months months · ¥$average/month on average');
    }
    return Padding(
        padding: const EdgeInsets.only(bottom: 9),
        child: StudySurface(
            glass: store.glassEnabled,
            tint: backgroundTint,
            radius: 17,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
            color: recommended
                ? Color.alphaBlend(colors.primary.withAlpha(15), colors.surface)
                : colors.surface,
            borderColor: recommended
                ? colors.primary.withAlpha(160)
                : colors.onSurface.withAlpha(24),
            child: ListTile(
                contentPadding: EdgeInsets.zero,
                title: Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                          '${tr(plan['name'] as String)} · ¥${stoneMoney(price)}',
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      if (badge != null)
                        DecoratedBox(
                            decoration: BoxDecoration(
                                color: recommended
                                    ? colors.primary
                                    : colors.primary.withAlpha(21),
                                borderRadius: BorderRadius.circular(7)),
                            child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 3),
                                child: Text(badge,
                                    style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: recommended
                                            ? colors.onPrimary
                                            : colors.primary))))
                    ]),
                subtitle: Text(detail),
                trailing: const Icon(Icons.chevron_right),
                onTap: busy || !available
                    ? null
                    : () => setState(() {
                          method = cash
                              ? 'cash'
                              : mixed && !exchange
                                  ? 'mixed'
                                  : 'stones';
                          selected = Map<String, dynamic>.from(plan);
                          countField.text = '0';
                        }))));
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        final price = selected?['priceFen'] as int? ?? 0;
        final balance = wallet?['balance'] as int? ?? 0;
        final maxMixed = min(balance, max(0, (price - 1) ~/ 2));
        final count = int.tryParse(countField.text) ?? 0;
        final preview =
            wallet != null && !wallet!.containsKey('cashPaymentOpen');
        final hasTokens = exchange || mixed || preview;
        return Scaffold(
            appBar: AppBar(title: Text(t('VIP 会员', 'VIP membership'))),
            body: store.token.isEmpty || store.userId != accountId
                ? Center(child: Text(tr('账号已变更，请返回重新进入。')))
                : PageBody(children: [
                    heading(pending == null
                        ? t('选择会员方案', 'Choose your plan')
                        : t('待支付订单', 'Pending order')),
                    Text(t('VIP 包含八科完整讲义和全部 3D 牙模。到期后可手动续费，不自动扣款。',
                        'VIP includes all eight courses and every 3D tooth model. Renew manually. No automatic charges.')),
                    TextButton(
                        onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => const PolicyPage())),
                        child: Text(tr('查看服务与规则'))),
                    const SizedBox(height: 12),
                    if (hasTokens)
                      Text(t('可用余额 $balance 颗，每颗抵 ¥0.02',
                          'Available tokens $balance · ¥0.02 each')),
                    if (pending != null) ...[
                      if (alipayPending) ...[
                        if (retryCloseAt != null)
                          Text(closeHint)
                        else
                          Text(t('已有一笔待支付订单。如需更换方案，请先关闭该订单。',
                              'Close your pending order before choosing another plan.')),
                        if (statusError != null)
                          Text(statusError!,
                              style: TextStyle(
                                  color: Theme.of(context).colorScheme.error)),
                        if (busy) const LinearProgressIndicator(),
                        Wrap(spacing: 12, children: [
                          TextButton(
                              onPressed: busy ? null : () => checkPending(),
                              child: Text(t('查询支付结果', 'Check payment'))),
                          TextButton(
                              onPressed:
                                  busy ? null : () => checkPending(close: true),
                              child: Text(t('关闭订单', 'Close order'))),
                        ]),
                      ] else
                        Text(t('请在原支付渠道处理待支付订单。',
                            'Please finish your existing order with its payment provider.')),
                    ],
                    if (wallet != null &&
                        !cash &&
                        !hasTokens &&
                        pending == null)
                      Text(t('当前账号或设备暂不可购买。',
                          'Purchase is unavailable for this account or device.')),
                    if (error != null) ...[
                      Text(error!),
                      TextButton(onPressed: load, child: Text(tr('重试')))
                    ],
                    if (wallet == null && error == null)
                      const LinearProgressIndicator(),
                    if (wallet != null && selected == null && pending == null)
                      for (final raw in wallet!['plans'] as List)
                        _planChoice(raw as Map, available: cash || hasTokens),
                    if (selected != null) ...[
                      heading(
                          '${tr(selected!['name'] as String)} · ¥${stoneMoney(price)}'),
                      Text(tr(selected!['description'] as String)),
                      if (pending == null)
                        TextButton(
                            onPressed: busy
                                ? null
                                : () => setState(() => selected = null),
                            child: Text(tr('重选方案'))),
                      if (pending == null)
                        for (final option in [
                          if (exchange || preview)
                            (
                              'stones',
                              usesEnglish
                                  ? 'Token payment · ${price ~/ 2}'
                                  : '羟基磷灰石支付 · ${price ~/ 2} 颗'
                            ),
                          if (mixed || preview)
                            ('mixed', t('组合支付 · 石头 + 支付宝', 'Tokens + Alipay')),
                          if (cash || preview)
                            ('cash', '${tr('支付宝支付')} · ¥${stoneMoney(price)}')
                        ])
                          ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(
                                  method == option.$1
                                      ? Icons.radio_button_checked
                                      : Icons.radio_button_off,
                                  color: teal),
                              title: Text(option.$2),
                              onTap: busy
                                  ? null
                                  : () => setState(() => method = option.$1)),
                      if (pending != null)
                        Text('${tr('支付宝支付')} · ${amount(price, count)}'),
                      if (method == 'mixed' && pending == null) ...[
                        TextField(
                            controller: countField,
                            keyboardType: TextInputType.number,
                            enabled: !busy,
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                                labelText: tr('使用石头数量（最多 $maxMixed）'))),
                        TextButton(
                            onPressed: busy
                                ? null
                                : () => setState(
                                    () => countField.text = '$maxMixed'),
                            child: Text(tr('使用最大可抵扣数量'))),
                        Text(count >= 0 && count <= maxMixed
                            ? tr(
                                '抵扣 ¥${stoneMoney(count * 2)}，还需支付宝支付 ¥${stoneMoney(price - count * 2)}')
                            : tr('请填写 1–$maxMixed 之间的整数')),
                      ],
                      if (!enabled)
                        Padding(
                            padding: EdgeInsets.symmetric(vertical: 12),
                            child: Text(t('当前支付方式暂不可用。',
                                'This payment method is unavailable.'))),
                      const SizedBox(height: 14),
                      if (retryCloseAt == null && statusError == null)
                        FilledButton(
                            onPressed: enabled &&
                                    !busy &&
                                    (method != 'stones' ||
                                        balance >= price ~/ 2) &&
                                    (method != 'mixed' ||
                                        pending != null ||
                                        (count > 0 && count <= maxMixed))
                                ? pay
                                : null,
                            child: Text(tr(busy
                                ? '正在处理…'
                                : method == 'stones'
                                    ? '使用 ${price ~/ 2} 颗兑换'
                                    : pending != null
                                        ? t('继续支付', 'Resume payment')
                                        : method == 'cash'
                                            ? t('确认支付金额', 'Review payment')
                                            : '确认组合与金额'))),
                      if (method == 'stones' && balance < price ~/ 2)
                        Text(tr('还差 ${price ~/ 2 - balance} 颗，学习一下，小金库就长大一点。')),
                    ],
                  ]));
      });
}
