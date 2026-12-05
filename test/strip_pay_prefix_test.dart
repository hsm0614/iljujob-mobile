import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/widget/job_list_tile.dart';

void main() {
  test('제목 앞 급여 빼기', () {
    expect(stripPayPrefix('시급 14,000원 · 떡산 분식 판매 및 주방 보조'), '떡산 분식 판매 및 주방 보조');
    expect(stripPayPrefix('시급13000원 판촉 판매 잘하고 시식 진행하실분 모십니다'), '판촉 판매 잘하고 시식 진행하실분 모십니다');
    expect(stripPayPrefix('시급 높음/이벤트스태프 채용'), '시급 높음/이벤트스태프 채용');
    expect(stripPayPrefix('일급 15만원'), '일급 15만원');
    expect(stripPayPrefix('편의점 야간 알바'), '편의점 야간 알바');
  });
}
