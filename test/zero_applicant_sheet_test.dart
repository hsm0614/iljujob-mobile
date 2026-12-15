// 지원 0명 처방: 어떤 공고에 무엇을 권할지(맨 위로 / 조건 고치기 / 안 권함)와 진단 한 줄.
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/data/models/job.dart';
import 'package:iljujob/presentation/screens/client_screen/zero_applicant_sheet.dart';

Job _job({int views = 0, int applicants = 0, int hoursLive = 30, bool pinned = false}) =>
    Job.fromJson({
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
      'status': 'active',
      'view_count': views,
      'applicant_count': applicants,
      'publish_at': DateTime.now().subtract(Duration(hours: hoursLive)).toUtc().toIso8601String(),
      'pinned_until': pinned ? DateTime.now().add(const Duration(days: 2)).toUtc().toIso8601String() : null,
      'expires_at': DateTime.now().add(const Duration(days: 5)).toUtc().toIso8601String(),
    });

void main() {
  test('조회 12·순위 18 → 맨 위로, 진단 줄', () {
    expect(prescribe(_job(views: 12), rank: 18), ZeroRx.raise);
    expect(zeroDiagnosis(_job(views: 12), rank: 18), '본 사람이 적어요 · 근처 18번째');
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
}
