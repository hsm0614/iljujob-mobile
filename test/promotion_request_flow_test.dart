import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/data/services/ad_request_service.dart';
import 'package:iljujob/presentation/screens/post_job/promotion_request_screen.dart';
import 'package:iljujob/utils/ad_banner_image.dart';

/// 광고 하기(12-11) — 이미지 → 연결 → 확인·결제. 저장이 먼저, 결제창은 그다음, 돈은 두 번 나가지 않는다
class FakeAdRequestApi implements AdRequestApi {
  FakeAdRequestApi({this.mine = const [], this.completeFails = 0});
  List<AdRequestSummary> mine;
  int completeFails, orders = 0, completes = 0;
  AdRequestDraft? submitted;

  @override
  Future<List<AdRequestSummary>> fetchMine() async => mine;
  @override
  Future<List<AdEligibleJob>> fetchEligibleJobs() async => const [
    AdEligibleJob(id: 11, title: '내일 하루 알바', endDate: '2020-01-01'),
    AdEligibleJob(id: 12, title: '현장 알바 모집', location: '서울 마포구'),
  ];
  @override
  Future<int> submit(AdRequestDraft draft) async {
    submitted = draft;
    return 42;
  }

  @override
  Future<AdOrder> order(int id, {required String name}) async {
    orders++;
    return (merchantUid: 'ad_1', amount: 50000, name: '홈 배너', userCode: null, tel: '');
  }

  @override
  Future<String?> complete(int id, {required String impUid, required String merchantUid}) async {
    completes++;
    if (completeFails-- > 0) throw Exception('확인 실패');
    return null;
  }
}

const pending = AdRequestSummary(id: 42, kind: 'home_banner', title: '우리 가게', status: 'payment_pending', destinationType: 'internal_job', jobId: 12, imageUrl: '/uploads/banners/a.png');

void main() {
  testWidgets('홈에서 신청 중인 공고로 다시 들어오면 새 결제 대신 신청 목록을 연다', (t) async {
    final api = FakeAdRequestApi(mine: [pending]);
    await t.pumpWidget(MaterialApp(home: PromotionRequestScreen(api: api, initialJobId: 12)));
    await t.pumpAndSettle();
    expect(find.text('우리 가게'), findsOneWidget);
    expect(api.orders, 0);
    expect(api.submitted, isNull);
  });
  Future<void> open(WidgetTester t, FakeAdRequestApi api, {Future<String?> Function(AdOrder, String)? pay, double scale = 1}) async {
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpWidget(MaterialApp(home: PromotionRequestScreen(api: api, pay: pay ?? (_, _) async => 'imp_1')));
    await t.pumpAndSettle();
  }

  Future<void> press(WidgetTester t, String label) async {
    await t.ensureVisible(find.text(label));
    await t.tap(find.text(label));
    await t.pumpAndSettle();
  }

  testWidgets('글자로 만들기 → 내 공고 → 결제하면 등록된다. 큰 글씨 320폭에서도 넘치지 않는다', (t) async {
    final api = FakeAdRequestApi();
    await open(t, api, scale: 1.3);
    expect(find.text('광고 문의하기'), findsNothing);
    await press(t, '다음');
    expect(find.text('광고 이미지를 골라 주세요.'), findsOneWidget);
    await press(t, '글자로 만들기');
    await t.enterText(find.byKey(const Key('ad_title')), '주말 홀서빙 모집');
    // 이미지 그리기는 실제 시간이 든다 — 여러 시험이 함께 돌면 느려서, 다 그릴 때까지 기다린다
    for (var i = 0; i < 100 && find.text('여기에 내 이미지가 보여요').evaluate().isNotEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await t.pump(const Duration(milliseconds: 100));
    }
    await press(t, '다음');
    expect(find.text('누르면 어디로 갈까요?'), findsOneWidget);
    expect(find.textContaining('고를 수 없어요'), findsOneWidget); // 광고보다 먼저 끝나는 공고
    await press(t, '다음');
    expect(find.text('현장 알바 모집'), findsOneWidget);
    await t.tap(find.text('50,000원 결제하고 등록하기'));
    for (var i = 0; i < 100 && find.text('광고를 등록했어요').evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50))); // 이미지를 파일로 쓰는 동안
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.pumpAndSettle();
    expect(find.text('광고를 등록했어요'), findsOneWidget);
    expect((api.submitted!.title, api.submitted!.jobId, api.submitted!.imageFile != null), ('주말 홀서빙 모집', 12, true));
    expect((api.orders, api.completes), (1, 1));
    expect(t.takeException(), isNull);
  });

  testWidgets('결제를 취소하면 3단계에 남고 이어서 결제할 수 있다', (t) async {
    final api = FakeAdRequestApi(mine: [pending]);
    await open(t, api, pay: (_, _) async => null);
    expect(find.text('결제 전'), findsOneWidget);
    await press(t, '결제하기');
    await press(t, '50,000원 결제하고 등록하기');
    expect(find.textContaining('결제를 취소했어요'), findsOneWidget);
    expect((api.submitted!.requestId, api.submitted!.title, api.completes), (42, '우리 가게', 0));
    t.takeException(); // 시험에선 그림을 못 받는다
  });

  testWidgets('결제했는데 확인이 안 되면 다시 눌러도 결제창을 또 열지 않는다', (t) async {
    var windows = 0;
    final api = FakeAdRequestApi(mine: [pending], completeFails: 3);
    await open(t, api, pay: (_, _) async => 'imp_${++windows}');
    await press(t, '결제하기');
    await t.tap(find.text('50,000원 결제하고 등록하기'));
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    expect(find.textContaining('결제를 확인하지 못했어요'), findsOneWidget);
    await press(t, '결제 다시 확인하기');
    expect(find.text('광고를 등록했어요'), findsOneWidget);
    expect((windows, api.orders), (1, 1));
    t.takeException();
  });

  test('시작일·공고 기간·주소는 웹과 같게 센다', () {
    final fri = DateTime.utc(2026, 12, 11, 5); // 금 14시 KST
    expect(adStartOptions('', fri), [('', '바로'), ('2026-12-12', '내일'), ('2026-12-14', '다음 주 월요일')]);
    expect(adStartOptions('', DateTime.utc(2026, 12, 13, 5)).length, 2); // 일요일: 내일이 월요일
    expect(adLastDay('', fri), '2027-01-09');
    expect(adLastDay('2026-12-14', fri), '2027-01-12');
    expect(adJobFits(const AdEligibleJob(id: 1, title: 'a', endDate: '2027-01-08'), '', fri), isFalse);
    expect(adUrl('instagram.com/a'), 'https://instagram.com/a');
    expect(adUrl('http://a.kr'), 'https://a.kr');
    expect(adUrl('가게'), isNull);
  });

  testWidgets('이미지는 1600×400으로 맞춘다', (t) async {
    await t.runAsync(() async {
      final text = await adTextBanner('아주 긴 제목을 넣어도 한 줄에 들어간다', '한 줄', adColors.first.$2);
      final photo = await adPhotoBanner(text);
      for (final png in [text, photo]) {
        final img = (await (await ui.instantiateImageCodec(png)).getNextFrame()).image;
        expect((img.width, img.height), (1600, 400));
      }
    });
  });
}
