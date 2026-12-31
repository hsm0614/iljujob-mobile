import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/data/services/billing_service.dart';
import 'package:iljujob/presentation/screens/plan_checkout.dart';

void main() {
  test('추천인 반값: 서버가 준 값으로 팔고, 그 상품의 거래를 지급 처리한다', () {
    final s = BillingSummary.fromJson({
      'forSale': {
        'passes': [
          {'id': 'instant_1', 'name': '바로 공개 이용권', 'amount': 4400, 'iosProductId': 'com.iljujob.pass1_barogo50', 'portoneProductId': 'instant_1', 'offerLabel': '추천인 첫 결제 반값 · 정가 8,900원'},
        ],
      },
    });
    expect(s.pass.amount, 4400);
    expect(s.pass.offerLabel, contains('반값'));
    // 여기 없으면 돈만 나가고 이용권이 안 들어간다
    expect(passProductIds, contains(s.pass.iosProductId));
    expect(BillingSummary.fromJson(const {}).pass.offerLabel, isNull);
  });
}
