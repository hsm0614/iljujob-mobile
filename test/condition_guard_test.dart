import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/utils/condition_guard.dart';

void main() {
  test('최저시급·공고 시급·일급(휴게 뺀 시간) 비교', () {
    expect(checkConditions(hourly: 9000, start: '10:00', end: '18:00').first.$1, false);
    final ok = checkConditions(hourly: 16000, start: '10:00', end: '18:00', jobPay: 120000, jobPayType: '일급');
    expect(ok.every((c) => c.$1), true); // 16,000 × 7.5시간 = 120,000
    final low = checkConditions(hourly: 15000, start: '10:00', end: '18:00', jobPay: 120000, jobPayType: '일급');
    expect(low.last.$1, false); // 112,500 < 120,000
    expect(checkConditions(hourly: 12000, start: '09:00', end: '13:00', jobPay: 13000, jobPayType: '시급').last.$1, false);
    expect(checkConditions(hourly: 120000, start: '09:00', end: '18:00'), isEmpty); // 예전 카드(일급이 시급 칸에)
  });

  test('최저시급은 일하는 날 기준 — 1월 근무면 2027 값, 지난 날짜는 오늘 기준', () {
    expect(minWageOn(DateTime(2027, 1, 5)), 10700);
    expect(minWageOn(DateTime(2031)), 10700); // 아직 모르는 해는 마지막 값
    expect(minWageOn(DateTime(2020)), minWageOn());
    expect(checkConditions(hourly: 10500, start: '10:00', end: '18:00', workDay: DateTime(2027, 1, 2)).first.$1, false);
  });
}
