import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/data/models/job.dart';
import 'package:iljujob/presentation/screens/onboarding_screen.dart';

Job _job(String id, {DateTime? start, String status = 'open', String category = '카페', double lat = 37.5, double lng = 127.0}) => Job(
      id: id, title: 't$id', location: '', locationCity: '', pay: '12000', payType: '시급',
      startTime: '09:00', endTime: '18:00', category: category, lat: lat, lng: lng,
      status: status, isSameDayPay: false, isCertifiedCompany: false, startDate: start,
    );

void main() {
  final now = DateTime.utc(2026, 12, 16, 1); // KST 10:00

  test('위치 없으면 전국 기준, 오늘 시작 수와 최신 2개', () {
    final jobs = [_job('1', start: DateTime.utc(2026, 12, 15, 15)), _job('2'), _job('3', status: 'closed')];
    final p = onboardingPreview(jobs, now);
    expect(p.total, 2);
    expect(p.today, 1);
    expect(p.top.length, 2);
  });

  test('위치 있으면 10km 안만 세고 가까운 순', () {
    final jobs = [_job('1', lat: 37.55), _job('2', lat: 37.501), _job('3', lat: 38.5)];
    final p = onboardingPreview(jobs, now, lat: 37.5, lng: 127.0);
    expect(p.total, 2);
    expect(p.top.first.id, '2');
  });

  test('가까운 건설일용보다 조금 먼 카페 공고가 먼저', () {
    final jobs = [_job('1', category: '건설·일용', lat: 37.501), _job('2', lat: 37.52)];
    final p = onboardingPreview(jobs, now, lat: 37.5, lng: 127.0);
    expect(p.top.first.id, '2');
  });
}
