import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/data/models/job.dart';

// 12-17: '프리미엄' 배지(premium_until)는 맨 위 자리(pinned_until, 20km 안만)와 따로
void main() {
  test('먼 곳: pinned_until 비어도 premium_until은 남는다', () {
    final j = Job.fromJson({'id': 1, 'pinned_until': null, 'premium_until': '2027-01-16T07:19:05.000Z'});
    expect(j.pinnedUntil, isNull);
    expect(j.premiumUntil, DateTime.utc(2027, 1, 16, 7, 19, 5));
  });
  test('구 서버(premium_until 없음)는 pinned_until로', () {
    final j = Job.fromJson({'id': 1, 'pinned_until': '2027-01-16T07:19:05.000Z'});
    expect(j.premiumUntil, j.pinnedUntil);
  });
  test('서버가 premium_until을 null로 주면 배지 없음', () {
    final j = Job.fromJson({'id': 1, 'pinned_until': null, 'premium_until': null});
    expect(j.premiumUntil, isNull);
  });
}
