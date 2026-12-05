import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/data/models/job.dart';
import 'package:iljujob/presentation/screens/worker_screen/my_applied_jobs_screen.dart';

Job _job(String id, {String? start, String? end}) => Job.fromJson({
  'id': id,
  'title': 't$id',
  'location': '서울',
  if (start != null) 'start_date': start,
  if (end != null) 'end_date': end,
});

void main() {
  test('지난 근무는 빼고 가장 가까운 확정 근무, 날짜 없는 것은 맨 뒤', () {
    final now = DateTime(2026, 12, 5, 23);
    final jobs = [
      _job('past', start: '2026-12-04'),
      _job('nodate'),
      _job('later', start: '2026-12-09'),
      _job('today', start: '2026-12-05'),
    ];
    expect(nearestShift(jobs, now)?.id, 'today');
    expect(nearestShift(jobs.where((j) => j.id != 'today'), now)?.id, 'later');
    expect(nearestShift([_job('nodate')], now)?.id, 'nodate');
    expect(
      nearestShift([_job('past', start: '2026-12-01', end: '2026-12-04')], now),
      isNull,
    );
    // 여러 날 근무 중이면 아직 다음 근무
    expect(
      nearestShift([
        _job('ongoing', start: '2026-12-01', end: '2026-12-08'),
      ], now)?.id,
      'ongoing',
    );
  });
}
