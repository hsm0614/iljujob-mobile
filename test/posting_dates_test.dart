import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/data/models/job.dart';
import 'package:iljujob/presentation/screens/client_screen/applicant_management_screen.dart';
import 'package:iljujob/presentation/screens/worker_screen/home_main_screen.dart';
import 'package:iljujob/utils/home_job_search.dart';

void main() {
  const dates = ['2027-01-01', '2027-01-03'];
  Map<String, dynamic> payload(String rule) => {
    'id': 1,
    'job_id': 1,
    'title': '행사 안내',
    'start_date': dates.first,
    'end_date': dates.last,
    'posting_dates': dates,
    'attendance_rule': rule,
  };

  test('하루만 지원 가능한 금·일 공고. 토요일 검색에 노출하지 않는다', () {
    final j = Job.fromJson(payload('any'));
    expect(jobScheduleText(j, DateTime(2026, 12, 29)), '1/1(금) · 1/3(일) · 하루만도 가능');
    expect(DayFilter.oneDay(DateTime(2027, 1, 1)).matches(j), isTrue);
    expect(DayFilter.date(DateTime(2027, 1, 2)).matches(j), isFalse);
    expect(DayFilter.date(DateTime(2027, 1, 3)).matches(j), isTrue);
    expect(j.copyWith().postingDays!.allRequired, isFalse);
    expect(Job.fromJson(j.toJson()).postingDays!.toJson()['posting_dates'], dates);
  });

  test('모든 날 필수는 하루만 필터에서 제외하며 지원자 화면에도 동일하게 전달한다', () {
    final data = payload('all')..['posting_dates'] = jsonEncode(dates);
    final j = Job.fromJson(data);
    expect(const DayFilter.oneDay().matches(j), isFalse);
    expect(j.postingDays!.fullLabel, '1/1(금), 1/3(일)\n모든 날 필수');
    expect(JobApplicantGroup.fromJson(data).postingDays!.fullLabel, j.postingDays!.fullLabel);
  });

  test('이전 앱용 안내는 새 화면에서 한 번만 표시하고 본문을 보존한다', () {
    const notice = '실제 근무일 · 2027-01-01, 2027-01-03 (하루만도 가능)';
    final j = Job.fromJson(payload('any')
      ..['posting_notice'] = notice
      ..['description'] = '$notice\n\n행사 입장 안내');
    expect(j.description, '행사 입장 안내');
    expect(j.postingDays!.fullLabel, contains('하루만도 가능'));
  });

  test('현재부터 7일 동안 근무가 없는 경우 곧 시작하는 공고에서 제외한다', () {
    final j = Job.fromJson(payload('any')
      ..['posting_dates'] = ['2027-01-01', '2027-01-12']
      ..['end_date'] = '2027-01-12');
    expect(isSoonJob(j, DateTime.utc(2027, 1, 1, 15)), isFalse);
    expect(isSoonJob(j, DateTime.utc(2027, 1, 5, 15)), isTrue);
  });

  test('이전 형식의 공고는 기간으로 검색하고 잘못된 날짜 값은 무시한다', () {
    final legacy = Job.fromJson(payload('all')
      ..remove('posting_dates')
      ..remove('attendance_rule'));
    expect(legacy.postingDays, isNull);
    expect(DayFilter.date(DateTime(2027, 1, 2)).matches(legacy), isTrue);
    for (final value in ['bad', ['2027-02-29', '2027-03-02'], dates.reversed.toList()]) {
      expect(PostingDays.fromJson(payload('all')..['posting_dates'] = value), isNull);
    }
  });
}
