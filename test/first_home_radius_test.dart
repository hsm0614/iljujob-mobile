import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/data/models/job.dart';
import 'package:iljujob/presentation/screens/worker_screen/home_main_screen.dart';

void main() {
  test('첫 홈 반경은 공고 3개 이상인 가장 작은 값', () {
    expect(pickFirstHomeRadiusKm([1, 2, 4.9]), 5);
    expect(pickFirstHomeRadiusKm([1, 2, 8]), 10);
    expect(pickFirstHomeRadiusKm([1, 12, 40]), 30);
    expect(pickFirstHomeRadiusKm([]), 30);
  });

  test('곧 일할 수 있는 공고: 시작일 없음·7일 안 시작만, 끝난 것·전국 빼고 가까운 순 3개', () {
    // 기준점 서울시청(37.5665, 126.978). 위도 0.01 ≈ 1.1km
    Job job(
      int id,
      double dLat, {
      String? start,
      String? end,
      bool nationwide = false,
    }) => Job.fromJson({
      'id': id,
      'title': 't$id',
      'pay': '100000',
      'pay_type': '일급',
      'location': '서울',
      'lat': 37.5665 + dLat,
      'lng': 126.978,
      if (start != null) 'start_date': start,
      if (end != null) 'end_date': end,
      if (nationwide) 'is_nationwide': 1,
    });
    final now = DateTime.utc(2026, 12, 5, 3); // KST 12-05 12:00
    final jobs = [
      job(1, 0.05), // 시작일 없음(상시) 5.5km
      job(2, 0.01, start: '2026-12-20'), // 너무 늦게 시작
      job(3, 0.02, start: '2026-12-01', end: '2026-12-04'), // 이미 끝남
      job(4, 0.03, start: '2026-12-11'), // 6일 뒤 시작 3.3km
      job(5, 0.00, nationwide: true), // 전국 공고
      job(6, 0.04, start: '2026-12-05', end: '2026-12-05'), // 오늘 4.4km
      job(7, 0.09), // 4번째로 가까움 — 잘림
    ];
    expect(pickSoonNearbyJobs(jobs, 37.5665, 126.978, now).map((j) => j.id), [
      '4',
      '6',
      '1',
    ]);
  });

  test('첫 홈 반경은 곧 할 일만 센다: 5km 안 3개가 다음 달 시작이면 10', () {
    Job job(int id, double dLat, {String? start}) => Job.fromJson({
      'id': id, 'title': 't$id', 'pay': '100000', 'pay_type': '일급', 'location': '서울',
      'lat': 37.5665 + dLat, 'lng': 126.978,
      if (start != null) 'start_date': start,
    });
    final now = DateTime.utc(2026, 12, 5, 3);
    final jobs = [
      job(1, 0.01, start: '2027-01-10'),
      job(2, 0.02, start: '2027-01-10'),
      job(3, 0.03, start: '2027-01-10'),
      job(4, 0.055, start: '2026-12-06'), // 6km 내일
      job(5, 0.06, start: '2026-12-06'),
      job(6, 0.07, start: '2026-12-06'),
    ];
    double km(Job j) => j.distanceKmFrom(37.5665, 126.978)!;
    expect(pickFirstHomeRadiusKm(jobs.map(km)), 5);
    expect(pickFirstHomeRadiusKm(jobs.where((j) => isSoonJob(j, now)).map(km)), 10);
    expect(pickFirstHomeRadius(jobs, 37.5665, 126.978, now), 10);
    // 곧 할 일이 10km 안에 1개뿐이면 기존 3개 규칙대로 30
    expect(pickFirstHomeRadius(jobs.take(4), 37.5665, 126.978, now), 30);
  });
}
