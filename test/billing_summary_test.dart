// 가격 V4(12-05): 요약 응답 해석 · 게시 시트 상태(1a·1b·2a·2b)와 처음 골라 둘 것 · 44,500 비교 줄 조건
import 'dart:convert';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:iljujob/presentation/screens/plan_hub_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/data/models/subscription_product_config.dart';
import 'package:iljujob/data/services/billing_service.dart';
import 'package:iljujob/presentation/screens/plan_checkout.dart';

void main() {
  setUp(() {
    final visibility = VisibilityDetectorController.instance;
    final interval = visibility.updateInterval;
    visibility.updateInterval = Duration.zero;
    addTearDown(() => visibility.updateInterval = interval);
  });
  test('전화 면접 구독 비교는 알려진 문구 두 개만 적용한다', () {
    for (final arm in ['v1_a', 'v1_b']) {
      expect(BillingSummary.fromJson({'phoneOffer': arm}).phoneOffer, arm);
    }
    expect(BillingSummary.fromJson({}).phoneOffer, isNull);
    expect(BillingSummary.fromJson({'phoneOffer': 'unknown'}).phoneOffer, isNull);
  });
  final summaryJson = {
    'ok': true,
    'passes': {'instant': 2, 'urgent': 1, 'urgentSaleEnded': true},
    'subscription': null,
    'free': {'used': 3, 'limit': 3, 'nextPublishDelayHours': 12},
    'instantPaidThisMonth': 4,
    'forSale': {
      'passes': [
        {'id': 'instant_1', 'kind': 'instant', 'name': '바로 공개 이용권', 'amount': 8900, 'count': 1, 'iosProductId': 'com.iljujob.pass1', 'portoneProductId': 'instant_1'},
      ],
      'subscriptions': [
        {'id': 'sub-v4-many', 'kind': 'subscription', 'name': '많이 올리는 사장님', 'amount': 9900, 'plan': 'many', 'version': 'v4', 'phoneTerms': 'AI 전화 면접 결제 기간마다 모든 공고 합산 최대 5통 · 총 20분', 'aiTerms': '140만 단위까지'},
        {'id': 'sub-v4-fast', 'kind': 'subscription', 'name': '급하게 구하는 사장님', 'amount': 39900, 'plan': 'fast', 'version': 'v4', 'phoneTerms': 'AI 전화 면접 결제 기간마다 모든 공고 합산 최대 30통 · 총 100분'},
      ],
    },
  };

  for (final arm in ['v1_a', 'v1_b']) {
    testWidgets('9,900원은 모두 5통, 39,900원은 B에서만 첫 화면 강조 ($arm)', (t) async {
      SharedPreferences.setMockInitialValues({'accessToken': 't', 'userId': 1});
      final client = MockClient((req) async => http.Response(
        jsonEncode(req.url.path.endsWith('/billing/summary') ? {...summaryJson, 'phoneOffer': arm} : {'active': false}),
        200, headers: {'content-type': 'application/json; charset=utf-8'},
      ));
      await http.runWithClient(() async {
        await t.pumpWidget(const MaterialApp(home: PlanHubScreen()));
        await t.pumpAndSettle();
        await t.scrollUntilVisible(find.text('급하게 구하는 사장님'), 200);
        expect(find.textContaining('바로 공개 횟수 제한 없음'), findsWidgets);
        expect(find.textContaining('최대 5통 · 총 20분'), findsOneWidget);
        expect(find.textContaining('최대 30통 · 총 100분'), arm == 'v1_b' ? findsOneWidget : findsNothing);
      }, () => client);
    });
  }

  testWidgets('전화 한도 소진 뒤 구독 상품을 못 불러와도 단건 결제로 바뀌지 않는다', (t) async {
    SharedPreferences.setMockInitialValues({'accessToken':'t','userId':1});
    await http.runWithClient(() async {
      await t.pumpWidget(const MaterialApp(home: PlanHubScreen(source:'applicant_phone_limit',initialPick:'many')));
      await t.pumpAndSettle();
      expect(find.text('다시 확인하기'),findsOneWidget);
      expect(find.textContaining('결제하기'),findsNothing);
    },()=>MockClient((req) async=>http.Response('{}',200)));
  });

  for (final source in ['post_free_limit','applicant_phone_limit']) {
    testWidgets('소진 경로별 혜택과 가격 비교 $source', (t) async {
      SharedPreferences.setMockInitialValues({'accessToken':'t','userId':1});
      t.view.devicePixelRatio=1;
      t.view.physicalSize=const Size(320,640);
      addTearDown(t.view.reset);
      await http.runWithClient(() async {
        await t.pumpWidget(MaterialApp(home:PlanHubScreen(source:source,initialPick:'many')));
        await t.pumpAndSettle();
        expect(find.textContaining('건당 8,900원 별도'),findsOneWidget);
        final p=t.getTopLeft(find.textContaining('최대 5통')).dy;
        final f=t.getTopLeft(find.textContaining('12시간 뒤 공개 · 횟수')).dy;
        expect(p<f,source=='applicant_phone_limit');
        expect(find.textContaining('39,900원'),findsNothing);
        final compare=find.text('바로 공개도 무제한인 요금제 비교');
        await t.ensureVisible(compare);
        await t.pumpAndSettle();
        await t.tap(compare);
        await t.pumpAndSettle();
        expect(find.textContaining('39,900원'),findsWidgets);
        expect(t.takeException(),isNull);
        await t.pumpWidget(const SizedBox());
      },()=>MockClient((req) async=>http.Response(jsonEncode(req.url.path.endsWith('/billing/summary') ? summaryJson : {'active':false}),200,headers:{'content-type':'application/json; charset=utf-8'})));
    });
  }

  testWidgets('결제 화면에서 복원과 문의 메일을 구분한다', (t) async {
    SharedPreferences.setMockInitialValues({'accessToken': 't', 'userId': 1});
    final client = MockClient((req) async => http.Response(
      jsonEncode(req.url.path.endsWith('/billing/summary') ? summaryJson : {'active': false}),
      200, headers: {'content-type': 'application/json; charset=utf-8'},
    ));
    await http.runWithClient(() async {
      await t.pumpWidget(const MaterialApp(home: PlanHubScreen()));
      await t.pumpAndSettle();
      final mail = find.text('결제 문의 메일 보내기');
      await t.scrollUntilVisible(mail, 300);
      expect(mail, findsOneWidget);
      expect(find.text('결제 내역·문의'), findsNothing);
    }, () => client);
  });

  testWidgets('passOnly: 바로 공개 이용권 1장만 — 무료·구독 줄 없음, 환급 문구 하나', (t) async {
    SharedPreferences.setMockInitialValues({'accessToken': 't', 'userId': 1});
    final client = MockClient((req) async => http.Response(
      jsonEncode(req.url.path.endsWith('/billing/summary') ? summaryJson : {'active': false}),
      200, headers: {'content-type': 'application/json; charset=utf-8'},
    ));
    await http.runWithClient(() async {
      await t.pumpWidget(const MaterialApp(home: PlanHubScreen(passOnly: true, initialPick: 'fast')));
      await t.pumpAndSettle();
      expect(find.text('바로 공개 이용권 1장'), findsOneWidget);
      expect(find.text('무료'), findsNothing);
      expect(find.text('많이 올리는 사장님'), findsNothing);
      expect(find.text('급하게 구하는 사장님'), findsNothing);
      expect(find.text('구독하지 않았어요'), findsNothing);
      expect(find.textContaining('공고가 끝날 때까지 지원·채팅이 한 번도 없으면'), findsWidgets);
    }, () => client);
  });

  test('요약 응답 — 판매 상품·무료 소진·44,500 비교 줄', () {
    final s = BillingSummary.fromJson(summaryJson);
    expect(s.instantPasses, 2);
    expect(s.urgentPasses, 1);
    expect(s.freeExhausted, isTrue);
    expect(s.pass.iosProductId, 'com.iljujob.pass1');
    expect(s.subscriptionFor('many')!.iosProductId, 'kr.co.iljujob.sub.lite'); // 계약 변경 2: iOS 기존 상품
    expect(s.subscriptionFor('fast')!.iosProductId, 'kr.co.iljujob.sub.pro');
    expect(s.subscriptionFor('fast')!.amount, 39900);
    expect(s.subscriptionFor('fast')!.portoneProductId, 'sub-v4-fast');
    expect(s.fastCompareLine, '단건이면 44,500원');
    expect(BillingSummary.fromJson({...summaryJson, 'instantPaidThisMonth': 3}).fastCompareLine, isNull);
    // 무제한(-1)이면 다 쓴 게 아니다
    expect(BillingSummary.fromJson({...summaryJson, 'free': {'used': 9, 'limit': -1}}).freeExhausted, isFalse);
  });

  test('판매 목록이 없으면(옛 서버) 바로 공개 1장만 판다 — V4 구독은 옛 서버가 지급 못 한다', () {
    const s = BillingSummary(fromLegacy: true);
    expect(s.forSale.map((p) => p.id), ['instant_1']);
    expect(s.subscriptionFor('many'), isNull);
  });

  test('시트 상태와 처음 골라 둘 것', () {
    expect(publishSheetState(freeExhausted: false, canInstantWithoutPay: false, workSoon: false), '1a');
    expect(publishSheetState(freeExhausted: false, canInstantWithoutPay: true, workSoon: false), '1b');
    expect(publishSheetState(freeExhausted: true, canInstantWithoutPay: false, workSoon: false), '2a');
    expect(publishSheetState(freeExhausted: true, canInstantWithoutPay: false, workSoon: true), '2b');
    expect(publishDefaultChoice(allowFree: true, canInstantWithoutPay: false), 'free');
    expect(publishDefaultChoice(allowFree: false, canInstantWithoutPay: false, initialChoice: 'instant'), isNull);
    expect(publishDefaultChoice(allowFree: false, canInstantWithoutPay: true), 'instant');
    expect(publishDefaultChoice(allowFree: true, canInstantWithoutPay: true, initialChoice: 'free'), 'free');
  });

  test('근무 이틀 안 · 늦는 시간 글자', () {
    final now = DateTime.utc(2026, 12, 5, 21, 0);
    expect(workWithinTwoDays(DateTime.utc(2026, 12, 6, 9, 0), now), isTrue);
    expect(workWithinTwoDays(DateTime.utc(2026, 12, 9, 9, 0), now), isFalse);
    expect(workWithinTwoDays(null, now), isFalse);
    expect(workDayWord(DateTime.utc(2026, 12, 6, 9, 0), now), '내일');
    expect(durationWords(const Duration(minutes: 40)), '40분');
    expect(durationWords(const Duration(hours: 1, minutes: 30)), '1시간 30분');
  });

  test('V4 구독 상품도 거래 검증 대상이다', () {
    expect(isSubscriptionProductId('kr.co.iljujob.sub.lite'), isTrue);
    expect(isSubscriptionProductId('kr.co.iljujob.sub.pro'), isTrue);
    expect(isSubscriptionProductId('sub-v4-fast'), isTrue);
    expect(subscriptionBenefitLabels('fast', 'v4').first, contains('바로 공개 횟수 제한 없음'));
  });

  test('검증은 서버가 분명히 성공이라고 할 때만 성공 — PortOne 아직 결제 전(200 {status})은 실패', () {
    expect(isExplicitVerifySuccess('/api/pass/verify', {'ok': true, 'remaining': 1}), isTrue);
    expect(isExplicitVerifySuccess('/api/pass/verify', {'message': '결제되지 않은 상태입니다.', 'status': 'ready'}), isFalse);
    expect(isExplicitVerifySuccess('/api/pass/verify-ios', {'message': 'x'}), isFalse);
    expect(isExplicitVerifySuccess('/api/iap/verify', {'ok': true}), isTrue);
    expect(isExplicitVerifySuccess('/api/subscription/activate', {'message': 'many 구독 활성화 완료', 'alreadyProcessed': false}), isTrue);
    expect(isExplicitVerifySuccess('/api/subscription/activate', {'message': '서버 오류'}), isFalse);
  });

  test('구독 중: 안드로이드 같은 구독만 30일 연장 · 다른 구독·iOS는 막음 · conflict는 성공 아님', () {
    const s = BillingSummary(subscription: BillingSubscription(plan: 'many', name: '많이 올리는 사장님'));
    expect(s.canBuySubscription('many', isIos: false), isTrue);
    expect(s.isExtension('many', isIos: false), isTrue);
    expect(s.canBuySubscription('fast', isIos: false), isFalse);
    expect(s.canBuySubscription('many', isIos: true), isFalse);
    expect(const BillingSummary().canBuySubscription('fast', isIos: true), isTrue);
    expect(
      isExplicitVerifySuccess('/api/subscription/activate', {'conflict': 'different_plan_active', 'plan': 'fast', 'message': '이미 구독 중이라 지금 구독을 30일 늘렸어요'}),
      isFalse,
    );
  });

  test('최근 결제 한 줄: 이름 · 날짜 · 금액, 값이 비면 null', () {
    final l = BillingService.lastPaymentLine({'at': '2026-12-06T03:00:00.000Z', 'name': '바로 공개 1개', 'amount': 8900});
    expect(l!.name, '바로 공개 1개');
    expect(l.value, '12/6 · 8,900원');
    expect(BillingService.lastPaymentLine({'name': 'x'}), isNull);
  });
}
