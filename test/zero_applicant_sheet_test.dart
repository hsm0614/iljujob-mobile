// 지원 0명 처방: 어떤 공고에 무엇을 권할지(맨 위로 / 조건 고치기 / 안 권함)와 진단 한 줄.
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/data/models/job.dart';
import 'package:iljujob/presentation/screens/client_screen/zero_applicant_sheet.dart';

Job _job({int views = 0, int applicants = 0, int hoursLive = 30, bool pinned = false, bool paid = false, bool reserved = false, bool closed = false, int id = 77}) =>
    Job.fromJson({
      'id': id,
      'title': '시험 공고',
      'pay': '12000',
      'pay_type': '시급',
      'location': '서울',
      'location_city': '서울',
      'start_date': '2026-12-20',
      'end_date': '2026-12-20',
      'start_time': '09:00',
      'end_time': '18:00',
      'status': closed ? 'closed' : 'active',
      'is_paid': paid ? 1 : 0,
      'view_count': views,
      'applicant_count': applicants,
      'publish_at': (reserved ? DateTime.now().add(const Duration(hours: 5)) : DateTime.now().subtract(Duration(hours: hoursLive))).toUtc().toIso8601String(),
      'pinned_until': pinned ? DateTime.now().add(const Duration(days: 2)).toUtc().toIso8601String() : null,
      'expires_at': DateTime.now().add(const Duration(days: 5)).toUtc().toIso8601String(),
    });

void main() {
  test('조회 12·순위 18 → 맨 위로, 진단 줄', () {
    expect(prescribe(_job(views: 12), rank: 18), ZeroRx.raise);
    expect(zeroDiagnosis(_job(views: 12), rank: 18), '본 사람이 적어요 · 근처 약 18번째');
  });
  test('조회 42 → 조건 고치기', () {
    expect(prescribe(_job(views: 42), rank: 9), ZeroRx.editConditions);
    expect(zeroDiagnosis(_job(views: 42), rank: 9), '42명이 보고 지나갔어요');
  });
  test('이미 1위·고정 중 → 올리기 안 권함', () {
    expect(prescribe(_job(views: 5), rank: 1), ZeroRx.editConditions);
    expect(prescribe(_job(views: 5, pinned: true)), ZeroRx.none);
    expect(zeroDiagnosis(_job(views: 5, pinned: true)), isNull);
  });
  test('지원 있음·공개 6시간 안 → none', () {
    expect(prescribe(_job(applicants: 1)), ZeroRx.none);
    expect(prescribe(_job(views: 3, hoursLive: 2)), ZeroRx.none);
  });

  test('조회 29/30 경계', () {
    expect(prescribe(_job(views: 29), rank: 9), ZeroRx.raise);
    expect(prescribe(_job(views: 30), rank: 9), ZeroRx.editConditions);
  });
  test('공개 5시간/6시간 경계', () {
    expect(prescribe(_job(views: 3, hoursLive: 5)), ZeroRx.none);
    expect(prescribe(_job(views: 3, hoursLive: 6)), ZeroRx.raise);
  });
  test('예약·마감 → none', () {
    expect(prescribe(_job(reserved: true)), ZeroRx.none);
    expect(prescribe(_job(closed: true)), ZeroRx.none);
  });
  test('유료 공고(고정 끝남) → 조건 고치기만, 진단은 조회 적으면 별도 문구', () {
    expect(prescribe(_job(views: 5, paid: true), rank: 9), ZeroRx.editConditions);
    expect(zeroDiagnosis(_job(views: 5, paid: true), rank: 9), '아직 지원이 없어요 · 조건을 살펴보세요');
  });
  test('1위·조회 적음 → 이미 맨 위 문구', () {
    expect(zeroDiagnosis(_job(views: 0), rank: 1), '이미 맨 위쪽에 있어요 · 조건을 살펴보세요');
  });
  test('오늘 할 일 대상: 처방 가능한 공고만, 이용권은 올릴 수 있는 공고만', () {
    final reserved = _job(reserved: true, id: 1);
    final rank1 = _job(views: 2, id: 2);
    final paid = _job(views: 2, paid: true, id: 3);
    final ok = _job(views: 2, hoursLive: 8, id: 4);
    final jobs = [reserved, rank1, paid, ok];
    int? rankOf(Job j) => j.id.toString() == '2' ? 1 : 9;
    expect(pickZeroTarget(jobs, rankOf)?.id.toString(), '2');
    expect(pickZeroTarget(jobs, rankOf, forPass: true)?.id.toString(), '4');
    expect(pickZeroTarget([reserved], rankOf), isNull);
    // 순위를 모르면 이용권 줄은 숨긴다
    expect(pickZeroTarget([ok], (_) => null, forPass: true), isNull);
  });
}
