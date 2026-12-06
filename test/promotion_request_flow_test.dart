import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/data/services/ad_request_service.dart';
import 'package:iljujob/presentation/screens/post_job/promotion_request_screen.dart';
import 'package:iljujob/presentation/widgets/albailju_common.dart';

class FakeAdRequestApi implements AdRequestApi {
  FakeAdRequestApi({this.mine = const []});
  final List<AdRequestSummary> mine;
  AdRequestDraft? submitted;

  @override
  Future<List<AdRequestSummary>> fetchMine() async => mine;

  @override
  Future<List<AdEligibleJob>> fetchEligibleJobs() async => [
    const AdEligibleJob(id: 12, title: '현장 알바 모집'),
  ];

  @override
  Future<int> submit(AdRequestDraft draft) async {
    submitted = draft;
    return 42;
  }
}

void main() {
  testWidgets('작은 화면에서도 채용 카드 미리보기의 신청 버튼까지 스크롤할 수 있다', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      MaterialApp(home: PromotionRequestScreen(api: FakeAdRequestApi())),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AlbailjuAppBar), findsOneWidget);
    await tester.scrollUntilVisible(find.text('회사 지원 페이지로 받기'), 180, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('회사 지원 페이지로 받기'));
    await tester.pumpAndSettle();
    for (final entry
        in <Key, String>{
          const Key('ad_company_name'): '테스트기업',
          const Key('ad_title'): '전국 현장직 장기 모집',
          const Key('ad_description'): '현장 업무와 지원 자격을 확인해 주세요. ' * 8,
          const Key('ad_destination_url'): 'https://example.com/apply',
        }.entries) {
      await tester.scrollUntilVisible(
        find.byKey(entry.key),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(find.byKey(entry.key), entry.value);
    }
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('신청 내용 확인'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('신청 내용 확인'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('검수 신청'),
      120,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('검수 신청'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('작은 휴대폰 폭에서도 신청 선택과 문의가 보인다', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      MaterialApp(home: PromotionRequestScreen(api: FakeAdRequestApi())),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('광고 문의하기'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('진행 순서'), findsOneWidget);
    expect(find.text('광고 문의하기'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('비Android 앱에서는 검수 승인 광고에 인앱 결제 대신 결제 문의를 보인다', (tester) async {
    final api = FakeAdRequestApi(
      mine: const [
        AdRequestSummary(
          id: 7,
          kind: 'home_banner',
          title: '테스트 배너',
          status: 'content_approved',
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(home: PromotionRequestScreen(api: api)),
    );
    await tester.pumpAndSettle();
    expect(find.text('검수 통과'), findsOneWidget);
    expect(find.text('결제하기'), findsNothing);
    expect(find.text('결제 문의하기'), findsOneWidget);
  });

  testWidgets('게시 중인 공고가 있으면 내 공고로 받기가 기본이고 제목이 채워진다', (tester) async {
    final api = FakeAdRequestApi();
    await tester.pumpWidget(MaterialApp(home: PromotionRequestScreen(api: api)));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('ad_title')), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('현장 알바 모집'), findsWidgets); // 공고 목록 + 제목 칸
    expect(find.byKey(const Key('ad_destination_url')), findsNothing);
  });

  testWidgets('광고 문의하기는 고객센터가 아니라 광고 문의 양식을 연다', (tester) async {
    await tester.pumpWidget(MaterialApp(home: PromotionRequestScreen(api: FakeAdRequestApi())));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('광고 문의하기'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('광고 문의하기'));
    await tester.pumpAndSettle();
    expect(find.text('광고 문의'), findsOneWidget);
    expect(find.text('문의 보내기'), findsOneWidget);
  });

  testWidgets('미리보기 카드가 입력한 제목을 그대로 보여 준다', (tester) async {
    await tester.pumpWidget(MaterialApp(home: PromotionRequestScreen(api: FakeAdRequestApi(mine: const []))));
    await tester.pumpAndSettle();
    expect(find.text('알바생 홈에 이렇게 보여요'), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const Key('ad_title')), 200, scrollable: find.byType(Scrollable).first);
    await tester.enterText(find.byKey(const Key('ad_title')), '야간 편의점 급구');
    await tester.pump();
    await tester.scrollUntilVisible(find.text('알바생 홈에 이렇게 보여요'), -200, scrollable: find.byType(Scrollable).first);
    expect(find.text('야간 편의점 급구'), findsWidgets); // 미리보기 카드에도 보인다
    expect(find.text('주말 카페 홀서빙 급구'), findsNothing); // 예시 문구는 사라진다
  });

  testWidgets('채용 광고 신청은 공식 URL을 확인한 뒤 검수 대기로 제출한다', (tester) async {
    final api = FakeAdRequestApi();
    await tester.pumpWidget(
      MaterialApp(home: PromotionRequestScreen(api: api)),
    );

    expect(find.text('채용 광고 카드'), findsWidgets);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('회사 지원 페이지로 받기'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('회사 지원 페이지로 받기'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('ad_company_name')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(find.byKey(const Key('ad_company_name')), '테스트기업');
    await tester.enterText(find.byKey(const Key('ad_title')), '전국 현장직 모집');
    await tester.enterText(
      find.byKey(const Key('ad_description')),
      '전국 현장직을 모집합니다.',
    );
    await tester.scrollUntilVisible(
      find.byKey(const Key('ad_destination_url')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(
      find.byKey(const Key('ad_destination_url')),
      'https://example.com/apply',
    );
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('신청 내용 확인'), 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('신청 내용 확인'));
    await tester.pumpAndSettle();
    expect(find.textContaining('지원자 수와 채용 성사는 보장하지 않습니다.'), findsOneWidget);
    await tester.tap(find.text('검수 신청'));
    await tester.pumpAndSettle();

    expect(api.submitted?.kind, 'partner_recruit');
    expect(api.submitted?.destinationType, 'external_url');
    expect(api.submitted?.destinationUrl, 'https://example.com/apply');
    expect(find.textContaining('신청이 접수'), findsOneWidget);
  });
}
