// 지금 공개·맨 위로 올리기 결제→적용: 공고 상태로 무엇을 할지 고르는 규칙.
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/data/models/job.dart';
import 'package:iljujob/presentation/screens/client_screen/instant_pass_flow.dart';

Job _job({
  String status = 'active',
  DateTime? publishAt,
  DateTime? pinnedUntil,
  DateTime? expiresAt,
}) => Job.fromJson({
  'id': 77,
  'title': '시험 공고',
  'pay': '12000',
  'pay_type': '시급',
  'location': '서울',
  'location_city': '서울',
  'start_date': '2026-12-20',
  'end_date': '2026-12-20',
  'start_time': '09:00',
  'end_time': '18:00',
  'status': status,
  'publish_at': publishAt?.toUtc().toIso8601String(),
  'pinned_until': pinnedUntil?.toUtc().toIso8601String(),
  'expires_at':
      (expiresAt ?? DateTime.now().add(const Duration(days: 5)))
          .toUtc()
          .toIso8601String(),
});

void main() {
  Job reservedJob() =>
      _job(publishAt: DateTime.now().add(const Duration(hours: 5)));
  Job liveJob() =>
      _job(publishAt: DateTime.now().subtract(const Duration(hours: 30)));
  Job pinnedJob() =>
      _job(pinnedUntil: DateTime.now().add(const Duration(days: 2)));
  Job closedJob() => _job(status: 'closed');

  test(
    '예약 공고 → 지금 공개',
    () => expect(pickInstantAction(reservedJob()), InstantAction.publishNow),
  );
  test(
    '공개 중·순위 5 → 맨 위로',
    () => expect(pickInstantAction(liveJob(), rank: 5), InstantAction.raise),
  );
  test(
    '공개 중·순위 모름 → 맨 위로',
    () => expect(pickInstantAction(liveJob()), InstantAction.raise),
  );
  test(
    '공개 중·이미 1위 → 없음',
    () => expect(pickInstantAction(liveJob(), rank: 1), isNull),
  );
  test('고정 중·마감 → 없음', () {
    expect(pickInstantAction(pinnedJob()), isNull);
    expect(pickInstantAction(closedJob()), isNull);
  });
  test('마감된 예약 공고도 → 없음', () {
    expect(
      pickInstantAction(
        _job(
          status: 'closed',
          publishAt: DateTime.now().add(const Duration(hours: 5)),
        ),
      ),
      isNull,
    );
    expect(
      pickInstantAction(
        _job(expiresAt: DateTime.now().subtract(const Duration(hours: 1))),
      ),
      isNull,
    );
  });
  test('live after purchase: 결제 전 예약이었다가 다시 읽으니 공개 중 → 맨 위로', () {
    expect(pickInstantAction(reservedJob()), InstantAction.publishNow);
    expect(pickInstantAction(liveJob(), rank: 4), InstantAction.raise);
  });
  test(
    '환급 문구는 하나',
    () => expect(kPassRefundLine, '공고가 끝날 때까지 지원·채팅이 한 번도 없으면 이용권으로 돌려 드려요'),
  );
}
