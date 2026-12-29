import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/data/models/job.dart';
import 'package:iljujob/presentation/screens/client_screen/client_home_screen.dart';
import 'package:iljujob/utils/home_job_search.dart';

Job _job(String category, String title, [Map<String, dynamic> fields = const {}]) =>
    Job.fromJson({'id': 1, 'category': category, 'title': title, 'status': 'active', 'applicant_count': 0, ...fields});

void main() {
  test('업종만 골라도 제목과 예전 세부 직종을 함께 검색한다', () {
    const hall = HomeFilter(category: {'홀서빙'});
    final job = _job('음식점·카페', '평일 홀 서빙');
    expect(hall.matches(job), isTrue);
    expect(const HomeFilter(query: '홀서빙').matches(job), isTrue);
    expect(hall.matches(_job('음식점·카페 > 홀서빙', '저녁 근무')), isTrue);
    expect(hall.matches(_job('음식점·카페', '주방 보조', {'company': '홀서빙'})), isFalse);
    expect(const HomeFilter(category: {'카페·바리스타'}).matches(job), isFalse);
    expect(const HomeFilter(category: {'포장'}).matches(_job('음식점·카페', '음식 포장')), isFalse);
    final other = _job('기타', '행사 스탭 구해요');
    expect(other.categoryTerms, containsAll(['기타', '행사스태프']));
    expect(other.desiredCategoryText, '행사스태프');
    expect(const HomeFilter(query: '행사스태프').matches(other), isTrue);
    expect(const HomeFilter(category: {'기타'}).matches(other), isTrue);
    expect(_job('서비스·판매', '행사 방문객 접수').categoryTerms, contains('안내·접수'));
  });
  test('매주 근무도 날짜를 먼저 확인하고 예외·필수 여부를 숨기지 않는다', () {
    final days = [
      for (int i = 0; i < 12; i++)
        for (int d = 0; d < 5; d++) DateTime(2027, 1, 4 + i * 7 + d).toIso8601String().split('T').first,
    ];
    Job schedule(List<String> dates) => _job('기타', '주중 근무', {
      'start_date': dates.first,
      'end_date': dates.last,
      'posting_dates': dates,
      'attendance_rule': 'all',
    });
    final whole = schedule(days);
    expect(whole.postingDays!.workerLabel, contains('매주 월~금 · 12주 · 총 60일'));
    expect(whole.postingDays!.shortLabel, contains('매주 월~금'));
    expect(whole.postingDays!.workerLabel, contains('모든 날 근무 필수'));
    expect(const DayFilter.weekly(5).matches(whole), isTrue);
    expect(const DayFilter.weekly(6).matches(whole), isFalse);
    final fewer = schedule(days.where((s) => !{'2027-02-05', '2027-02-08', '2027-03-01'}.contains(s)).toList());
    expect(fewer.postingDays!.workerLabel, contains('총 57일\n2/5, 2/8, 3/1 제외'));
    expect(fewer.postingDays!.shortLabel, contains('일부 제외'));
    expect(DayFilter.date(DateTime(2027, 2, 8)).matches(fewer), isFalse);
    expect(DayFilter.date(DateTime(2027, 2, 9)).matches(fewer), isTrue);
    final holidays = schedule([
      for (int i = 0; i < days.length; i++)
        if (![4, 9, 10, 24, 44].contains(i)) days[i],
    ]);
    expect(holidays.postingDays!.workerLabel, contains('매주 월~금 · 12주 · 총 55일'));
    final sixWeeks = schedule([days[0], days[5], days[15], days[20], days[25]]);
    expect(sixWeeks.postingDays!.workerLabel, contains('매주 월 · 6주 · 총 5일'));
    final irregular = schedule([days.first, days[7], days[10], days.last]);
    expect(irregular.postingDays!.workerLabel, isNot(contains('매주')));
    expect(const DayFilter.weekly().matches(irregular), isFalse);
    expect(DayFilter.date(DateTime(2027, 3, 26)).matches(irregular), isTrue);
  });
  test('광고는 공개 후 24시간·지원자 없음·30일 이상 남은 본인 공고만', () {
    final now = DateTime.utc(2027, 1, 1, 2);
    bool eligible(Map<String, dynamic> fields) => canSuggestBanner(
      _job('기타', '안내', {'created_at': '2026-12-31T02:00:00Z', 'end_date': '2027-01-30', ...fields}),
      now: now,
    );
    expect(eligible({}), isTrue);
    expect(eligible({'created_at': '2026-12-31T03:00:00Z'}), isFalse);
    expect(eligible({'end_date': '2027-01-29'}), isFalse);
    expect(eligible({'publish_at': '2027-01-02T00:00:00Z'}), isFalse);
    expect(eligible({'applicant_count': 1}), isFalse);
    expect(eligible({'is_agency': 1}), isFalse);
    expect(eligible({'status': 'closed'}), isFalse);
  });
}
