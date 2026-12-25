import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dentstudy/app/shared.dart' as app;
import 'package:dentstudy/features/profile/stone_wallet_page.dart';

const id = 'DS0123456789abcdef0123456789abcdef01234567';

Map<String, dynamic> get pending => {
      'id': id,
      'provider': 'alipay',
      'cashFen': 100,
      'stones': 0,
      'planId': 'month',
    };

Map<String, dynamic> wallet(
        {Map<String, dynamic>? order, bool cash = true, bool mixed = false}) =>
    {
      'balance': 0,
      'cashPaymentOpen': cash,
      'mixedPaymentOpen': mixed,
      'redemptionOpen': false,
      'pendingOrder': order,
      'plans': <Map<String, dynamic>>[
        {
          'id': 'month',
          'name': '月卡',
          'priceFen': 1590,
          'durationMonths': 1,
          'displayPrice': '15.90',
          'description': '每月 ¥15.90，手动续费，不自动扣款'
        },
        {
          'id': 'quarter',
          'name': '季卡',
          'priceFen': 3590,
          'durationMonths': 3,
          'displayPrice': '35.90',
          'description': '3 个月有效，不自动续费'
        }
      ],
    };
http.Response jsonResponse(Map<String, dynamic> data) =>
    http.Response(jsonEncode(data), 200,
        headers: {'content-type': 'application/json; charset=utf-8'});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    app.store.prefs = await SharedPreferences.getInstance();
    app.store.token = 'mock-token';
    app.store.userId = 'vip-preview';
    app.store.baseUrl = 'https://membership.invalid';
    app.store.email = 'learner@example.invalid';
    app.store.glassEnabled = false;
    app.store.themeColorKey = 'teal';
  });

  Future<void> enter(WidgetTester t) async {
    await t.pumpWidget(const MaterialApp(home: StoneVipPage()));
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, String text) async {
    final f = find.text(text);
    expect(f, findsOneWidget);
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  testWidgets('first month and plan labels remain clear on a small phone',
      (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 740);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final prices = wallet();
    final plans = prices['plans'] as List<Map<String, dynamic>>;
    plans[0] = {
      ...plans.first,
      'priceFen': 990,
      'displayPrice': '9.90',
      'introOffer': true,
      'description': '首月 ¥9.90，之后每月 ¥15.90，手动续费，不自动扣款',
    };
    for (final (key, name, fen, months) in [
      ('half_year', '半年卡', 5990, 6),
      ('year', '年卡', 8990, 12),
      ('lifetime', '终身 VIP', 23900, null),
    ]) {
      plans.add({
        'id': key,
        'name': name,
        'priceFen': fen,
        'durationMonths': months,
        'displayPrice': stoneMoney(fen),
        'description': '一次性付款'
      });
    }
    await http.runWithClient(() async {
      await enter(t);
      expect(find.text('月卡 · ¥9.90'), findsOneWidget);
      expect(find.text('首月特惠'), findsOneWidget);
      expect(find.textContaining('之后每月 ¥15.90'), findsOneWidget);
      await t.ensureVisible(find.text('年卡 · ¥89.90'));
      await t.pumpAndSettle();
      expect(find.text('冲刺备考'), findsOneWidget);
      expect(find.text('推荐方案'), findsOneWidget);
      expect(find.text('12 个月 · 平均每月 ¥7.49'), findsOneWidget);
      expect(find.text('长期学习'), findsOneWidget);
      expect(find.text('终身 VIP · ¥239.00'), findsOneWidget);
      await tap(t, '年卡 · ¥89.90');
      expect(find.text('年卡 · ¥89.90'), findsOneWidget);
      expect(t.takeException(), isNull);
    }, () => MockClient((_) async => jsonResponse(prices)));
  });

  testWidgets(
      'cash unavailable leaves plans read-only and all token payment methods hidden',
      (t) async {
    await http.runWithClient(() async {
      await enter(t);
      final row =
          t.widget<ListTile>(find.widgetWithText(ListTile, '月卡 · ¥15.90'));
      expect(row.onTap, isNull);
      expect(find.text('组合支付 · 石头 + 支付宝'), findsNothing);
      expect(find.text('确认支付金额'), findsNothing);
      expect(find.textContaining('请勿充值'), findsNothing);
    },
        () => MockClient((request) async {
              expect(request.method, 'GET');
              return jsonResponse(wallet(cash: false));
            }));
  });
  testWidgets(
      'pending order displays original amount, query and explicit close only before switching plans',
      (t) async {
    int closeCount = 0, queries = 0;
    await http.runWithClient(() async {
      await enter(t);
      expect(find.text('月卡 · ¥1.00'), findsOneWidget);
      expect(find.text('季卡 · ¥35.90'), findsNothing);
      expect(find.text('重选方案'), findsNothing);
      expect(find.text('1 个月有效，不自动续费'), findsOneWidget);
      await tap(t, '查询支付结果');
      expect(queries, 1);
      await tap(t, '关闭订单');
      await tap(t, '取消');
      expect(closeCount, 0);
      expect(find.text('季卡 · ¥35.90'), findsNothing);
      await tap(t, '关闭订单');
      await tap(t, '确认关闭');
      expect(closeCount, 1);
      expect(find.text('季卡 · ¥35.90'), findsOneWidget);
      expect(find.text('关闭订单'), findsNothing);
      expect(t.takeException(), isNull);
    },
        () => MockClient((request) async {
              if (request.url.path == '/v1/stones')
                return jsonResponse(
                    wallet(order: closeCount == 0 ? pending : null));
              if (request.url.path == '/v1/payments/alipay/orders/$id') {
                expect(request.method, 'GET');
                queries++;
                return jsonResponse({'id': id, 'status': 'created'});
              }
              expect(request.url.path, '/v1/payments/alipay/close');
              expect(request.method, 'POST');
              expect(jsonDecode(request.body), {'orderId': id});
              closeCount++;
              return jsonResponse({'orderId': id, 'status': 'closed'});
            }));
  });
  testWidgets(
      'cashier window keeps status checks available until close succeeds',
      (t) async {
    int closes = 0;
    await http.runWithClient(() async {
      await enter(t);
      await tap(t, '关闭订单');
      await tap(t, '确认关闭');
      expect(find.textContaining('约 3 分钟后可再次关闭订单'), findsOneWidget);
      expect(find.text('继续支付'), findsNothing);
      await tap(t, '查询支付结果');
      expect(find.textContaining('支付宝尚未建单'), findsOneWidget);
      expect(find.text('季卡 · ¥35.90'), findsNothing);
      await t.pump(const Duration(minutes: 3));
      await tap(t, '关闭订单');
      await tap(t, '确认关闭');
      expect(closes, 2);
      expect(find.textContaining('支付宝尚未建单'), findsNothing);
      expect(find.text('月卡 · ¥1.00'), findsNothing);
      expect(find.text('继续支付'), findsNothing);
      expect(find.text('季卡 · ¥35.90'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
        () => MockClient((request) async {
              if (request.url.path == '/v1/stones') {
                return jsonResponse(wallet(order: closes < 2 ? pending : null));
              }
              if (request.url.path == '/v1/payments/alipay/orders/$id') {
                return jsonResponse({'id': id, 'status': 'created'});
              }
              expect(request.url.path, '/v1/payments/alipay/close');
              expect(jsonDecode(request.body), {'orderId': id});
              closes++;
              return jsonResponse(closes == 1
                  ? {
                      'orderId': id,
                      'status': 'created',
                      'reason': 'cashier_window',
                      'retryAfterSeconds': 145
                    }
                  : {'orderId': id, 'status': 'closed'});
            }));
  });

  testWidgets('failed closure can be rechecked and resolved as refunded',
      (t) async {
    bool refunded = false;
    await http.runWithClient(() async {
      await enter(t);
      await tap(t, '关闭订单');
      await tap(t, '确认关闭');
      expect(find.textContaining('暂未确认订单是否关闭'), findsOneWidget);
      expect(find.text('继续支付'), findsNothing);
      await tap(t, '查询支付结果');
      expect(find.text('该订单已退款。'), findsOneWidget);
      expect(find.text('关闭订单'), findsNothing);
      expect(find.text('月卡 · ¥1.00'), findsNothing);
      expect(find.text('季卡 · ¥35.90'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
        () => MockClient((request) async {
              if (request.url.path == '/v1/stones') {
                return jsonResponse(wallet(order: refunded ? null : pending));
              }
              if (request.url.path == '/v1/payments/alipay/close') {
                throw http.ClientException('connection lost');
              }
              expect(request.url.path, '/v1/payments/alipay/orders/$id');
              refunded = true;
              return jsonResponse({'id': id, 'status': 'refunded'});
            }));
  });

  for (final resume in [true, false]) {
    testWidgets(
        'web cash checkout requires consent and respects the confirmed total, resume=$resume',
        (t) async {
      int posts = 0;
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(375, 760);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await http.runWithClient(() async {
        await enter(t);
        if (!resume) await tap(t, '月卡 · ¥15.90');
        expect(find.text('组合支付 · 石头 + 支付宝'), findsNothing);
        expect(find.textContaining('羟基磷灰石支付'), findsNothing);
        await tap(t, resume ? '继续支付' : '确认支付金额');
        expect(find.text('确认前往支付宝'), findsOneWidget);
        expect(
            t
                .widget<FilledButton>(
                    find.widgetWithText(FilledButton, '前往支付宝'))
                .onPressed,
            isNull);
        expect(posts, 0);
        await tap(t, '我已阅读会员服务说明与退款规则');
        await tap(t, '前往支付宝');
        expect(posts, 1);
        expect(find.text('订单已变更，请重新核对。'), findsOneWidget);
        expect(t.takeException(), isNull);
      },
          () => MockClient((request) async {
                if (request.method == 'GET') {
                  expect(request.url.path, '/v1/stones');
                  return jsonResponse(wallet(order: resume ? pending : null));
                }
                expect(request.url.path, '/v1/payments/alipay/checkout');
                final body = jsonDecode(request.body) as Map;
                expect(body['stoneCount'], 0);
                expect(body['expectedPriceFen'], resume ? 100 : 1590);
                expect(body['planId'], 'month');
                expect(body['resumeOrderId'], resume ? id : null);
                expect(body['checkoutMode'], anyOf('desktop', 'mobile_web'));
                posts++;
                // Never return a cashier URL. A mismatched amount must stop navigation.
                return jsonResponse(
                    {'orderId': id, 'provider': 'alipay', 'amountFen': 9012});
              }));
    }, skip: !kIsWeb);
  }
}
