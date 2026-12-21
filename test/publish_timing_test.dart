import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/utils/publish_timing.dart';

void main() {
  group('공고 게시 전 근무 일정 확인', () {
    final day = DateTime.utc(2026, 12, 21);
    final end = day.add(const Duration(hours: 20));
    test('공개가 시작과 같으면 막고 시간 협의는 종료로 판단', () {
      final now = day.add(const Duration(hours: 6));
      bool late(int? minute) => delayedPostTooLate(nowKst: now, startKst: minute == null ? null : day.add(Duration(minutes:minute)), endKst:end);
      expect(late(1081),isFalse);
      expect(late(1080),isTrue);
      expect(late(1079),isTrue);
      expect(late(null),isFalse);
      expect(delayedPostTooLate(nowKst:now,startKst:null,endKst:null),isFalse);
    });
    test('무료와 많이 올리기 구독은 공개와 종료가 같아도 중단', () {
      for (final mode in ['free', 'sub_many']) {
        String? check(int minutes) => publishTimingError(
          nowKst: day.add(Duration(minutes: minutes)),
          endKst: end,
          choice: mode,
        );
        expect(check(479), isNull);
        expect(check(480), contains('12시간'));
      }
    });
    test('이용권·구독·예약을 쓰기 전 종료 시각 검사, 장기는 통과', () {
      for (final mode in ['instant', 'instant_7d', 'urgent', 'sub_fast']) {
        expect(
          publishTimingError(nowKst: end, endKst: end, choice: mode),
          isNotNull,
        );
        expect(
          publishTimingError(nowKst: day, endKst: end, choice: mode),
          isNull,
        );
      }
      expect(
        publishTimingError(
          nowKst: day,
          endKst: end,
          choice: 'instant',
          scheduledKst: end,
        ),
        contains('예약'),
      );
      expect(
        publishTimingError(nowKst: day, endKst: null, choice: 'free'),
        isNull,
      );
    });
    test('하루 야간과 여러 날 야간, 시간 협의의 날짜 경계', () {
      DateTime night(DateTime? last, {bool flexible = false}) => shiftEndKst(
        startDay: day,
        endDay: last,
        startMinute: 1320,
        endMinute: 240,
        negotiable: flexible,
      );
      expect(night(null), DateTime.utc(2026, 12, 22, 4));
      expect(night(DateTime.utc(2026, 12, 22)), night(null));
      expect(night(null, flexible: true), DateTime.utc(2026, 12, 21, 23, 59));
    });
  });
  test('오후 3시 무료 등록 → 내일 새벽 3시 공개, 알림 내일 오전 9시', () {
    final now = DateTime.utc(2026, 10, 14, 15);
    final pub = freePublishAt(now);
    expect(kstWhenLabel(pub, now), '내일 오전 3시');
    expect(kstWhenLabel(freeFirstPushAt(pub), now), '내일 오전 9시');
  });

  test('밤 10시 30분 무료 등록 → 내일 오전 10시 30분 공개, 알림 모레 9시', () {
    final now = DateTime.utc(2026, 10, 14, 22, 30);
    final pub = freePublishAt(now);
    expect(kstWhenLabel(pub, now), '내일 오전 10시 30분');
    expect(kstWhenLabel(freeFirstPushAt(pub), now), '10월 16일 오전 9시');
  });

  test('정오 공개는 오후 12시, 자정 넘김·연말 리셋', () {
    final now = DateTime.utc(2026, 12, 31, 0);
    expect(kstWhenLabel(freePublishAt(now), now), '오늘 오후 12시');
    expect(nextFreeResetAt(now), DateTime.utc(2027, 1, 1));
  });

  test('유료 알림은 08~20시만 즉시', () {
    expect(paidPushesNow(DateTime.utc(2026, 10, 14, 8)), isTrue);
    expect(paidPushesNow(DateTime.utc(2026, 10, 14, 20, 59)), isTrue);
    expect(paidPushesNow(DateTime.utc(2026, 10, 14, 21)), isFalse);
    expect(paidPushesNow(DateTime.utc(2026, 10, 14, 7)), isFalse);
  });

  test('표 칸 짧은 형태', () {
    final now = DateTime.utc(2026, 10, 14, 15, 5);
    expect(kstWhenShort(freePublishAt(now), now), '내일 03:05');
  });
}
