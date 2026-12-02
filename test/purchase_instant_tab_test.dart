// 이용권 구매 즉시 게시 탭(#719 토스형): 320pt 폰에서 넘치지 않고, 고른 상품의 금액이 결제 버튼과 넘기는 값에 그대로 가는지.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:iljujob/presentation/screens/purchase_screen.dart';

void main() {
  final fmt = NumberFormat('#,###');
  String price(int n) => '${fmt.format(n)}원';
  // instantOptionsForCatalog가 만드는 모양 (V3: 3일권 + 7일권)
  List<Map<String, dynamic>> options({int single = 8900}) => [
    {'id': 'instant_1', 'count': 1, 'price': single, 'days': 3, 'passType': 'instant', 'tag': null},
    {'id': 'instant7_1', 'count': 1, 'price': 11900, 'days': 7, 'passType': 'instant_7d', 'tag': null},
    {'id': 'instant_3', 'count': 3, 'price': 24900, 'days': 3, 'passType': 'instant', 'tag': null},
    {'id': 'instant_5', 'count': 5, 'price': 36900, 'days': 3, 'passType': 'instant', 'tag': '인기'},
    {'id': 'instant_10', 'count': 10, 'price': 69900, 'days': 3, 'passType': 'instant', 'tag': null},
  ];

  Future<Map<String, dynamic>? Function()> pump(WidgetTester tester, {bool fromPostJob = false, int single = 8900}) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Map<String, dynamic>? got;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PurchaseInstantTab(
          remainingCount: 2,
          remainingSevenDay: 0,
          options: options(single: single),
          isPurchasing: false,
          onSelect: (o) => got = o,
          formatPrice: price,
          fromPostJob: fromPostJob,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return () => got;
  }

  testWidgets('320pt: 넘침 없음 · 고른 5회 금액이 결제 버튼과 넘기는 상품에 그대로', (tester) async {
    final got = await pump(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('8,900원 결제하기'), findsOneWidget);
    expect(find.text('17% 할인'), findsOneWidget);
    expect(find.text('회당 8,300원'), findsOneWidget); // 3회 = 7% 할인이라 회당 가격만

    await tester.scrollUntilVisible(find.text('3일 · 5회'), 100);
    await tester.tap(find.text('3일 · 5회'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('36,900원 결제하기'), findsOneWidget);
    await tester.tap(find.text('36,900원 결제하기'));
    expect(got()?['id'], 'instant_5');
    expect(got()?['price'], 36900);
  });

  testWidgets('공고 올리다 오면 1회권만 · 버튼은 결제하고 바로 올리기', (tester) async {
    final got = await pump(tester, fromPostJob: true);
    expect(tester.takeException(), isNull);
    expect(find.text('3일 · 5회'), findsNothing);
    expect(find.text('8,900원 결제하고 바로 올리기'), findsOneWidget);
    await tester.tap(find.text('7일 · 1회'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('11,900원 결제하고 바로 올리기'));
    expect(got()?['passType'], 'instant_7d');
  });

  testWidgets('할인율은 1회권 값(iOS 스토어 가격) 기준', (tester) async {
    await pump(tester, single: 9900); // 5회 36,900 = 9,900×5 대비 25%
    expect(find.text('25% 할인'), findsOneWidget);
  });
}
