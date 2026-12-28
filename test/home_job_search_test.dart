import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/data/models/job.dart';
import 'package:iljujob/utils/home_job_search.dart';

Job _job(
  int id, {
  String title = '입장 안내',
  String company = '모아기획',
  String category = '이벤트·행사 > 행사 안내',
  String pay = '15000',
  String payType = '시급',
  String? start,
  String? end,
  String? weekdays,
  bool sameDay = false,
  List<Map<String, dynamic>>? sites,
}) => Job.fromJson({
  'id': id, 'title': title, 'company': company, 'category': category, 'pay': pay, 'pay_type': payType,
  'location': '서울 송파구 잠실동', 'lat': 37.51, 'lng': 127.1, 'weekdays': weekdays,
  'start_date': start, 'end_date': end, 'is_same_day_pay': sameDay ? 1 : 0,
  if (sites != null) 'locations': sites,
});

void main() {
  // 한국 시각. 시험 컴퓨터 시간대와 상관없이 같은 순간
  DateTime kst(int y, int m, int d, [int h = 0]) => DateTime.utc(y, m, d, h - 9);
  final now = kst(2026, 12, 28, 14); // 월요일
  final sat = _job(1, title: '잠실 팝업 입장 안내', start: '2027-01-02', end: '2027-01-02', sameDay: true);
  final weekly = _job(2, title: '빵 포장', company: '오후의 빵집', category: '카페', pay: '13500', weekdays: '토');
  final talk = _job(3, title: '티켓 확인', company: '온스튜디오', pay: '14000');
  final sun = _job(4, title: '홀 서빙', company: '호수식당', category: '음식점', pay: '13000', start: '2027-01-03'); // 끝 날짜 없음
  final twoDays = _job(5, title: '박람회 진행', start: '2027-01-02', end: '2027-01-03', pay: '120000', payType: '일급');
  final talkDays = _job(6, title: '편의점', category: '편의점', weekdays: '협의: 주 3회 이상', pay: '0', payType: '협의');
  final all = [sat, weekly, talk, sun, twoDays, talkDays];
  List<String> ids(HomeFilter f) => [for (final j in all) if (f.matches(j)) j.id];
  List<String> labels(String q, [DateTime? at]) =>
      parseDayPhrase(q, at ?? now)!.options.map((o) => o.label).toList();

  test('하루·며칠·매주·협의를 섞지 않는다', () {
    expect(ids(const HomeFilter(day: DayFilter.oneDay())), ['1', '4']);
    expect(ids(HomeFilter(day: DayFilter.date(DateTime(2027, 1, 2)))), ['1', '5']); // 그날 일하는 이틀 공고도
    expect(ids(HomeFilter(day: DayFilter.oneDay(DateTime(2027, 1, 2)))), ['1']);
    expect(ids(const HomeFilter(day: DayFilter.weekly(6))), ['2']);
    expect(ids(const HomeFilter(day: DayFilter.weekly(7))), isEmpty);
    expect(ids(const HomeFilter(day: DayFilter.talk)), ['3', '6']);
  });

  test('카드 일정 말', () {
    expect(jobScheduleText(sat, now), '1월 2일(토) 하루');
    expect(jobScheduleText(sat, kst(2027, 1, 2, 23)), '오늘 하루');
    expect(jobScheduleText(sat, kst(2027, 1, 1)), '내일 하루');
    expect(jobScheduleText(weekly, now), '매주 토요일');
    expect(jobScheduleText(_job(9, weekdays: '월,화,수,목,금'), now), '매주 평일');
    expect(jobScheduleText(talk, now), '날짜 협의');
    expect(jobScheduleText(talkDays, now), '주 3회 이상');
    expect(jobScheduleText(twoDays, now), '1월 2일(토) ~ 3일(일)');
  });

  test('검색은 업체명까지, 낱말을 모두 만족해야 한다', () {
    expect(ids(const HomeFilter(query: '잠실 행사')), ['1', '3', '5']);
    expect(ids(const HomeFilter(query: ' 빵집  포장 ')), ['2']);
    expect(ids(const HomeFilter(query: '오후의빵집')), ['2']);
    expect(ids(const HomeFilter(query: '빵집 서빙')), isEmpty);
    expect(ids(const HomeFilter(query: '서빙 알바')), ['4']);
    final many = _job(7, sites: [{'address': '경기 고양시 일산동구', 'lat': 37.6, 'lng': 126.7}]);
    expect(const HomeFilter(query: '고양').matches(many), isTrue);
  });

  test('최소 시급은 시급 공고만', () {
    expect(ids(const HomeFilter(minWage: 14000)), ['1', '3']); // 일급 12만원·협의는 빠진다
    expect(ids(const HomeFilter(pay: {'일급'})), ['5']);
  });

  test('0건이면 가장 적게 푸는 조합만, 검색어도 후보', () {
    final one = waysOut(all, HomeFilter(sameDay: true, day: DayFilter.oneDay(DateTime(2027, 1, 3))));
    expect(one.map((w) => (w.label, w.count)), [('당일지급 해제', 1), ('1월 3일(일) 하루 해제', 1)]);
    final two = waysOut(all, const HomeFilter(query: '없는말', sameDay: true, category: {'카페'}));
    expect(two.map((w) => (w.label, w.count)), [
      ('당일지급 + 검색어 ‘없는말’ 해제', 1),
      ('카페 + 검색어 ‘없는말’ 해제', 1),
    ]);
    expect(waysOut(const [], const HomeFilter(sameDay: true)), isEmpty);
  });

  test('요일 말은 어순과 상관없이 날짜와 매주를 함께 묻는다', () {
    const both = ['1월 2일(토)', '1월 9일(토)', '매주 토요일'];
    expect(labels('토요일 카페'), both);
    expect(labels('카페 토욜에'), both);
    expect(parseDayPhrase('잠실 토요일 카페', now)!.rest, '잠실 카페');
    expect(labels('매주 토요일'), ['매주 토요일']);
    expect(labels('카페 토요일마다'), ['매주 토요일']);
    expect(labels('토요일 매주'), ['매주 토요일']);
    expect(labels('이번 주 토요일'), ['1월 2일(토)']);
    expect(labels('토요일 이번 주'), ['1월 2일(토)']);
    expect(labels('다음 주 토요일'), ['1월 9일(토)']);
    expect(labels('토요일 하루만'), ['1월 2일(토) 하루', '1월 9일(토) 하루']);
    expect(labels('이번 주말'), ['1월 2일(토)', '1월 3일(일)']);
    expect(labels('하루 카페'), ['하루만']);
    expect(labels('날짜 협의'), ['날짜 협의']);
    // 일요일에 말한 '이번 토요일'은 다가오는 토요일, '이번 주말'은 오늘
    final sunday = kst(2027, 1, 3, 1); // UTC로는 아직 토요일
    expect(labels('이번 토요일', sunday), ['1월 9일(토)']);
    expect(labels('이번 주말', sunday), ['1월 3일(일)']);
  });

  test('날짜 말: 해 넘김·표기·없는 날', () {
    for (final q in ['1월 2일', '1/2', '1.2', '01-02', '2027년 1월 2일', '1월 2일(토)에', '1월 2일 토요일']) {
      expect(labels(q), ['1월 2일(토)'], reason: q);
    }
    expect(labels('12월 28일'), ['12월 28일(월)']);
    expect(labels('내일'), ['12월 29일(화)']);
    for (final q in ['2월 30일', '2026년 1월 2일', '1월 2일 일요일', '매주 1월 2일']) {
      expect(labels(q), isEmpty, reason: q);
    }
  });

  test('날짜 말이 아닌 낱말은 그대로 검색어', () {
    for (final q in ['', '잠실 행사', '24/7', '하루카페', '일요일의집', '다음 카페', '토지']) {
      expect(parseDayPhrase(q, now), isNull, reason: q);
    }
  });
}
